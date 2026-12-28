-- | Ground-truth corpus runner (v1.9 P0, "measuring stick").
--
-- Shared by @CorpusSpec@ (the ratchet in the test gate) and
-- @scripts/Scoreboard.hs@ (the scoreboard table). It runs the same pipeline as
-- @ontologic-exe --solve@: load with imports, optional @--free-constants@, lint,
-- consistency, coherence; plus @:prove@ subsumption queries where a file states
-- them. It only measures: nothing here changes a verdict.
--
-- Expectation format: header comment lines in each corpus file.
--
-- > ; expect: sat | unsat | unscored <reason>
-- > ; expect-empty: [Concept ...]        (no names = coherent; omitted = not scored)
-- > ; expect-prove: Child Parent proved|disproved
-- > ; expect-flags: --free-constants
module CorpusRunner
    ( Backend(..)
    , allBackends
    , backendName
    , parseBackend
    , backendAvailable
    , Verdict(..)
    , Expect(..)
    , parseExpectation
    , readExpectation
    , Outcome(..)
    , outcomeName
    , Answer(..)
    , Observed(..)
    , observe
    , score
    , CaseResult(..)
    , runCase
    , corpusRoots
    , listCorpusFiles
    , listAgreementFiles
    , readPairList
    , readFileList
    , AgreeView(..)
    , agreeView
    , disagree
    , parallelMapIO
    ) where

import Control.Concurrent (forkIO, getNumCapabilities)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Concurrent.QSem (newQSem, signalQSem, waitQSem)
import Control.Exception (SomeException, bracket_, evaluate, try)
import Data.Char (isSpace, toLower)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, sort)
import System.Directory (doesDirectoryExist, findExecutable, listDirectory)
import System.FilePath ((</>))
import System.Timeout (timeout)

import GHC.Clock (getMonotonicTime)

import OntoLogic (Registry, SourceTable)
import Loader (loadRegistryWithLibPathsAndSource)
import Linter (lintRegistryDiagnosticsWithSource)
import FOLTheory (promoteFreeConstants)
import IR (compileRegistry, irClasses)
import Solver

-- * Backends

data Backend = BZ3 | BCVC5 | BVampire | BNative
    deriving (Show, Eq, Ord, Enum, Bounded)

allBackends :: [Backend]
allBackends = [minBound .. maxBound]

backendName :: Backend -> String
backendName BZ3      = "z3"
backendName BCVC5    = "cvc5"
backendName BVampire = "vampire"
backendName BNative  = "native"

parseBackend :: String -> Maybe Backend
parseBackend s = lookup (map toLower s) [ (backendName b, b) | b <- allBackends ]

backendProver :: Backend -> Prover
backendProver BZ3      = Z3
backendProver BCVC5    = CVC5
backendProver BVampire = Vampire
backendProver BNative  = NativeProver

-- | The native prover is built in; the others need their executable on PATH.
backendAvailable :: Backend -> IO Bool
backendAvailable BNative = return True
backendAvailable b       = maybe False (const True) <$> findExecutable (backendName b)

-- * Expectations

data Verdict = VSat | VUnsat
    deriving (Show, Eq)

data Expect = Expect
    { expVerdict  :: Maybe Verdict          -- ^ Nothing: consistency not scored
    , expUnscored :: Maybe String           -- ^ reason, when the verdict is not scored
    , expEmpty    :: Maybe [String]         -- ^ Just []: coherent; Nothing: not scored
    , expProves   :: [(String, String, Bool)] -- ^ child, parent, subsumed?
    , expFlags    :: [String]
    } deriving (Show, Eq)

emptyExpectation :: Expect
emptyExpectation = Expect Nothing Nothing Nothing [] []

trim :: String -> String
trim = f . f where f = reverse . dropWhile isSpace

