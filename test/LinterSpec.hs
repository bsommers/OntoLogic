module LinterSpec (spec) where

import Test.Hspec
import OntoLogic
import Linter

spec :: Spec
spec = describe "lint findings carry their symbol (#27)" $ do
    it "names the concept for an undeclared parent" $ do
        let reg = emptyRegistry { concepts = [("Pump", Just "bfo:Process")] }
        map lintSymbol (lintRegistryFindings reg) `shouldBe` [Just "Pump"]

    it "names the property for an undeclared domain" $ do
        let reg = emptyRegistry { properties = [Property "capacity" "Tank" PTInteger] }
        map lintSymbol (lintRegistryFindings reg) `shouldBe` [Just "capacity"]

    it "names the relation for an undeclared endpoint" $ do
        let reg = emptyRegistry { relations = [Relation "feeds" "Tank" "Pump"] }
        map lintSymbol (lintRegistryFindings reg) `shouldBe` [Just "feeds", Just "feeds"]

    it "names the concept for a cross-axiom contradiction" $ do
        let reg = emptyRegistry
                { concepts = [("Tank", Nothing)]
                , properties = [Property "capacity" "Tank" PTInteger]
                , axioms = [ ForAll "x" (Implies (Predicate "Tank" [Var "x"])
                                (And (Predicate "gt" [Var "capacity", Constant "10"])
                                     (Predicate "lt" [Var "capacity", Constant "5"])))
                           ]
                }
        map lintSymbol (lintRegistryFindings reg) `shouldContain` [Just "Tank"]

    it "keeps lintRegistry's messages unchanged" $ do
        let reg = emptyRegistry { concepts = [("Pump", Just "bfo:Process")] }
        lintRegistry reg `shouldBe` ["Undeclared parent concept: bfo:Process referenced by Pump"]
