-- | The SMT-LIB backends: Z3, CVC5, and any other solver that reads the same text.
module Solver.Smt
    ( smtBackend
    , runZ3Finished
    , runCVC5Finished
    , SmtRunner
    , answerOf
    , explainWithSmt
    , classifyConsistencyOutput
    , coherenceFromSmt
    , parseUnsatCore
    , emitSMTForConsistency
    , emitSMTBase
    ) where

import OntoLogic
import IR (compileRegistry, irClasses, compClassName)
import FOLTheory (buildTheory, buildNamedTheory, theoryText, conceptPred)
import Solver.Types
import Solver.Process
import qualified Data.Map as Map

-- | Send SMT-LIB text to a solver.
type SmtRunner = SolverOptions -> String -> IO (Either RunFailure Finished)

-- | A backend for a solver that reads SMT-LIB with arithmetic. The label names the solver in
--   the message for a run that hit its time limit.
smtBackend :: String -> SmtRunner -> Backend
smtBackend label run = Backend
    { beConsistency = \opts reg ->
        fmap (classifyConsistencyOutput . answerOf label) <$> run opts (emitSMTForConsistency reg)
    , beSubsumption = \opts reg child parent ->
        fmap (subsumptionFromSmt . answerOf label) <$> run opts (subsumptionProblem reg child parent)
    , beCoherence = \opts reg -> do
        let names = map compClassName (irClasses (compileRegistry reg))
        res <- run opts (coherenceProblem reg names)
        return (res >>= either (Left . SolverFailed) Right . coherenceFromSmt names)
    , beExplain = explainWithSmt label run
    , beReadsSmtTheory = True
    , beArithmetic = True
    }

-- | The text to read one verdict from: a run stopped by the time limit is an "unknown".
answerOf :: String -> Finished -> String
answerOf label fin
    | finTimedOut fin = timedOutOutput label
    | otherwise       = finOutput fin

runZ3Finished :: SmtRunner
runZ3Finished opts = runFinished opts "Z3" "z3" $ \secs ->
    ["-in", "-T:" ++ show secs] ++ [ "-memory:" ++ show m | Just m <- [optMemoryLimitMb opts] ]

-- | --incremental: the coherence check uses push/pop, which cvc5 refuses without it.
--   --finite-model-find: the FOL theory is quantified, and cvc5 answers "unknown"
--   on satisfiable quantified input without finite model finding.
runCVC5Finished :: SmtRunner
runCVC5Finished opts = runFinished opts "CVC5" "cvc5" $ \secs ->
    -- Options must precede the "-" stdin marker: cvc5 ignores anything after it.
    [ "--lang=smt2", "--produce-models", "--produce-unsat-cores", "--incremental", "--finite-model-find"
    , "--tlimit=" ++ show (secs * 1000), "-" ]

subsumptionProblem :: Registry -> String -> String -> String
subsumptionProblem reg child parent =
    "(set-logic ALL)\n(declare-sort Entity 0)\n" ++ theoryText (buildTheory reg) ++
    "; Negated goal: some " ++ child ++ " is not a " ++ parent ++ "\n" ++
    "(assert (exists ((x Entity)) (and (" ++ conceptPred child ++ " x) (not (" ++ conceptPred parent ++ " x)))))\n" ++
    "(check-sat)\n(get-model)\n"

-- | One check-sat per concept, in the order of the names.
coherenceProblem :: Registry -> [String] -> String
coherenceProblem reg names =
    "(set-logic ALL)\n(declare-sort Entity 0)\n" ++ theoryText (buildTheory reg) ++ concatMap check names
  where
    check c = "(push 1)\n(assert (exists ((x Entity)) (" ++ conceptPred c ++ " x)))\n(check-sat)\n(pop 1)\n"

-- | Match the verdicts of 'coherenceProblem' to the concepts by position. Only a run stopped by
--   a time limit may answer for fewer concepts than were asked; the answers it did give stand.
coherenceFromSmt :: [String] -> Finished -> Either String CoherenceReport
coherenceFromSmt names fin = case smtVerdicts out of
    Left bad -> Left ("Solver reported an error, so the per-concept answers cannot be trusted: " ++ bad ++ "\n" ++ out)
    Right verdicts
        | length verdicts > length names || (length verdicts < length names && not stopped) ->
            Left ("Expected " ++ show (length names) ++ " solver answers, got " ++ show (length verdicts) ++ ":\n" ++ out)
        | otherwise ->
            let answered = zip names verdicts
                late = [ (n, "time limit reached") | n <- drop (length verdicts) names ]
                -- z3 prints "timeout" for the check it was working on, always last.
                why n | z3Stopped && Just n == lastAnswered = "time limit reached"
                      | otherwise = "solver answered unknown"
                lastAnswered = if null answered then Nothing else Just (fst (last answered))
            in Right CoherenceReport
                { cohEmpty       = [ n | (n, VUnsat) <- answered ]
                , cohSatisfiable = [ n | (n, VSat) <- answered ]
                , cohUndecided   = [ (n, why n) | (n, VUnknown) <- answered ] ++ late
                }
  where
    out = finOutput fin
    z3Stopped = "timeout" `elem` map trim (lines out)
    stopped = finTimedOut fin || z3Stopped

