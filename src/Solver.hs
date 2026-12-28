-- | Entry points for every prover. Each call runs against one deadline: pass options through
--   'startRun' to share it between calls. The provers live in "Solver.Smt", "Solver.Vampire"
--   and "Solver.Native"; 'backendFor' is the only place that lists them.
module Solver
    ( SolverResult(..)
    , solverExitCode
    , partialVerdict
    , partialMessage
    , SubsumptionResult(..)
    , Prover(..)
    , SolverOptions(..)
    , defaultSolverOptions
    , RunFailure(..)
    , classifyOutput
    , classifyConsistencyOutput
    , classifyVampireOutput
    , vampireArguments
    , startRun
    , remainingSeconds
    , CoherenceReport(..)
    , ConceptAnswer(..)
    , sweepConcepts
    , coherenceMessages
    , checkCoherenceWith
    , checkCoherenceWithOptions
    , coherenceFromSmt
    , Finished(..)
    , runFinished
    , runFinishedWith
    , backendFor
    , parseUnsatCore
    , usesEquality
    , usesSmtTheory
    , clampTimeoutSeconds
    , defaultSolveTimeoutSeconds
    , runBinary
    , wallClockGraceSeconds
    , parseProver
    , resolveProver
    , proverName
    , runProver
    , runProverWithOptions
    , runProverRaw
    , runProverRawWithOptions
    , runZ3
    , runCVC5
    , runVampire
    , runVampireTPTP
    , checkConsistency
    , checkConsistencyWith
    , checkConsistencyWithOptions
    , proveSubsumption
    , proveSubsumptionWith
    , proveSubsumptionWithOptions
    , classifyTableauSubsumption
    , findUnsatConcepts
    , findUnsatConceptsWith
    , findUnsatConceptsWithOptions
    , parseUnsatConceptVerdicts
    , emitSMTForConsistency
    , emitSMTBase
    , untranslatedAxioms
    , backendWithoutArithmetic
    , arithmeticCaveat
    , worst
    , extractModel
    , UnsatExplanation(..)
    , explainUnsat
    , explainUnsatWith
    , explainUnsatWithOptions
    ) where

import OntoLogic
import FOLTheory (buildTheory, theorySkipped)
import Solver.Types
import Solver.Process
import Solver.Smt
import Solver.Vampire
import Solver.Native
import System.Exit (ExitCode(..))
import System.Directory (findExecutable)
import Data.List (isInfixOf)
import Data.Maybe (isJust, isNothing)

-- | The backend behind each prover name. 'AutoProver' sends SMT-LIB to the first external
--   solver on PATH and uses the native prover when there is none.
backendFor :: Prover -> Backend
backendFor Z3           = smtBackend "Z3" runZ3Finished
backendFor CVC5         = smtBackend "CVC5" runCVC5Finished
backendFor Vampire      = vampireBackend
backendFor NativeProver = nativeBackend
backendFor AutoProver   = smtBackend "The solver" runFirstInstalled `orElse` nativeBackend

-- | Fall through only when a solver is not installed; a real failure is reported.
runFirstInstalled :: SmtRunner
runFirstInstalled opts input = go [runZ3Finished, runCVC5Finished, runVampireFinished]
  where
    go [] = return (Left (NotInstalled "No compatible SMT solver found in PATH (tried z3, cvc5, vampire). Please install Z3 or CVC5."))
    go (run : rest) = do
        r <- run opts input
        case r of
            Left (NotInstalled _) -> go rest
            _                     -> return r

-- | Run raw SMT-LIB2 or TPTP code through the selected prover, keeping what a stopped run printed.
runFinishedWith :: SolverOptions -> Prover -> String -> IO (Either RunFailure Finished)
runFinishedWith opts0 p input = do
    opts <- startRun opts0
    case p of
        Z3           -> runZ3Finished opts input
        CVC5         -> runCVC5Finished opts input
        Vampire      -> runVampireFinished opts input
        AutoProver   -> runFirstInstalled opts input
        NativeProver -> return (Left (SolverFailed "NativeProver operates on in-memory AST/CNF. Use checkConsistency, proveSubsumption, or findUnsatConcepts."))

-- | Run raw SMT-LIB2 or TPTP code through the selected prover backend with options
runProverRawWithOptions :: SolverOptions -> Prover -> String -> IO (Either RunFailure String)
runProverRawWithOptions opts p input = fmap (answerOf (proverName p)) <$> runFinishedWith opts p input

-- | Run raw SMT-LIB2 or TPTP code through the selected prover backend
runProverRaw :: Prover -> String -> IO (Either RunFailure String)
runProverRaw = runProverRawWithOptions defaultSolverOptions

-- | Run raw SMT-LIB2 or TPTP code through the selected prover backend with options
runProverWithOptions :: SolverOptions -> Prover -> String -> IO (Either String String)
runProverWithOptions opts p smtInput = either (Left . failureMessage) Right <$> runProverRawWithOptions opts p smtInput

-- | Run raw SMT-LIB2 code through the selected SMT solver backend
runProver :: Prover -> String -> IO (Either String String)
runProver = runProverWithOptions defaultSolverOptions