-- | Parse the @; expect...@ header lines of a corpus file. Exactly one
--   @; expect:@ line is required; unknown keys and malformed lines are errors.
parseExpectation :: FilePath -> String -> Either String Expect
parseExpectation path src = do
    let tagged = [ (n, trim (drop 1 l)) | (n, l0) <- zip [1 :: Int ..] (lines src)
                                        , let l = trim l0
                                        , "; expect" `isPrefixOf` l ]
    e <- foldl step (Right emptyExpectation) tagged
    case (expVerdict e, expUnscored e) of
        (Nothing, Nothing) -> Left (path ++ ": no '; expect:' line")
        _ | null (expProves e) && expVerdict e == Nothing && expEmpty e /= Nothing ->
              Left (path ++ ": expect-empty needs a sat verdict")
          | otherwise -> Right e
  where
    step acc (n, body) = acc >>= \e -> line e n body
    bad n msg = Left (path ++ ":" ++ show n ++ ": " ++ msg)
    line e n body =
        let (key, rest) = break (== ':') body
            val = trim (drop 1 rest)
            ws = words val
        in case trim key of
            "expect" -> case ws of
                _ | expVerdict e /= Nothing || expUnscored e /= Nothing -> bad n "duplicate '; expect:' line"
                ["sat"]   -> Right e { expVerdict = Just VSat }
                ["unsat"] -> Right e { expVerdict = Just VUnsat }
                ("unscored" : why@(_:_)) -> Right e { expUnscored = Just (unwords why) }
                _ -> bad n ("expected 'sat', 'unsat' or 'unscored <reason>', got " ++ show val)
            "expect-empty"
                | expEmpty e /= Nothing -> bad n "duplicate expect-empty"
                | otherwise -> Right e { expEmpty = Just (sort ws) }
            "expect-prove" -> case ws of
                [c, p, "proved"]    -> Right e { expProves = expProves e ++ [(c, p, True)] }
                [c, p, "disproved"] -> Right e { expProves = expProves e ++ [(c, p, False)] }
                _ -> bad n ("expected 'Child Parent proved|disproved', got " ++ show val)
            "expect-flags"
                | all (`elem` ["--free-constants"]) ws -> Right e { expFlags = expFlags e ++ ws }
                | otherwise -> bad n ("unsupported flag in " ++ show val)
            k -> bad n ("unknown key " ++ show k)

readExpectation :: FilePath -> IO (Either String Expect)
readExpectation path = do
    src <- readFile path
    _ <- evaluate (length src)
    return (parseExpectation path src)

-- * Observation (what the tool printed)

data Answer
    = ASat
    | AUnsat
    | AUnknown String
    | ATimeout String
    | AError String
    deriving (Show, Eq)

data Observed = Observed
    { obsLoad      :: Maybe String           -- ^ load/parse failure
    , obsLint      :: [String]               -- ^ lint errors (non-empty: stopped before solving)
    , obsSkipped   :: Int                    -- ^ axioms the SMT encoding left out
    , obsConsist   :: Maybe Answer
    , obsCoherence :: Maybe (Either Answer [String])  -- ^ Right: sorted empty concepts
    , obsProves    :: [((String, String), Answer)]    -- ^ ASat = proved, AUnsat = disproved
    } deriving (Show, Eq)

isTimeoutText :: String -> Bool
isTimeoutText s = any (`isInfixOf` map toLower s) ["time limit", "timed out", "timeout"]

classifySolver :: SolverResult -> Answer
classifySolver r = case r of
    Sat _ -> ASat
    Unsat -> AUnsat
    Unknown o | isTimeoutText o -> ATimeout (firstLine o)
              | otherwise       -> AUnknown (firstLine o)
    SolverError o | isTimeoutText o -> ATimeout (firstLine o)
                  | otherwise       -> AError (firstLine o)

firstLine :: String -> String
firstLine s = case filter (not . null) (map trim (lines s)) of
    (l:ls) -> take 160 (unwords (l : take 1 ls))
    []     -> ""

-- | Wall-clock backstop around one stage. The solvers have their own limits;
--   this catches anything that ignores them (including an in-process loop).
guarded :: Int -> IO Answer -> IO Answer
guarded secs act = do
    r <- try (timeout (secs * 1000000) act) :: IO (Either SomeException (Maybe Answer))
    return $ case r of
        Left ex        -> AError ("exception: " ++ firstLine (show ex))
        Right Nothing  -> ATimeout ("backstop after " ++ show secs ++ "s")
        Right (Just a) -> a

