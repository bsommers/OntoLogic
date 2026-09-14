module SMTSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.SMT (emitSMT)

spec :: Spec
spec = describe "SMT-LIB2 Emitter" $ do
    it "generates sort declarations, concept constants, property functions, and assertions" $ do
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
            smt = emitSMT reg
        smt `shouldContain` "(set-logic ALL)"
        smt `shouldContain` "(declare-sort Entity 0)"
        smt `shouldContain` "(declare-const Vehicle Entity)"
        smt `shouldContain` "(declare-fun Vehicle_speed (Entity) Int)"
        smt `shouldContain` "(assert (>= (Vehicle_speed Vehicle) 0))"
        smt `shouldContain` "(assert (<= (Vehicle_speed Vehicle) 120))"
        smt `shouldContain` "(check-sat)"
        smt `shouldContain` "(get-model)"

    it "declares subclass hierarchy assertions and relations" $ do
        let reg = Registry
                { concepts = [("Vehicle", Nothing), ("Car", Just "Vehicle")]
                , properties = [ Property "speed" "Vehicle" PTInteger
                               , Property "doors" "Car" PTInteger
                               ]
                , axioms = [ ForAll "c" (Implies (Predicate "Car" [Var "c"]) (Predicate "gte" [Var "doors", Constant "2"])) ]
                , relations = [Relation "contains" "Car" "Vehicle"]
                , namespaces = []
                , imports = []
                }
            smt = emitSMT reg
        smt `shouldContain` "(assert (subClassOf Car Vehicle))"
        smt `shouldContain` "(declare-fun Car_doors (Entity) Int)"
        smt `shouldContain` "(assert (>= (Car_doors Car) 2))"
        smt `shouldContain` "(declare-fun contains (Entity Entity) Bool)"
        smt `shouldContain` "(assert (contains Car Vehicle))"

    it "formats floating point real bounds properly" $ do
        let reg = Registry
                { concepts = [("Metric", Nothing)]
                , properties = [Property "loss" "Metric" PTFloat]
                , axioms = [ForAll "m" (Implies (Predicate "Metric" [Var "m"])
                                               (And (Predicate "gt" [Var "loss", Constant "0"])
                                                    (Predicate "lt" [Var "loss", Constant "1.0"])))]
                , relations = []
                , namespaces = []
                , imports = []
                }
            smt = emitSMT reg
        smt `shouldContain` "(declare-fun Metric_loss (Entity) Real)"
        smt `shouldContain` "(assert (> (Metric_loss Metric) 0.0))"
        smt `shouldContain` "(assert (< (Metric_loss Metric) 1.0))"