-- | Parse a --prover value; Nothing means the default (auto).
resolveProver :: Maybe String -> Either String Prover
resolveProver Nothing = Right AutoProver
resolveProver (Just s) =
    maybe (Left ("Unknown prover '" ++ s ++ "'. Valid options: z3, cvc5, vampire, native, auto")) Right (parseProver s)

-- | CLI exit code for a consistency result: 0 = SAT, 1 = UNSAT or error, 2 = unknown.
solverExitCode :: SolverResult -> ExitCode
solverExitCode (Sat _)         = ExitSuccess
solverExitCode Unsat           = ExitFailure 1
solverExitCode (SolverError _) = ExitFailure 1
solverExitCode (Unknown _)     = ExitFailure 2

-- | Message for a satisfiable answer that covers only part of the theory.
partialMessage :: Int -> String
partialMessage n = "The axioms that were checked are consistent, but " ++ show n
    ++ " axiom(s) could not be checked, so consistency of the whole ontology is unknown."

-- | A satisfiable answer is a verdict on the axioms actually sent. When @n@ axioms were not
--   sent, SAT becomes unknown; UNSAT stands (a contradictory subset contradicts the whole).
partialVerdict :: Int -> SolverResult -> SolverResult
partialVerdict n (Sat _) | n > 0 = Unknown (partialMessage n)
partialVerdict _ r = r

-- | The most severe of several exit codes: failure beats unknown beats success.
worst :: [ExitCode] -> ExitCode
worst codes
    | ExitFailure 1 `elem` codes = ExitFailure 1
    | ExitFailure 2 `elem` codes = ExitFailure 2
    | otherwise = ExitSuccess

-- | Axioms the SMT encoding leaves out, with the reason.
untranslatedAxioms :: Registry -> [(FOL, String)]
untranslatedAxioms = theorySkipped . buildTheory

-- | The backend that answers for this prover, when that backend has no arithmetic and so reads
--   ordering comparisons as uninterpreted predicates: the native prover, and Vampire on the
--   TPTP encoding. 'AutoProver' reaches the native prover only when no external solver is on
--   PATH; otherwise it sends SMT-LIB, where comparisons keep their arithmetic meaning.
backendWithoutArithmetic :: Prover -> IO (Maybe Prover)
backendWithoutArithmetic AutoProver = do
    found <- mapM findExecutable ["z3", "cvc5", "vampire"]
    return (if all isNothing found then Just NativeProver else Nothing)
backendWithoutArithmetic p = return (if beArithmetic (backendFor p) then Nothing else Just p)

-- | Caveat for an all-clear answer (SAT, every concept satisfiable, not subsumed) from a backend
--   without arithmetic, on a theory that uses ordering comparisons. Such an answer can be wrong
--   where the conflict needs arithmetic, so callers show this next to it. UNSAT needs no caveat:
--   the background axioms given to these backends hold for every number.
arithmeticCaveat :: Prover -> Registry -> IO (Maybe String)
arithmeticCaveat p reg
    | usesOrderingComparison reg = fmap caveat <$> backendWithoutArithmetic p
    | otherwise = return Nothing
  where
    caveat backend =
        who backend ++ " checks this theory without arithmetic: it catches numeric bounds that " ++
        "directly exclude each other, but can miss conflicts that need arithmetic. " ++
        "Confirm this answer with z3 or cvc5."
    who NativeProver = "The native prover"
    who other        = proverName other

-- | Run raw SMT-LIB2 code through the Z3 solver via standard input
runZ3 :: String -> IO (Either String String)
runZ3 = runProver Z3

-- | Run raw SMT-LIB2 code through the CVC5 solver via standard input
runCVC5 :: String -> IO (Either String String)
runCVC5 = runProver CVC5

-- | Run raw SMT-LIB2 code through the Vampire prover via standard input
runVampire :: String -> IO (Either String String)
runVampire = runProver Vampire

-- | Run raw TPTP FOF problem through the Vampire prover
runVampireTPTP :: String -> IO (Either String String)
runVampireTPTP = runProver Vampire

-- | Check consistency and satisfiability of the entire ontology registry with specified solver options and prover
checkConsistencyWithOptions :: SolverOptions -> Prover -> Registry -> IO SolverResult
checkConsistencyWithOptions opts0 p reg = do
    opts <- startRun opts0
    either (SolverError . failureMessage) id <$> beConsistency (backendFor p) opts reg

-- | Check consistency and satisfiability of the entire ontology registry with specified prover
checkConsistencyWith :: Prover -> Registry -> IO SolverResult
checkConsistencyWith = checkConsistencyWithOptions defaultSolverOptions

-- | Check consistency and satisfiability using automatic prover selection
checkConsistency :: Registry -> IO SolverResult
checkConsistency = checkConsistencyWith AutoProver

