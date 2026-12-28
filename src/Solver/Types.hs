-- | What every prover backend shares: the options and the deadline of a run, the result
--   types, and the 'Backend' record a prover implements. A new prover is one module that
--   exports a 'Backend', plus its entry in "Solver".
module Solver.Types
    ( Prover(..)
    , parseProver
    , proverName
    , SolverOptions(..)
    , defaultSolverOptions
    , defaultSolveTimeoutSeconds
    , clampTimeoutSeconds
    , Deadline
    , startRun
    , remainingSeconds
    , withShare
    , RunFailure(..)
    , failureMessage
    , CoherenceReport(..)
    , ConceptAnswer(..)
    , sweepConcepts
    , coherenceMessages
    , UnsatExplanation(..)
    , Backend(..)
    , orElse
    ) where

import OntoLogic (Registry, SolverResult, SubsumptionResult)
import Data.Char (toLower)
import GHC.Clock (getMonotonicTime)

-- | Supported automated theorem prover backends
data Prover
    = Z3
    | CVC5
    | Vampire
    | NativeProver
    | AutoProver
    deriving (Show, Eq, Read)

-- | Options for solver execution, including timeouts and memory limits
data SolverOptions = SolverOptions
    { optTimeoutSeconds :: Maybe Int
    , optMemoryLimitMb  :: Maybe Int
    , optDeadline       :: Maybe Deadline  -- ^ set by 'startRun'; shared by every solver call of the run
    } deriving (Show, Eq)

-- | A point on the monotonic clock, in seconds.
newtype Deadline = Deadline Double
    deriving (Show, Eq, Ord)

-- | Time limit applied when the caller gives none (CLI without -T, REPL, LSP).
defaultSolveTimeoutSeconds :: Int
defaultSolveTimeoutSeconds = 60

-- | Longest limit honoured: one year. Larger values are clamped so the microsecond
--   arithmetic for 'System.Timeout' and the millisecond one for cvc5 and the native
--   prover cannot overflow.
maxTimeoutSeconds :: Int
maxTimeoutSeconds = 31536000

-- | Bring a requested limit into the range every backend handles.
clampTimeoutSeconds :: Int -> Int
clampTimeoutSeconds = max 1 . min maxTimeoutSeconds

-- | The limit in force for a set of options: the clamped request, or the default.
effectiveTimeout :: SolverOptions -> Int
effectiveTimeout = maybe defaultSolveTimeoutSeconds clampTimeoutSeconds . optTimeoutSeconds

-- | Default solver options: a 60 second time limit and no memory limit.
defaultSolverOptions :: SolverOptions
defaultSolverOptions = SolverOptions
    { optTimeoutSeconds = Just defaultSolveTimeoutSeconds
    , optMemoryLimitMb  = Nothing
    , optDeadline       = Nothing
    }

-- | Start the clock. Every solver call made with the returned options draws on the same time
--   limit. Options whose clock already runs are returned unchanged, so a caller that makes
--   several calls starts the run once and the calls themselves do not extend it.
startRun :: SolverOptions -> IO SolverOptions
startRun opts = case optDeadline opts of
    Just _  -> return opts
    Nothing -> do
        now <- getMonotonicTime
        return opts { optDeadline = Just (Deadline (now + fromIntegral (effectiveTimeout opts))) }

-- | Seconds left in the run (the whole limit when the clock has not been started). Zero or
--   less means the time is used up.
remainingSeconds :: SolverOptions -> IO Double
remainingSeconds opts = case optDeadline opts of
    Nothing           -> return (fromIntegral (effectiveTimeout opts))
    Just (Deadline d) -> subtract <$> getMonotonicTime <*> pure d

-- | Options for one of @n@ equal shares of the time that is left.
withShare :: Int -> SolverOptions -> IO SolverOptions
withShare n opts = do
    left <- remainingSeconds opts
    now <- getMonotonicTime
    return opts { optDeadline = Just (Deadline (now + left / fromIntegral (max 1 n))) }

-- | Parse prover string name into a Prover type
parseProver :: String -> Maybe Prover
parseProver s = case map toLower s of
    "z3"        -> Just Z3
    "cvc5"      -> Just CVC5
    "vampire"   -> Just Vampire
    "native"    -> Just NativeProver
    "auto"      -> Just AutoProver
    _           -> Nothing

-- | Human-readable name for the prover
proverName :: Prover -> String
proverName Z3           = "Z3"
proverName CVC5         = "CVC5"
proverName Vampire      = "Vampire"
proverName NativeProver = "Native"
proverName AutoProver   = "Auto (Z3/CVC5/Vampire/Native)"

data RunFailure
    = NotInstalled String   -- ^ executable not found; AutoProver may try the next one
    | SolverFailed String   -- ^ solver ran and failed; report as-is
    deriving (Show, Eq)

