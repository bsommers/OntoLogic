module PipelineSpec (spec) where

import Test.Hspec
import qualified Data.Map as Map

import OntoLogic
import Pipeline
import Solver (Prover(..), defaultSolverOptions, Explanation(..), UnsatExplanation(..))
import Targets (lookupTarget, defaultEmitOptions)

spec :: Spec
spec = describe "Pipeline application-service layer" $ do
    it "projectFromRegistry compiles ModelIR once and lints cleanly" $ do
        let reg = emptyRegistry
                { concepts = [("Vehicle", Nothing), ("Car", Just "Vehicle")]
                , properties = [Property "speed" "Vehicle" PTInteger]
                }
            proj = projectFromRegistry Map.empty reg
        prjRegistry proj `shouldBe` reg
        lintProject proj `shouldBe` []

    it "emitProject produces artifacts matching the requested target" $ do
        let reg = emptyRegistry { concepts = [("Node", Nothing)] }
            proj = projectFromRegistry Map.empty reg
        case lookupTarget "mermaid" of
            Nothing -> expectationFailure "mermaid target missing"
            Just tgt -> do
                let files = emitProject tgt defaultEmitOptions proj
                files `shouldSatisfy` (not . null)
                map fst files `shouldBe` ["class_diagram.mmd"]

    it "solveProject reports consistency, explanation, and coherence together" $ do
        let reg = emptyRegistry
                { concepts = [("Sensor", Nothing)]
                , individuals = [("s1", Just "Sensor")]
                , properties = [Property "temp" "Sensor" PTInteger]
                , axioms = [ForAll "s" (Implies (Predicate "Sensor" [Var "s"])
                                                (And (Predicate "gt" [Var "temp", Constant "100"])
                                                     (Predicate "lt" [Var "temp", Constant "50"])))]
                }
            proj = projectFromRegistry Map.empty reg
            cfg = SolverConfig Z3 defaultSolverOptions
        report <- solveProject cfg True proj
        srConsistency report `shouldBe` Unsat
        case srExplanation report of
            Just (Right (UnsatCore (UnsatExplanation names _))) -> names `shouldSatisfy` (not . null)
            other -> expectationFailure $ "Expected non-empty UnsatCore, got: " ++ show other

    it "loadProject returns Left on a missing file" $ do
        res <- loadProject (defaultLoadOptions "does_not_exist_pipeline.logic")
        res `shouldSatisfy` (\r -> case r of Left _ -> True; Right _ -> False)
