module Solver
    ( SolverResult(..)
    , solverExitCode
    , SubsumptionResult(..)
    , Prover(..)
    , RunFailure(..)
    , classifyOutput
    , parseProver
    , resolveProver
    , proverName
    , runProver
    , runZ3
    , runCVC5
    , runVampire
    , checkConsistency
    , checkConsistencyWith
    , proveSubsumption
    , proveSubsumptionWith
    , findUnsatConcepts
    , findUnsatConceptsWith
    , emitSMTForConsistency
    , emitSMTBase
    , untranslatedAxioms
    , worst
    , extractModel
    , UnsatExplanation(..)
    , explainUnsat
    , explainUnsatWith
    ) where

import OntoLogic
import IR
import Emitters.SMT (emitSMTDeclarations, mapSmtType)
import FOLTheory (buildTheory, theoryText, theorySkipped, conceptPred, relPred, propFun, envRelations, envProps, envRelSigs, makeEnv, translate)
import System.Process (readProcessWithExitCode)
import System.Exit (ExitCode(..))
import System.IO.Error (isDoesNotExistError)
import Control.Exception (try, IOException)
import Data.List (isPrefixOf, isInfixOf, nub)
import Data.Char (toLower)
import qualified Data.Map as Map

-- | Supported automated theorem prover backends
data Prover
    = Z3
    | CVC5
    | Vampire
    | AutoProver
    deriving (Show, Eq, Read)

-- | Parse prover string name into a Prover type
parseProver :: String -> Maybe Prover
parseProver s = case map toLower s of
    "z3"      -> Just Z3
    "cvc5"    -> Just CVC5
    "vampire" -> Just Vampire
    "auto"    -> Just AutoProver
    _         -> Nothing

-- | Human-readable name for the prover
proverName :: Prover -> String
proverName Z3         = "Z3"
proverName CVC5       = "CVC5"
proverName Vampire    = "Vampire"
proverName AutoProver = "Auto (Z3/CVC5/Vampire)"

data SolverResult
    = Sat String
    | Unsat
    | Unknown String
    | SolverError String
    deriving (Show, Eq)

data SubsumptionResult
    = Subsumed
    | NotSubsumed String
    | ProofError String
    deriving (Show, Eq)

data RunFailure
    = NotInstalled String   -- ^ executable not found; AutoProver may try the next one
    | SolverFailed String   -- ^ solver ran and failed; report as-is
    deriving (Show, Eq)

failureMessage :: RunFailure -> String
failureMessage (NotInstalled m) = m
failureMessage (SolverFailed m) = m

trimStart :: String -> String
trimStart = dropWhile (`elem` (" \t\r\n" :: String))

-- | Decide whether a finished solver run produced a usable answer.
-- A leading sat/unsat/unknown verdict is kept even with a non-zero exit (e.g. get-model after unsat).
classifyOutput :: String -> ExitCode -> String -> String -> Either RunFailure String
classifyOutput label code out err
    | any (`isPrefixOf` trimmed) ["sat", "unsat", "unknown"] = Right out
    | code == ExitSuccess && not ("(error" `isInfixOf` out) = Right out
    | otherwise = Left (SolverFailed (label ++ " failed (" ++ show code ++ "):\n" ++ trimStart (out ++ err)))
  where
    trimmed = trimStart out

runBinary :: String -> FilePath -> [String] -> String -> IO (Either RunFailure String)
runBinary label exe args smtInput = do
    result <- try (readProcessWithExitCode exe args smtInput) :: IO (Either IOException (ExitCode, String, String))
    return $ case result of
        Left ex
            | isDoesNotExistError ex ->
                Left (NotInstalled ("Failed to execute " ++ label ++ " solver: " ++ show ex ++ "\nEnsure '" ++ exe ++ "' is installed and available in PATH."))
            | otherwise -> Left (SolverFailed ("Failed to execute " ++ label ++ " solver: " ++ show ex))
        Right (code, out, err) -> classifyOutput label code out err