failureMessage :: RunFailure -> String
failureMessage (NotInstalled m) = m
failureMessage (SolverFailed m) = m

-- | Which concepts can have an instance. Concepts the solver settled before it gave up or ran
--   out of time are kept; the rest are listed as undecided with the reason.
data CoherenceReport = CoherenceReport
    { cohEmpty       :: [String]
    , cohSatisfiable :: [String]
    , cohUndecided   :: [(String, String)]
    } deriving (Show, Eq)

-- | The answer for one concept.
data ConceptAnswer
    = ConceptEmpty
    | ConceptSatisfiable
    | ConceptOutOfTime
    | ConceptUndecided String
    deriving (Show, Eq)

-- | Check concepts one at a time within the deadline. Each concept first gets an equal share of
--   the time left, so one hard concept cannot starve the others; the ones that ran out of time
--   are then retried with whatever is left. Left aborts the sweep (the backend itself failed).
sweepConcepts :: SolverOptions
              -> (SolverOptions -> String -> IO (Either RunFailure ConceptAnswer))
              -> [String] -> IO (Either RunFailure CoherenceReport)
sweepConcepts opts check names = do
    first <- pass names
    case first of
        Left e -> return (Left e)
        Right answers -> do
            again <- pass [ n | (n, ConceptOutOfTime) <- answers ]
            return $ case again of
                Left e -> Left e
                Right retried -> Right (report [ (n, maybe a id (lookup n retried)) | (n, a) <- answers ])
  where
    pass = go []
    go acc [] = return (Right (reverse acc))
    go acc (n : ns) = do
        left <- remainingSeconds opts
        if left <= 0
            then return (Right (reverse acc ++ [ (m, ConceptOutOfTime) | m <- n : ns ]))
            else do
                share <- withShare (length (n : ns)) opts
                r <- check share n
                case r of
                    Left e  -> return (Left e)
                    Right a -> go ((n, a) : acc) ns
    report answers = CoherenceReport
        { cohEmpty       = [ n | (n, ConceptEmpty) <- answers ]
        , cohSatisfiable = [ n | (n, ConceptSatisfiable) <- answers ]
        , cohUndecided   = concatMap undecided answers
        }
    undecided (n, ConceptOutOfTime)   = [(n, "time limit reached")]
    undecided (n, ConceptUndecided w) = [(n, w)]
    undecided _                       = []

-- | The lines the CLI and the REPL print for a coherence report.
coherenceMessages :: CoherenceReport -> [String]
coherenceMessages (CoherenceReport [] _ []) = ["✅ All concepts are satisfiable (0 empty concepts)."]
coherenceMessages (CoherenceReport empties sats undecided) =
    [ "❌ Unsatisfiable / empty concept(s): " ++ unwords empties | not (null empties) ] ++
    (if null undecided then [] else
        ("⚠️  " ++ show (length undecided) ++ " of " ++ show total ++ " concept(s) could not be decided; "
            ++ show (length sats) ++ " are satisfiable:")
        : [ "   - " ++ n ++ " (" ++ why ++ ")" | (n, why) <- undecided ])
  where
    total = length empties + length sats + length undecided

-- | Result of an unsatisfiable core explanation
data UnsatExplanation = UnsatExplanation
    { unsatCoreNames   :: [String]
    , unsatCoreDetails :: [String]
    } deriving (Show, Eq)

-- | What a prover must provide. Every operation gets options whose clock is running and must
--   stay within 'remainingSeconds'. Left 'NotInstalled' lets a fallback backend take over.
data Backend = Backend
    { beConsistency    :: SolverOptions -> Registry -> IO (Either RunFailure SolverResult)
    , beSubsumption    :: SolverOptions -> Registry -> String -> String -> IO (Either RunFailure SubsumptionResult)
    , beCoherence      :: SolverOptions -> Registry -> IO (Either RunFailure CoherenceReport)
    , beExplain        :: SolverOptions -> Registry -> IO (Either RunFailure UnsatExplanation)
    , beReadsSmtTheory :: Bool  -- ^ answers from the SMT-LIB theory, so its skipped axioms matter
    , beArithmetic     :: Bool  -- ^ gives ordering comparisons their arithmetic meaning
    }

-- | Use the first backend, and the second one where the first is not installed.
orElse :: Backend -> Backend -> Backend
orElse a b = a
    { beConsistency = \o r -> beConsistency a o r `ifMissing` beConsistency b o r
    , beSubsumption = \o r c p -> beSubsumption a o r c p `ifMissing` beSubsumption b o r c p
    , beCoherence   = \o r -> beCoherence a o r `ifMissing` beCoherence b o r
    , beExplain     = \o r -> beExplain a o r `ifMissing` beExplain b o r
    }
  where
    ifMissing first second = do
        res <- first
        case res of
            Left (NotInstalled _) -> second
            _                     -> return res
