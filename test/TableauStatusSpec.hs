module TableauStatusSpec (spec) where

import Test.Hspec
import qualified Data.Set as Set
import OntoLogic (SubsumptionResult(..))
import Solver (classifyTableauSubsumption)
import Prover.Tableau
    ( TableauResult(..)
    , TableauStatus(..)
    , Model(..)
    , formatCounterModel
    )

-- | A minimal, empty tableau result used as a base for each status we
-- want to exercise; only the fields relevant to classification differ.
emptyResult :: TableauResult
emptyResult = TableauResult
    { trStatus       = ClosedTableau
    , trSteps        = 0
    , trBranches     = 0
    , trCounterModel = Nothing
    , trProof        = Nothing
    }

minimalModel :: Model
minimalModel = Model
    { modelDomain     = Set.empty
    , modelTrueLits   = Set.empty
    , modelFalseLits  = Set.empty
    , modelEqualities = []
    }

spec :: Spec
spec = describe "classifyTableauSubsumption" $ do
    it "reports ClosedTableau as Subsumed" $ do
        let result = emptyResult { trStatus = ClosedTableau, trCounterModel = Nothing }
        classifyTableauSubsumption result `shouldBe` Subsumed

    it "reports OpenTableau with a model as NotSubsumed with the formatted countermodel" $ do
        let result = emptyResult { trStatus = OpenTableau, trCounterModel = Just minimalModel }
        classifyTableauSubsumption result `shouldBe` NotSubsumed (formatCounterModel minimalModel)

    it "reports OpenTableau with no model as NotSubsumed mentioning an open branch, not a saturated countermodel" $ do
        let result = emptyResult { trStatus = OpenTableau, trCounterModel = Nothing }
        case classifyTableauSubsumption result of
            NotSubsumed s -> do
                s `shouldContain` "open branch"
                s `shouldNotContain` "Countermodel (saturated)"
            other -> expectationFailure ("expected NotSubsumed, got " ++ show other)

    it "reports TimeoutExceeded as a ProofError mentioning a timeout, never a countermodel" $ do
        let result = emptyResult { trStatus = TimeoutExceeded, trCounterModel = Nothing }
        case classifyTableauSubsumption result of
            ProofError s -> s `shouldContain` "timed out"
            other -> expectationFailure ("expected ProofError, got " ++ show other)

    it "reports StepLimitExceeded as a ProofError" $ do
        let result = emptyResult { trStatus = StepLimitExceeded, trCounterModel = Nothing }
        case classifyTableauSubsumption result of
            ProofError _ -> return ()
            other -> expectationFailure ("expected ProofError, got " ++ show other)

    it "reports DepthLimitExceeded as a ProofError" $ do
        let result = emptyResult { trStatus = DepthLimitExceeded, trCounterModel = Nothing }
        case classifyTableauSubsumption result of
            ProofError _ -> return ()
            other -> expectationFailure ("expected ProofError, got " ++ show other)
