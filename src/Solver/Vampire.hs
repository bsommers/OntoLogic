-- | The Vampire backend. It reads the TPTP encoding, which has no arithmetic.
module Solver.Vampire
    ( vampireBackend
    , runVampireFinished
    , vampireArguments
    , classifyVampireOutput
    ) where

import OntoLogic
import IR (compileRegistry, irClasses, compClassName)
import Emitters.TPTP (emitTPTP, emitTPTPSubsumption, emitTPTPCoherence)
import Solver.Types
import Solver.Process
import Solver.Smt (SmtRunner, answerOf, explainWithSmt)
import Data.List (isPrefixOf, nub)

vampireBackend :: Backend
vampireBackend = Backend
    { beConsistency = \opts reg ->
        fmap (classifyVampireOutput . answer) <$> runVampireFinished opts (emitTPTP reg)
    , beSubsumption = \opts reg child parent ->
        fmap (classifySubsumption . answer) <$> runVampireFinished opts (emitTPTPSubsumption reg child parent)
    , beCoherence = \opts reg ->
        sweepConcepts opts (checkConcept reg) (map compClassName (irClasses (compileRegistry reg)))
    -- Vampire has no core over the TPTP encoding here; it is asked through SMT-LIB.
    , beExplain = explainWithSmt label runVampireFinished
    , beReadsSmtTheory = False
    , beArithmetic = False
    }
  where
    answer = answerOf label

label :: String
label = "Vampire"

-- | Run Vampire on TPTP or SMT-LIB text.
runVampireFinished :: SmtRunner
runVampireFinished opts input = runFinished opts label "vampire" (`vampireArguments` input) input

checkConcept :: Registry -> SolverOptions -> String -> IO (Either RunFailure ConceptAnswer)
checkConcept reg opts c = do
    res <- runVampireFinished opts (emitTPTPCoherence reg c)
    return (res >>= classify)
  where
    classify fin
        | finTimedOut fin = Right ConceptOutOfTime
        | otherwise = case vampireStatus (finOutput fin) of
            Left e -> Left (SolverFailed ("Vampire check failed for concept " ++ c ++ ": " ++ e))
            Right w
                | w `elem` ["Unsatisfiable", "ContradictoryAxioms"] -> Right ConceptEmpty
                | w `elem` ["Satisfiable", "CounterSatisfiable"] -> Right ConceptSatisfiable
                | w == "Timeout" -> Right ConceptOutOfTime
                | otherwise -> Right (ConceptUndecided ("Vampire check inconclusive: " ++ w))

classifySubsumption :: String -> SubsumptionResult
classifySubsumption out = case vampireStatus out of
    Left e -> ProofError e
    Right w
        | w == "Theorem" -> Subsumed
        | w `elem` ["CounterSatisfiable", "Satisfiable"] -> NotSubsumed out
        | vampireUnknownStatus w -> ProofError ("Vampire could not decide (" ++ w ++ ")")
        | otherwise -> ProofError ("Vampire answered with unexpected status " ++ w ++ ":\n" ++ out)

-- | Command line for Vampire with a limit in seconds. The input syntax is always named: left to
--   "auto", Vampire retries a TPTP problem it could not parse as SMT-LIB on the already drained
--   stdin, and the empty second read has been answered as satisfiable.
vampireArguments :: Int -> String -> [String]
vampireArguments secs input
    | isSmt = ["--input_syntax", "smtlib2", "--mode", "smtcomp", "-t", show secs, "/dev/stdin"]
    | otherwise = ["--input_syntax", "tptp", "--mode", "casc", "-t", show secs, "/dev/stdin"]
  where
    isSmt = any (`isPrefixOf` trimStart input) [";", "(", "set-logic"]

-- | The SZS status words of Vampire output.
szsStatuses :: String -> [String]
szsStatuses out =
    [ w | l <- lines out
        , let l' = dropWhile (`elem` ("% \t" :: String)) l
        , "SZS status " `isPrefixOf` l'
        , (w : _) <- [words (drop (length ("SZS status " :: String)) l')] ]

-- | Vampire's single SZS status, falling back to a plain SMT-LIB verdict (smtcomp mode).
vampireStatus :: String -> Either String String
vampireStatus out
    | Just why <- vampireFailure out = Left ("Vampire could not read the problem: " ++ why ++ "\n" ++ out)
    | otherwise = case nub (szsStatuses out) of
        [w] -> Right w
        []  -> case singleVerdict out of
            Right VSat     -> Right "Satisfiable"
            Right VUnsat   -> Right "Unsatisfiable"
            Right VUnknown -> Right "Unknown"
            Left e         -> Left ("Vampire gave no usable answer (" ++ e ++ "):\n" ++ out)
        ws  -> Left ("Vampire printed conflicting statuses " ++ unwords ws ++ ":\n" ++ out)

-- | Statuses that mean the search ended without an answer.
vampireUnknownStatus :: String -> Bool
vampireUnknownStatus w = w `elem` ["Timeout", "GaveUp", "ResourceOut", "MemoryOut", "Incomplete", "Unknown", "Stopped"]

-- | Verdict on a consistency problem sent to Vampire. Only a status that says the axioms
--   are satisfiable or unsatisfiable is an answer; give-up statuses are unknown, anything
--   else is an error.
classifyVampireOutput :: String -> SolverResult
classifyVampireOutput out = case vampireStatus out of
    Left e -> SolverError e
    Right w
        | w `elem` ["Satisfiable", "CounterSatisfiable"] -> Sat out
        | w `elem` ["Unsatisfiable", "ContradictoryAxioms"] -> Unsat
        | vampireUnknownStatus w -> Unknown out
        | otherwise -> SolverError ("Vampire answered with unexpected status " ++ w ++ ":\n" ++ out)