-- | Run one file through one backend. @wantCoherence@ runs the coherence check;
--   @proves@ are the @:prove@ queries to answer.
observe :: Backend -> Int -> [String] -> Bool -> [(String, String)] -> FilePath -> IO Observed
observe b secs flags wantCoherence proves path = do
    loaded <- try (loadRegistryWithLibPathsAndSource [] path)
                :: IO (Either SomeException (Either String (Registry, SourceTable)))
    case loaded of
        Left ex          -> return (blank { obsLoad = Just (firstLine (show ex)) })
        Right (Left err) -> return (blank { obsLoad = Just (firstLine err) })
        Right (Right (raw, tbl)) -> do
            let reg = if "--free-constants" `elem` flags then promoteFreeConstants raw else raw
            lintErrs <- try (evaluate (forceList (lintRegistryDiagnosticsWithSource tbl reg)))
                          :: IO (Either SomeException [String])
            case lintErrs of
                Left ex -> return (blank { obsLint = ["lint exception: " ++ firstLine (show ex)] })
                Right errs@(_:_) -> return (blank { obsLint = errs })
                Right [] -> solveAll reg
  where
    blank = Observed Nothing [] 0 Nothing Nothing []
    prover = backendProver b
    opts = defaultSolverOptions { optTimeoutSeconds = Just secs }
    stageCap = secs + wallClockGraceSeconds + 10
    solveAll reg = do
        let skipped = length (untranslatedAxioms reg)
            nConcepts = length (irClasses (compileRegistry reg))
        c <- guarded stageCap (classifySolver <$> checkConsistencyWithOptions opts prover reg)
        coh <- if wantCoherence
            then do
                r <- try (timeout ((max 1 nConcepts * (secs + 1) + stageCap) * 1000000)
                                  (findUnsatConceptsWithOptions opts prover reg >>= evaluate . forceE))
                       :: IO (Either SomeException (Maybe (Either String [String])))
                return $ Just $ case r of
                    Left ex -> Left (AError ("exception: " ++ firstLine (show ex)))
                    Right Nothing -> Left (ATimeout "coherence backstop")
                    Right (Just (Left err))
                        | isTimeoutText err -> Left (ATimeout (firstLine err))
                        | "step limit" `isInfixOf` err || "clause limit" `isInfixOf` err
                            || "unknown" `isInfixOf` map toLower err -> Left (AUnknown (firstLine err))
                        | otherwise -> Left (AError (firstLine err))
                    Right (Just (Right es)) -> Right (sort es)
            else return Nothing
        ps <- mapM (\(ch, pa) -> do
                    a <- guarded stageCap (classifyProof <$> proveSubsumptionWithOptions opts prover reg ch pa)
                    return ((ch, pa), a)) proves
        return Observed
            { obsLoad = Nothing, obsLint = [], obsSkipped = skipped
            , obsConsist = Just c, obsCoherence = coh, obsProves = ps }
    forceList xs = length (concat xs) `seq` xs
    forceE e = case e of
        Left s   -> length s `seq` e
        Right xs -> length (concat xs) `seq` e

classifyProof :: SubsumptionResult -> Answer
classifyProof r = case r of
    Subsumed      -> ASat
    NotSubsumed _ -> AUnsat
    ProofError e
        | isTimeoutText e -> ATimeout (firstLine e)
        | "limit" `isInfixOf` e -> AUnknown (firstLine e)
        | otherwise -> AError (firstLine e)

-- * Scoring

data Outcome = ORight | OWrong | OUnknown | OError | OTimeout
    deriving (Show, Eq, Ord, Enum, Bounded)

outcomeName :: Outcome -> String
outcomeName o = case o of
    ORight   -> "right"
    OWrong   -> "wrong"
    OUnknown -> "unknown"
    OError   -> "error"
    OTimeout -> "timeout"

-- | Combine component outcomes: any wrong is wrong; all right is right;
--   otherwise the most severe of error, timeout, unknown.
combine :: [Outcome] -> Outcome
combine os
    | OWrong `elem` os = OWrong
    | all (== ORight) os = ORight
    | OError `elem` os = OError
    | OTimeout `elem` os = OTimeout
    | otherwise = OUnknown

-- | Does the linter's rejection claim the theory is contradictory (a verdict),
--   rather than refuse the input (undeclared name, collision, ...)?
lintClaimsContradiction :: Observed -> Bool
lintClaimsContradiction o = any (("contradict" `isInfixOf`) . map toLower) (obsLint o)