-- | Prove whether ConceptA is subsumed by ConceptB (A ⊑ B) with specified solver options and prover
proveSubsumptionWithOptions :: SolverOptions -> Prover -> Registry -> String -> String -> IO SubsumptionResult
proveSubsumptionWithOptions opts0 p reg child parent
    | not (null unknown) = return (ProofError ("Unknown concept(s): " ++ unwords unknown))
    | otherwise = do
        opts <- startRun opts0
        either (ProofError . failureMessage) id <$> beSubsumption (backendFor p) opts reg child parent
  where
    unknown = filter (`notElem` map fst (concepts reg)) [child, parent]

-- | Prove whether ConceptA is subsumed by ConceptB (A ⊑ B) with specified prover
proveSubsumptionWith :: Prover -> Registry -> String -> String -> IO SubsumptionResult
proveSubsumptionWith = proveSubsumptionWithOptions defaultSolverOptions

-- | Prove whether ConceptA is subsumed by ConceptB (A ⊑ B) using AutoProver
proveSubsumption :: Registry -> String -> String -> IO SubsumptionResult
proveSubsumption = proveSubsumptionWith AutoProver

-- | Decide for every concept whether it can have an instance. Left means the check itself failed;
--   concepts left open by a limit are reported next to the ones that were decided.
checkCoherenceWithOptions :: SolverOptions -> Prover -> Registry -> IO (Either String CoherenceReport)
checkCoherenceWithOptions opts0 p reg = do
    opts <- startRun opts0
    either (Left . failureMessage) Right <$> beCoherence (backendFor p) opts reg

checkCoherenceWith :: Prover -> Registry -> IO (Either String CoherenceReport)
checkCoherenceWith = checkCoherenceWithOptions defaultSolverOptions

-- | The unsatisfiable concepts, when every concept was decided; Left otherwise. Use
--   'checkCoherenceWithOptions' to keep the answers of a partial run.
findUnsatConceptsWithOptions :: SolverOptions -> Prover -> Registry -> IO (Either String [String])
findUnsatConceptsWithOptions opts p reg = (>>= allDecided) <$> checkCoherenceWithOptions opts p reg

allDecided :: CoherenceReport -> Either String [String]
allDecided rep = case cohUndecided rep of
    [] -> Right (cohEmpty rep)
    us -> Left ("Solver answered unknown for: " ++ unwords (map fst us)
                ++ concat [ "\n   - " ++ n ++ " (" ++ why ++ ")" | (n, why) <- us ])

-- | Find all unsatisfiable concepts in one solver run; Left if the solver could not decide.
findUnsatConceptsWith :: Prover -> Registry -> IO (Either String [String])
findUnsatConceptsWith = findUnsatConceptsWithOptions defaultSolverOptions

-- | 'allDecided' over the output of a finished SMT-LIB coherence run.
parseUnsatConceptVerdicts :: [String] -> String -> Either String [String]
parseUnsatConceptVerdicts names out = coherenceFromSmt names (Finished out False) >>= allDecided

-- | Find all unsatisfiable (logically empty/contradictory) concepts using AutoProver
findUnsatConcepts :: Registry -> IO (Either String [String])
findUnsatConcepts = findUnsatConceptsWith AutoProver

-- | Extract model valuation s-expression from a Sat result
extractModel :: SolverResult -> Maybe String
extractModel (Sat out) =
    let lns = lines out
    in if "SZS output start Definitions and Model Updates." `isInfixOf` out
       then
           let modelLines = takeWhile (/= "% SZS output end Definitions and Model Updates.")
                          . drop 1
                          . dropWhile (/= "% SZS output start Definitions and Model Updates.")
                          $ lns
           in Just (unlines modelLines)
       else case dropWhile (/= "sat") (map trimStart lns) of
           ("sat":rest) -> Just (unlines rest)
           _            -> Just out
extractModel _ = Nothing

-- | Run SMT with :produce-unsat-cores to identify conflicting axioms with default AutoProver
explainUnsat :: Registry -> IO (Either String UnsatExplanation)
explainUnsat = explainUnsatWith AutoProver

-- | Run SMT with :produce-unsat-cores to identify conflicting axioms with specified options and prover
explainUnsatWithOptions :: SolverOptions -> Prover -> Registry -> IO (Either String UnsatExplanation)
explainUnsatWithOptions opts0 p reg = do
    opts <- startRun opts0
    either (Left . failureMessage) Right <$> beExplain (backendFor p) opts reg

-- | Run SMT with :produce-unsat-cores to identify conflicting axioms with specified prover
explainUnsatWith :: Prover -> Registry -> IO (Either String UnsatExplanation)
explainUnsatWith = explainUnsatWithOptions defaultSolverOptions

-- | Whether a prover answers from the SMT-LIB theory ('untranslatedAxioms' describes what that
--   theory leaves out). Vampire reads the TPTP encoding and the native prover the clausal one,
--   so the SMT notice does not apply to them. 'AutoProver' sends SMT-LIB to whichever external
--   solver it finds, and uses the native prover only when there is none.
usesSmtTheory :: Prover -> IO Bool
usesSmtTheory AutoProver = any isJust <$> mapM findExecutable ["z3", "cvc5", "vampire"]
usesSmtTheory p          = return (beReadsSmtTheory (backendFor p))