runProverRaw :: Prover -> String -> IO (Either RunFailure String)
runProverRaw Z3 = runBinary "Z3" "z3" ["-in"]
-- --incremental: the coherence check uses push/pop, which cvc5 refuses without it.
-- --finite-model-find: the FOL theory is quantified, and cvc5 answers "unknown"
-- on satisfiable quantified input without finite model finding.
runProverRaw CVC5 = runBinary "CVC5" "cvc5" ["--lang=smt2", "--produce-models", "--incremental", "--finite-model-find", "-"]
runProverRaw Vampire = runBinary "Vampire" "vampire" ["--input_syntax", "smtlib2", "--mode", "smtcomp", "-"]
runProverRaw AutoProver = \smtInput -> tryEach smtInput [Z3, CVC5, Vampire]
  where
    -- Fall through only when a solver is not installed; a real failure is reported.
    tryEach _ [] = return (Left (NotInstalled "No compatible SMT solver found in PATH (tried z3, cvc5, vampire). Please install Z3 or CVC5."))
    tryEach smtIn (p:ps) = do
        r <- runProverRaw p smtIn
        case r of
            Left (NotInstalled _) -> tryEach smtIn ps
            other -> return other

-- | Run raw SMT-LIB2 code through the selected SMT solver backend
runProver :: Prover -> String -> IO (Either String String)
runProver p smtInput = either (Left . failureMessage) Right <$> runProverRaw p smtInput

-- | Parse a --prover value; Nothing means the default (auto).
resolveProver :: Maybe String -> Either String Prover
resolveProver Nothing = Right AutoProver
resolveProver (Just s) =
    maybe (Left ("Unknown prover '" ++ s ++ "'. Valid options: z3, cvc5, vampire, auto")) Right (parseProver s)

-- | CLI exit code for a consistency result: 0 = SAT, 1 = UNSAT or error, 2 = unknown.
solverExitCode :: SolverResult -> ExitCode
solverExitCode (Sat _)         = ExitSuccess
solverExitCode Unsat           = ExitFailure 1
solverExitCode (SolverError _) = ExitFailure 1
solverExitCode (Unknown _)     = ExitFailure 2

-- | The most severe of several exit codes: failure beats unknown beats success.
worst :: [ExitCode] -> ExitCode
worst codes
    | ExitFailure 1 `elem` codes = ExitFailure 1
    | ExitFailure 2 `elem` codes = ExitFailure 2
    | otherwise = ExitSuccess

-- | Axioms the SMT encoding leaves out, with the reason.
untranslatedAxioms :: Registry -> [(FOL, String)]
untranslatedAxioms = theorySkipped . buildTheory

-- | Run raw SMT-LIB2 code through the Z3 solver via standard input
runZ3 :: String -> IO (Either String String)
runZ3 = runProver Z3

-- | Run raw SMT-LIB2 code through the CVC5 solver via standard input
runCVC5 :: String -> IO (Either String String)
runCVC5 = runProver CVC5

-- | Run raw SMT-LIB2 code through the Vampire prover via standard input
runVampire :: String -> IO (Either String String)
runVampire = runProver Vampire

-- | Check consistency and satisfiability of the entire ontology registry with specified prover
checkConsistencyWith :: Prover -> Registry -> IO SolverResult
checkConsistencyWith p reg = do
    let smtCode = emitSMTForConsistency reg
    res <- runProver p smtCode
    case res of
        Left err -> return (SolverError err)
        Right out ->
            let trimmed = trimStart out
            in if "sat" `isPrefixOf` trimmed
               then return (Sat out)
               else if "unsat" `isPrefixOf` trimmed
               then return Unsat
               else return (Unknown out)

-- | Check consistency and satisfiability using automatic prover selection
checkConsistency :: Registry -> IO SolverResult
checkConsistency = checkConsistencyWith AutoProver