-- | Score an observation against the stated answer. Returns the outcome and a
--   one-line explanation. A lint rejection that claims a contradiction is a
--   verdict: wrong on a @sat@ file, right on an @unsat@ one. Any other lint
--   rejection (undeclared name, collision, ...) is an error, as is a load or
--   parse failure. A SAT answer from Z3/CVC5 after axioms were left out of the
--   encoding is a partial check and counts as unknown.
score :: Backend -> Expect -> Observed -> (Outcome, String)
score b e o
    | Just err <- obsLoad o = (OError, "load: " ++ err)
    | (l:_) <- obsLint o =
        case (lintClaimsContradiction o, expVerdict e) of
            (True, Just VSat)   -> (OWrong, "lint reports a contradiction in a satisfiable file: " ++ firstLine l)
            (True, Just VUnsat) | null (expProves e) -> (ORight, "lint reports the contradiction: " ++ firstLine l)
            _ -> (OError, "lint: " ++ firstLine l)
    | otherwise =
        let parts = consistencyPart ++ coherencePart ++ provePart
        in (combine (map fst parts), unwords' (map snd parts))
  where
    unwords' = foldr1' (\a acc -> a ++ "; " ++ acc)
    foldr1' _ [] = "nothing scored"
    foldr1' f xs = foldr1 f xs
    partial = b `elem` [BZ3, BCVC5] && obsSkipped o > 0
    answerOutcome a = case a of
        AUnknown m -> (OUnknown, "unknown (" ++ m ++ ")")
        ATimeout m -> (OTimeout, "timeout (" ++ m ++ ")")
        AError m   -> (OError, "error (" ++ m ++ ")")
        ASat       -> (ORight, "sat")
        AUnsat     -> (ORight, "unsat")
    consistencyPart = case (expVerdict e, obsConsist o) of
        (Nothing, _) -> []
        (Just _, Nothing) -> [(OError, "no consistency answer")]
        (Just want, Just got) -> case (want, got) of
            (VSat, ASat)     -> [(ORight, "sat")]
            (VUnsat, AUnsat) -> [(ORight, "unsat")]
            (VSat, AUnsat)   -> [(OWrong, "UNSAT, expected sat")]
            (VUnsat, ASat)
                | partial   -> [(OUnknown, "sat on a partial check (" ++ show (obsSkipped o) ++ " axioms not sent), expected unsat")]
                | otherwise -> [(OWrong, "SAT, expected unsat")]
            (_, a) -> [answerOutcome a]
    coherencePart = case (expVerdict e, expEmpty e, obsCoherence o) of
        (Just VSat, Just want, Just (Right got))
            | got == want -> [(ORight, "coherence " ++ showEmpty got)]
            | otherwise   -> [(OWrong, "coherence " ++ showEmpty got ++ ", expected " ++ showEmpty want)]
        (Just VSat, Just _, Just (Left a)) -> [ (fst (answerOutcome a), "coherence " ++ snd (answerOutcome a)) ]
        (Just VSat, Just _, Nothing) -> [(OError, "coherence not run")]
        _ -> []
    showEmpty [] = "none empty"
    showEmpty xs = "empty=" ++ unwords xs
    provePart =
        [ case lookup (c, p) (obsProves o) of
            Nothing -> (OError, q ++ " not run")
            Just ASat   -> if want then (ORight, q ++ " proved") else (OWrong, q ++ " PROVED, expected disproved")
            Just AUnsat -> if want then (OWrong, q ++ " DISPROVED, expected proved") else (ORight, q ++ " disproved")
            Just a -> let (oc, m) = answerOutcome a in (oc, q ++ " " ++ m)
        | (c, p, want) <- expProves e
        , let q = ":prove " ++ c ++ " " ++ p ]

data CaseResult = CaseResult
    { crFile    :: FilePath
    , crBackend :: Backend
    , crOutcome :: Outcome
    , crDetail  :: String
    , crSeconds :: Double
    } deriving (Show)

-- | Observe and score one corpus file on one backend.
runCase :: Int -> Backend -> FilePath -> Expect -> IO CaseResult
runCase secs b path e = do
    t0 <- getMonotonicTime
    o <- observe b secs (expFlags e)
                 (expVerdict e == Just VSat && expEmpty e /= Nothing)
                 [ (c, p) | (c, p, _) <- expProves e ]
                 path
    let (oc, msg) = score b e o
    t1 <- oc `seq` length msg `seq` getMonotonicTime
    return (CaseResult path b oc msg (t1 - t0))

-- * File sets

-- | Directories whose @.logic@ files carry a stated answer.
corpusRoots :: [FilePath]
corpusRoots = ["test/corpus"]

-- | Every corpus file: @test/corpus@ recursively, plus the conflict fixtures
--   under @test/fixtures/domains@ (each states @; expect: unsat@).
listCorpusFiles :: IO [FilePath]
listCorpusFiles = do
    probes <- concat <$> mapM (findLogic True) corpusRoots
    conflicts <- filter ("_conflict.logic" `isSuffixOf`) <$> findLogic False "test/fixtures/domains"
    return (sort probes ++ sort conflicts)

-- | Files for the Z3/CVC5 agreement check.
listAgreementFiles :: IO [FilePath]
listAgreementFiles = sort . concat <$> mapM (findLogic True) ["examples", "ontologic-lib", "test/fixtures"]

findLogic :: Bool -> FilePath -> IO [FilePath]
findLogic recursive dir = do
    exists <- doesDirectoryExist dir
    if not exists then return [] else do
        entries <- sort <$> listDirectory dir
        fmap concat $ mapM (\n -> do
            let p = dir </> n
            isDir <- doesDirectoryExist p
            if isDir
                then if recursive then findLogic True p else return []
                else return [ p | ".logic" `isSuffixOf` n ]) entries

-- | Read a list of @<path> <backend>@ pairs; @#@ starts a comment.
readPairList :: FilePath -> IO (Either String [(FilePath, Backend)])
readPairList path = do
    src <- readFile path
    _ <- evaluate (length src)
    return $ mapM one (contentLines src)
  where
    one l = case words l of
        [f, bn] | Just b <- parseBackend bn -> Right (f, b)
        _ -> Left (path ++ ": malformed line " ++ show l)

-- | Read a list of paths, one per line; @#@ starts a comment.
readFileList :: FilePath -> IO [FilePath]
readFileList path = do
    src <- readFile path
    _ <- evaluate (length src)
    return (map (head' . words) (contentLines src))
  where
    head' (w:_) = w
    head' []    = ""

contentLines :: String -> [String]
contentLines = filter (not . null) . map (trim . takeWhile (/= '#')) . lines

-- * Z3/CVC5 agreement

-- | What a backend said about a file, reduced to what two backends can be
--   compared on. Unknown and timeout are not comparable (they are not answers).
data AgreeView
    = VLint                     -- ^ stopped by the linter (backend-independent)
    | VLoad                     -- ^ failed to load
    | VAnswer String (Maybe [String])  -- ^ "sat"/"unsat"/"error", empties when sat and known
    | VNoAnswer String          -- ^ unknown or timeout
    deriving (Show, Eq)

agreeView :: Observed -> AgreeView
agreeView o
    | obsLoad o /= Nothing = VLoad
    | not (null (obsLint o)) = VLint
    | otherwise = case obsConsist o of
        Nothing -> VNoAnswer "no answer"
        Just ASat -> VAnswer "sat" (case obsCoherence o of
                                      Just (Right es) -> Just es
                                      _ -> Nothing)
        Just AUnsat -> VAnswer "unsat" Nothing
        Just (AError _) -> VAnswer "error" Nothing
        Just (AUnknown m) -> VNoAnswer ("unknown: " ++ m)
        Just (ATimeout m) -> VNoAnswer ("timeout: " ++ m)

-- | Two views disagree when both are answers and they differ: SAT against
--   UNSAT, an error against an answer, or different empty concepts.
disagree :: AgreeView -> AgreeView -> Bool
disagree (VAnswer a ea) (VAnswer b eb)
    | a /= b = True
    | otherwise = case (ea, eb) of
        (Just x, Just y) -> x /= y
        _ -> False
disagree _ _ = False

-- * Parallelism

-- | Map over a list with at most @n@ actions at once (n <= 0: capabilities).
--   Results keep the input order.
parallelMapIO :: Int -> (a -> IO b) -> [a] -> IO [b]
parallelMapIO n f xs = do
    caps <- getNumCapabilities
    sem <- newQSem (if n > 0 then n else max 1 caps)
    vars <- mapM (\x -> do
        v <- newEmptyMVar
        _ <- forkIO (bracket_ (waitQSem sem) (signalQSem sem)
                        (try (f x >>= evaluate) >>= putMVar v))
        return v) xs
    mapM (\v -> takeMVar v >>= either (\ex -> ioError (userError (show (ex :: SomeException)))) return) vars
