module DomainDepthSpec (spec) where

import Test.Hspec
import OntoLogic
import Loader (loadRegistryWithImports)
import Solver (checkConsistencyWith, Prover(Z3))

spec :: Spec
spec = describe "Deepened domain axioms" $ do
    it "security policy: rules out untrusted node reaching admin panel" $ do
        res <- loadRegistryWithImports "examples/security_policy.logic"
        case res of
            Left err -> expectationFailure err
            Right reg -> do
                let extra = Exists "n" (And (Predicate "UntrustedNode" [Var "n"])
                                             (Predicate "can_access" [Var "n", Var "AdminPanel"]))
                result <- checkConsistencyWith Z3 (reg { axioms = extra : axioms reg })
                result `shouldBe` Unsat

    it "smart factory: rules out active controller with unsafe status" $ do
        res <- loadRegistryWithImports "examples/smart_factory.logic"
        case res of
            Left err -> expectationFailure err
            Right reg -> do
                let extra = Exists "c" (And (Predicate "Controller" [Var "c"])
                                             (And (Predicate "eq" [Var "safety_status", Constant "False"])
                                                  (Predicate "eq" [Var "active", Constant "True"])))
                result <- checkConsistencyWith Z3 (reg { axioms = extra : axioms reg })
                result `shouldBe` Unsat

    it "dough factory: rules out active oven exceeding safe temperature" $ do
        res <- loadRegistryWithImports "examples/dough_factory.logic"
        case res of
            Left err -> expectationFailure err
            Right reg -> do
                let extra = Exists "o" (And (Predicate "Oven" [Var "o"])
                                             (And (Predicate "is_active" [])
                                                  (Predicate "gte" [Var "temperature", Constant "260"])))
                result <- checkConsistencyWith Z3 (reg { axioms = extra : axioms reg })
                result `shouldBe` Unsat

    it "sigma rules: rules out critical-level detection with high false positive risk" $ do
        res <- loadRegistryWithImports "ontologic-lib/sigma_rules.logic"
        case res of
            Left err -> expectationFailure err
            Right reg -> do
                let extra = Exists "r" (Exists "lvl" (And (Predicate "sigma:SigmaRule" [Var "r"])
                                             (And (Predicate "sigma:CriticalLevel" [Var "lvl"])
                                                  (And (Predicate "sigma:has_detection_level" [Var "r", Var "lvl"])
                                                       (Predicate "gt" [Var "sigma:false_positive_risk", Constant "0.5"])))))
                result <- checkConsistencyWith Z3 (reg { axioms = extra : axioms reg })
                result `shouldBe` Unsat

    it "plant feed: rules out a stopped pump feeding a running critical boiler" $ do
        res <- loadRegistryWithImports "examples/bfo_morphisms_plant.logic"
        case res of
            Left err -> expectationFailure err
            Right reg -> do
                let extra = Exists "p" (Exists "b" (And (Predicate "Pump" [Var "p"])
                                             (And (Predicate "CriticalBoiler" [Var "b"])
                                                  (And (Predicate "feeds_critical" [Var "p", Var "b"])
                                                       (And (Eq (Apply "has_status" [Var "b"]) (Constant "Running"))
                                                            (Eq (Apply "has_status" [Var "p"]) (Constant "Stopped")))))))
                result <- checkConsistencyWith Z3 (reg { axioms = extra : axioms reg })
                result `shouldBe` Unsat