-- | Prove whether ConceptA is subsumed by ConceptB (A ⊑ B) with specified prover
proveSubsumptionWith :: Prover -> Registry -> String -> String -> IO SubsumptionResult
proveSubsumptionWith p reg child parent
    | not (null unknown) = return (ProofError ("Unknown concept(s): " ++ unwords unknown))
    | otherwise = do
        let smt = "(set-logic ALL)\n(declare-sort Entity 0)\n" ++ theoryText (buildTheory reg) ++
                  "; Negated goal: some " ++ child ++ " is not a " ++ parent ++ "\n" ++
                  "(assert (exists ((x Entity)) (and (" ++ conceptPred child ++ " x) (not (" ++ conceptPred parent ++ " x)))))\n" ++
                  "(check-sat)\n(get-model)\n"
        res <- runProver p smt
        return $ case res of
            Left err -> ProofError err
            Right out
                | "unsat" `isPrefixOf` trimStart out -> Subsumed
                | "sat" `isPrefixOf` trimStart out   -> NotSubsumed out
                | otherwise                          -> ProofError out
  where
    unknown = filter (`notElem` map fst (concepts reg)) [child, parent]

-- | Prove whether ConceptA is subsumed by ConceptB (A ⊑ B) using AutoProver
proveSubsumption :: Registry -> String -> String -> IO SubsumptionResult
proveSubsumption = proveSubsumptionWith AutoProver

-- | Find all unsatisfiable concepts in one solver run; Left if the solver could not decide.
findUnsatConceptsWith :: Prover -> Registry -> IO (Either String [String])
findUnsatConceptsWith p reg = do
    let names = map compClassName (irClasses (compileRegistry reg))
        check c = "(push 1)\n(assert (exists ((x Entity)) (" ++ conceptPred c ++ " x)))\n(check-sat)\n(pop 1)\n"
        smt = "(set-logic ALL)\n(declare-sort Entity 0)\n" ++ theoryText (buildTheory reg) ++ concatMap check names
    res <- runProver p smt
    return $ do
        out <- res
        let verdicts = filter (`elem` ["sat", "unsat", "unknown"]) (map (filter (`notElem` (" \t\r" :: String))) (lines out))
        if length verdicts /= length names
            then Left ("Expected " ++ show (length names) ++ " solver answers, got " ++ show (length verdicts) ++ ":\n" ++ out)
            else case [ n | (n, "unknown") <- zip names verdicts ] of
                []       -> Right [ n | (n, "unsat") <- zip names verdicts ]
                unknowns -> Left ("Solver answered unknown for: " ++ unwords unknowns)

-- | Find all unsatisfiable (logically empty/contradictory) concepts using AutoProver
findUnsatConcepts :: Registry -> IO (Either String [String])
findUnsatConcepts = findUnsatConceptsWith AutoProver

-- | Emit SMT-LIB2 for consistency checking
-- Non-emptiness is NOT asserted here; that is the coherence check (findUnsatConceptsWith).
emitSMTForConsistency :: Registry -> String
emitSMTForConsistency reg =
    emitSMTBase reg ++
    "; First-order theory\n" ++ theoryText (buildTheory reg) ++
    "(check-sat)\n(get-model)\n"

-- | Emit base SMT declarations without check-sat
emitSMTBase :: Registry -> String
emitSMTBase reg =
    "; SMT-LIB2 Base Declarations generated by OntoLogic Solver\n" ++
    "(set-logic ALL)\n\n" ++
    emitSMTDeclarations reg

-- | Extract model valuation s-expression from a Sat result
extractModel :: SolverResult -> Maybe String
extractModel (Sat out) =
    let lns = lines out
    in case dropWhile (/= "sat") (map trimStart lns) of
        ("sat":rest) -> Just (unlines rest)
        _            -> Just out
extractModel _ = Nothing

-- | Result of an unsatisfiable core explanation
data UnsatExplanation = UnsatExplanation
    { unsatCoreNames   :: [String]
    , unsatCoreDetails :: [String]
    } deriving (Show, Eq)

