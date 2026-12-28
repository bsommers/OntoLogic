-- | The built-in backend: resolution over the clausal theory, with the tableau used only to
--   find a countermodel to print. It needs no external program and has no arithmetic.
module Solver.Native
    ( nativeBackend
    , classifyTableauSubsumption
    , usesEquality
    ) where

import OntoLogic
import IR (compileRegistry, irClasses, compClassName)
import IR.CNF (CNFTerm(..), Literal(..), Clause(..), CNFTheory(..), formatClause, getClauses)
import IR.Clausify (clausifyTheory)
import Prover.Tableau (proveTableauClauses, defaultTableauConfig, TableauConfig(..), TableauResult(..), TableauStatus(..), formatCounterModel)
import Prover.Resolution (proveResolution, defaultConfig, ProverConfig(..), ProverResult(..), ProverStatus(..), DerivationNode(..), Derivation(..), ClauseId(..))
import Solver.Types
import qualified Data.Set as Set

nativeBackend :: Backend
nativeBackend = Backend
    { beConsistency = \opts reg ->
        if usesEquality reg then return (Right (Unknown nativeEqualityMessage)) else Right <$> consistency opts reg
    , beSubsumption = \opts reg child parent ->
        if usesEquality reg then return (Right (ProofError nativeEqualityMessage)) else Right <$> subsumption opts reg child parent
    , beCoherence = \opts reg ->
        if usesEquality reg then return (Left (SolverFailed nativeEqualityMessage)) else coherence opts reg
    , beExplain = \opts reg ->
        if usesEquality reg then return (Left (SolverFailed nativeEqualityMessage)) else explain opts reg
    , beReadsSmtTheory = False
    , beArithmetic = False
    }

-- | Milliseconds left in the run, at least one: the provers then time out at once.
remainingMs :: SolverOptions -> IO Int
remainingMs opts = max 1 . ceiling . (* 1000) <$> remainingSeconds opts

resolve :: SolverOptions -> CNFTheory -> IO ProverResult
resolve opts cnf = do
    ms <- remainingMs opts
    proveResolution (defaultConfig { cfgTimeoutMs = Just ms }) cnf

consistency :: SolverOptions -> Registry -> IO SolverResult
consistency opts reg = do
    res <- resolve opts (clausifyTheory reg)
    return $ case prStatus res of
        Proved      -> Unsat
        Saturated   -> Sat "Satisfiable (clausal theory saturated without refutation)"
        Timeout     -> Unknown "Native resolution prover timed out"
        StepLimit   -> Unknown "Native resolution prover step limit exceeded"
        ClauseLimit -> Unknown "Native resolution prover clause limit exceeded"

subsumption :: SolverOptions -> Registry -> String -> String -> IO SubsumptionResult
subsumption opts reg child parent = do
    let cnf = clausifyTheory reg
        skConst = TConst ("c_subsumption_test_" ++ child)
        negGoalClauses =
            [ Clause (Set.singleton (Pos child [skConst]))
            , Clause (Set.singleton (Neg parent [skConst]))
            ]
    res <- resolve opts (CNFTheory (Set.union (Set.fromList negGoalClauses) (getClauses cnf)))
    case prStatus res of
        Proved -> return Subsumed
        Saturated -> do
            -- The tableau only looks for a countermodel to print, over the whole theory.
            -- Resolution already saturated, so a tableau limit does not undo the verdict.
            ms <- remainingMs opts
            tabRes <- proveTableauClauses (defaultTableauConfig { tcTimeoutMs = Just ms })
                                          (negGoalClauses ++ Set.toList (getClauses cnf))
            return $ case classifyTableauSubsumption tabRes of
                ProofError _ ->
                    NotSubsumed "Not subsumed (resolution saturated; no countermodel extracted)"
                verdict -> verdict
        Timeout     -> return (ProofError "Native resolution prover timed out")
        StepLimit   -> return (ProofError "Native resolution prover step limit exceeded")
        ClauseLimit -> return (ProofError "Native resolution prover clause limit exceeded")

coherence :: SolverOptions -> Registry -> IO (Either RunFailure CoherenceReport)
coherence opts reg = sweepConcepts opts checkConcept (map compClassName (irClasses (compileRegistry reg)))
  where
    baseClauses = getClauses (clausifyTheory reg)
    checkConcept share c = do
        let skConst = TConst ("c_coherence_test_" ++ c)
            conceptClause = Clause (Set.singleton (Pos c [skConst]))
        res <- resolve share (CNFTheory (Set.insert conceptClause baseClauses))
        return . Right $ case prStatus res of
            Proved      -> ConceptEmpty
            Saturated   -> ConceptSatisfiable
            Timeout     -> ConceptOutOfTime
            StepLimit   -> ConceptUndecided "native prover step limit exceeded"
            ClauseLimit -> ConceptUndecided "native prover clause limit exceeded"

explain :: SolverOptions -> Registry -> IO (Either RunFailure UnsatExplanation)
explain opts reg = do
    res <- resolve opts (clausifyTheory reg)
    return $ case prStatus res of
        Proved ->
            case prProofTrace res of
                Just trace ->
                    let inputNodes = [ node | node <- trace, dnRule node == InputAxiom ]
                        names = [ "axiom_" ++ show n | DerivationNode (ClauseId n) _ _ <- inputNodes ]
                        details = [ formatClause (dnClause node) | node <- inputNodes ]
                    in Right (UnsatExplanation names details)
                Nothing -> Right (UnsatExplanation [] [])
        Saturated -> Left (SolverFailed "The theory is satisfiable (saturated without refutation), so there is no unsat core.")
        status    -> Left (SolverFailed ("Native prover explanation inconclusive: " ++ show status))

-- | Classify a tableau result as a subsumption verdict, keeping a genuine open-branch
--   countermodel apart from resource exhaustion, which is never a countermodel.
classifyTableauSubsumption :: TableauResult -> SubsumptionResult
classifyTableauSubsumption tabRes = case trStatus tabRes of
    ClosedTableau -> Subsumed
    OpenTableau -> case trCounterModel tabRes of
        Just m  -> NotSubsumed (formatCounterModel m)
        Nothing -> NotSubsumed "Counterexample found (open branch saturated)"
    TimeoutExceeded    -> ProofError "Tableau proof timed out"
    StepLimitExceeded  -> ProofError "Tableau step limit exceeded"
    DepthLimitExceeded -> ProofError "Tableau depth limit exceeded"

-- | The native resolution prover has no equality reasoning: it reads @=@ as an ordinary
--   predicate, so it can saturate (and report SAT) on theories that equality refutes, and
--   it mis-clausifies property comparisons. Any theory that uses equality is unknown to it.
usesEquality :: Registry -> Bool
usesEquality = any hasEq . axioms
  where
    hasEq f = case f of
        Eq _ _            -> True
        Predicate n _     -> n `elem` ["eq", "ne", "="]
        ForAll _ b        -> hasEq b
        Exists _ b        -> hasEq b
        TypedForAll _ _ b -> hasEq b
        TypedExists _ _ b -> hasEq b
        And a b           -> hasEq a || hasEq b
        Or a b            -> hasEq a || hasEq b
        Implies a b       -> hasEq a || hasEq b
        Iff a b           -> hasEq a || hasEq b
        Not a             -> hasEq a
        Top               -> False
        Bottom            -> False

nativeEqualityMessage :: String
nativeEqualityMessage =
    "The native prover has no equality reasoning and this theory uses equality (=, eq or ne), " ++
    "so it cannot answer. Use z3, cvc5 or vampire."
