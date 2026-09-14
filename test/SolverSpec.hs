module SolverSpec (spec) where

import Test.Hspec
import OntoLogic
import Solver

spec :: Spec
spec = describe "Z3 SMT Solver & Automated Proof-Checking Engine" $ do
    it "proves a valid ontology is SMT Satisfiable (SAT) and produces a model" $ do
        let reg = Registry
                { concepts = [("Vehicle", Nothing)]
                , properties = [Property "speed" "Vehicle" PTInteger]
                , axioms = [ForAll "v" (Implies (Predicate "Vehicle" [Var "v"])
                                               (And (Predicate "gte" [Var "speed", Constant "0"])
                                                    (Predicate "lte" [Var "speed", Constant "120"])))]
                , relations = []
                , namespaces = []
                , imports = []
                }
        res <- checkConsistency reg
        case res of
            Sat model -> model `shouldContain` "Vehicle"
            _         -> expectationFailure $ "Expected Sat but got: " ++ show res

    it "detects SMT Unsatisfiability (UNSAT) when contradictory constraints are asserted" $ do
        let reg = Registry
                { concepts = [("Sensor", Nothing)]
                , properties = [Property "temp" "Sensor" PTInteger]
                , axioms = [ForAll "s" (Implies (Predicate "Sensor" [Var "s"])
                                               (And (Predicate "gt" [Var "temp", Constant "100"])
                                                    (Predicate "lt" [Var "temp", Constant "50"])))]
                , relations = []
                , namespaces = []
                , imports = []
                }
        res <- checkConsistency reg
        res `shouldBe` Unsat

    it "proves taxonomic subsumption theorem (Car ⊑ Vehicle) when Car inherits from Vehicle" $ do
        let reg = Registry
                { concepts = [("Vehicle", Nothing), ("Car", Just "Vehicle")]
                , properties = [Property "speed" "Vehicle" PTInteger]
                , axioms = []
                , relations = []
                , namespaces = []
                , imports = []
                }
        res <- proveSubsumption reg "Car" "Vehicle"
        res `shouldBe` Subsumed

    it "disproves subsumption and returns a counterexample when concepts are unrelated" $ do
        let reg = Registry
                { concepts = [("Car", Nothing), ("Airplane", Nothing)]
                , properties = []
                , axioms = []
                , relations = []
                , namespaces = []
                , imports = []
                }
        res <- proveSubsumption reg "Car" "Airplane"
        case res of
            NotSubsumed model -> model `shouldContain` "Car"
            _                 -> expectationFailure $ "Expected NotSubsumed but got: " ++ show res

    it "identifies unsatisfiable / empty concepts" $ do
        let reg = Registry
                { concepts = [("GoodConcept", Nothing), ("BrokenConcept", Nothing)]
                , properties = [ Property "score" "GoodConcept" PTInteger
                               , Property "score" "BrokenConcept" PTInteger
                               ]
                , axioms = [ ForAll "g" (Implies (Predicate "GoodConcept" [Var "g"]) (Predicate "gte" [Var "score", Constant "0"]))
                           , ForAll "b" (Implies (Predicate "BrokenConcept" [Var "b"])
                                                 (And (Predicate "gt" [Var "score", Constant "100"])
                                                      (Predicate "lt" [Var "score", Constant "10"])))
                           ]
                , relations = []
                , namespaces = []
                , imports = []
                }
        unsatList <- findUnsatConcepts reg
        unsatList `shouldBe` ["BrokenConcept"]