-- | Run SMT with :produce-unsat-cores to identify conflicting axioms with default AutoProver
explainUnsat :: Registry -> IO (Either String UnsatExplanation)
explainUnsat = explainUnsatWith AutoProver

-- | Run SMT with :produce-unsat-cores to identify conflicting axioms with specified prover
explainUnsatWith :: Prover -> Registry -> IO (Either String UnsatExplanation)
explainUnsatWith p reg = do
    let (smtCode, nameMap) = emitSMTForUnsatCore reg
    res <- runProver p smtCode
    case res of
        Left err -> return (Left err)
        Right out ->
            let lns = lines (trimStart out)
            in case lns of
                ("unsat":coreLine:_) ->
                    let names = words (filter (`notElem` ("():\r\n" :: String)) coreLine)
                        details = [ Map.findWithDefault n n nameMap | n <- names ]
                    in return (Right (UnsatExplanation names details))
                ("sat":_) ->
                    return (Right (UnsatExplanation [] []))
                _ ->
                    case [ l | l <- lns, "(" `isPrefixOf` l && not ("(error" `isPrefixOf` l) ] of
                        (c:_) ->
                            let names = words (filter (`notElem` ("():\r\n" :: String)) c)
                                details = [ Map.findWithDefault n n nameMap | n <- names ]
                            in return (Right (UnsatExplanation names details))
                        [] -> return (Left ("Could not extract unsat core from solver output:\n" ++ out))

-- | Emit SMT-LIB2 with :produce-unsat-cores and named assertions for tracking contradictions
emitSMTForUnsatCore :: Registry -> (String, Map.Map String String)
emitSMTForUnsatCore reg =
    let base = emitSMTBase reg
        conceptNames = nub (map fst (concepts reg))
        hierPairs = [ (c, p) | (c, Just p) <- nub (concepts reg), p `elem` conceptNames ]
        hierEntries = [ ( "hier_" ++ sanitizeIdent c ++ "_" ++ sanitizeIdent p
                        , "(assert (! (forall ((x Entity)) (=> (" ++ conceptPred c ++ " x) (" ++ conceptPred p ++ " x))) :named hier_" ++ sanitizeIdent c ++ "_" ++ sanitizeIdent p ++ "))\n"
                        , "Subclass hierarchy: " ++ c ++ " ⊑ " ++ p
                        )
                      | (c, p) <- hierPairs
                      ]
        env = makeEnv reg
        axResults = [ (ax, translate env [] ax) | ax <- axioms reg ]
        axEntries = [ ( "ax_" ++ show idx
                      , "(assert (! " ++ s ++ " :named ax_" ++ show idx ++ "))\n"
                      , "Axiom #" ++ show idx ++ ": " ++ show ax
                      )
                    | (idx, (ax, Right s)) <- zip ([1..] :: [Int]) axResults
                    ]
        nameMap = Map.fromList [ (name, desc) | (name, _, desc) <- hierEntries ++ axEntries ]
        declsOnly = concatMap (\c -> "(declare-fun " ++ conceptPred c ++ " (Entity) Bool)\n") conceptNames ++
                    concatMap (\r ->
                        let sig = Map.findWithDefault ["Entity", "Entity"] r (envRelSigs env)
                            sorts = map (const "Entity") sig
                        in "(declare-fun " ++ relPred r ++ " (" ++ unwords sorts ++ ") Bool)\n"
                    ) (envRelations env) ++
                    concatMap (\(p, t) -> "(declare-fun " ++ propFun p ++ " (Entity) " ++ mapSmtType t ++ ")\n") (Map.toList (envProps env))
        smt = "(set-option :produce-unsat-cores true)\n" ++
              base ++
              "; First-order theory declarations\n" ++
              declsOnly ++
              "; Named Assertions for Unsat Core Tracking\n" ++
              concat [ stmt | (_, stmt, _) <- hierEntries ++ axEntries ] ++
              "(check-sat)\n(get-unsat-core)\n"
    in (smt, nameMap)