-- | Ask for an unsat core over the named theory.
explainWithSmt :: String -> SmtRunner -> SolverOptions -> Registry -> IO (Either RunFailure UnsatExplanation)
explainWithSmt label run opts reg = do
    let (smtCode, nameMap) = buildNamedTheory reg
    res <- run opts smtCode
    return (res >>= \fin -> either (Left . SolverFailed) Right (parseUnsatCore (answerOf label fin) nameMap))

-- | Verdict on an SMT-LIB consistency run. Exactly one verdict line is an answer; an error
--   line, no verdict, or several verdicts is a solver error, never SAT.
classifyConsistencyOutput :: String -> SolverResult
classifyConsistencyOutput out = case singleVerdict out of
    Left e       -> SolverError (e ++ ":\n" ++ out)
    Right VSat   -> Sat out
    Right VUnsat -> Unsat
    Right VUnknown -> Unknown out

-- | Subsumption verdict from an SMT-LIB run of the negated goal: unsat proves it, sat refutes
--   it, anything else is an error.
subsumptionFromSmt :: String -> SubsumptionResult
subsumptionFromSmt out = case singleVerdict out of
    Left e         -> ProofError (e ++ ":\n" ++ out)
    Right VUnsat   -> Subsumed
    Right VSat     -> NotSubsumed out
    Right VUnknown -> ProofError ("Solver answered unknown:\n" ++ out)

-- | Emit SMT-LIB2 for consistency checking
-- Non-emptiness is NOT asserted here; that is the coherence check (findUnsatConceptsWith).
-- The only constraints are the quantified first-order theory's. Field bounds already
-- reach the solver there, as the guarded axioms they were read from
-- (forall x. C(x) => bound(x)); the public 'Emitters.SMT.emitSMT' output additionally
-- pins those bounds on one prototype constant per class, which would assert that
-- every class has a member and turn an empty class with contradictory bounds into
-- a global "unsat".
emitSMTForConsistency :: Registry -> String
emitSMTForConsistency reg =
    emitSMTBase reg ++
    "; First-order theory\n" ++ theoryText (buildTheory reg) ++
    "(check-sat)\n(get-model)\n"

-- | Emit the base SMT header the first-order theory needs (logic and the Entity sort),
-- without check-sat. Declares no per-class prototype constants and asserts nothing.
emitSMTBase :: Registry -> String
emitSMTBase _ =
    "; SMT-LIB2 Base Declarations generated by OntoLogic Solver\n" ++
    "(set-logic ALL)\n\n" ++
    "; Sort declarations\n" ++
    "(declare-sort Entity 0)\n\n"

-- | Read the answer to @(check-sat) (get-unsat-core)@. Only an @unsat@ verdict followed by the
--   core list is a core: a @sat@ answer (with z3's "core is not available" refusal) means the
--   named theory is satisfiable and has no core, and is not an empty core.
parseUnsatCore :: String -> Map.Map String String -> Either String UnsatExplanation
parseUnsatCore out nameMap = case singleVerdict out of
    Left e -> Left ("Could not extract unsat core: " ++ e ++ ":\n" ++ out)
    Right VSat -> Left "The solver found the theory satisfiable, so there is no unsat core."
    Right VUnknown -> Left ("The solver answered unknown, so there is no unsat core:\n" ++ out)
    Right VUnsat ->
        let afterVerdict = unlines (drop 1 (dropWhile ((/= "unsat") . trim) (lines out)))
        in case balancedGroup (dropWhile (/= '(') afterVerdict) of
            Nothing -> Left ("Could not extract unsat core from solver output:\n" ++ out)
            Just inside ->
                let names = words (map (\c -> if c `elem` ("()" :: String) then ' ' else c) inside)
                in Right (UnsatExplanation names [ Map.findWithDefault n n nameMap | n <- names ])

-- | The text inside the first balanced parenthesis group at the start of a string.
balancedGroup :: String -> Maybe String
balancedGroup ('(' : rest) = go (1 :: Int) rest ""
  where
    go _ [] _ = Nothing
    go d (c : cs) acc
        | c == '(' = go (d + 1) cs (c : acc)
        | c == ')' = if d == 1 then Just (reverse acc) else go (d - 1) cs (c : acc)
        | otherwise = go d cs (c : acc)
balancedGroup _ = Nothing
