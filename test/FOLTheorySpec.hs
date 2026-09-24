module FOLTheorySpec (spec) where

import Test.Hspec
import Data.List (isPrefixOf)
import Data.Text (pack)
import System.Process (readProcessWithExitCode)
import Text.Megaparsec (parse, errorBundlePretty)
import OntoLogic
import Parser (parseRegistry)
import FOLTheory

load :: String -> Registry
load src = either (error . errorBundlePretty) id (parse parseRegistry "t" (pack src))

spec :: Spec
spec = describe "FOL theory translation (#18)" $ do
    let dog = load "(def-concept Animal) (def-concept Dog) (forall (x) (implies (Dog x) (Animal x)))"
        tank = load "(def-concept Vessel) (def-concept Tank Vessel) (def-property capacity Vessel Integer) (forall (x) (implies (Tank x) (lt capacity 5)))"

    it "translates concept implications" $
        theoryAxioms (buildTheory dog) `shouldBe`
            ["(assert (forall ((v_x Entity)) (=> (is_Dog v_x) (is_Animal v_x))))\n"]

    it "translates bounds against the quantified variable" $
        theoryAxioms (buildTheory tank) `shouldBe`
            ["(assert (forall ((v_x Entity)) (=> (is_Tank v_x) (< (prop_capacity v_x) 5))))\n"]

    it "turns declared parents into implications" $
        theoryDecls (buildTheory tank) `shouldContain`
            "(assert (forall ((x Entity)) (=> (is_Tank x) (is_Vessel x))))"

    it "reports axioms it cannot translate" $ do
        let reg = load "(def-concept A) (definedIn \"a\" \"b\")"
        map snd (theorySkipped (buildTheory reg)) `shouldBe` ["unsupported predicate definedIn/2"]

    it "produces SMT that z3 accepts" $ do
        let smt = "(set-logic ALL)\n(declare-sort Entity 0)\n" ++ theoryText (buildTheory tank) ++ "(check-sat)\n"
        (_, out, _) <- readProcessWithExitCode "z3" ["-in"] smt
        out `shouldSatisfy` ("sat" `isPrefixOf`)

    describe "binary property relations and boolean predicates (#58)" $ do
        it "translates binary def-property with concept range into relation predicate" $ do
            let reg = load $ unlines
                    [ "(def-concept Device)"
                    , "(def-concept Sensor)"
                    , "(def-property connects_to Device Sensor)"
                    , "(forall (d s) (implies (connects_to d s) (Device d)))"
                    ]
                th = buildTheory reg
            theorySkipped th `shouldBe` []
            theoryAxioms th `shouldBe`
                ["(assert (forall ((v_d Entity)) (forall ((v_s Entity)) (=> (rel_connects_to v_d v_s) (is_Device v_d)))))\n"]
            theoryDecls th `shouldContain` "(declare-fun rel_connects_to (Entity Entity) Bool)\n"

        it "translates boolean literal comparisons (eq prop True/False)" $ do
            let reg = load $ unlines
                    [ "(def-concept Node)"
                    , "(def-property is_valid Node Boolean)"
                    , "(forall (x) (implies (Node x) (eq is_valid True)))"
                    ]
                th = buildTheory reg
            theorySkipped th `shouldBe` []
            theoryAxioms th `shouldBe`
                ["(assert (forall ((v_x Entity)) (=> (is_Node v_x) (= (prop_is_valid v_x) true))))\n"]

        it "translates 0-ary boolean predicates (is_active)" $ do
            let reg = load $ unlines
                    [ "(def-concept Service)"
                    , "(def-property is_active Service Boolean)"
                    , "(forall (x) (implies (Service x) (is_active)))"
                    ]
                th = buildTheory reg
            theorySkipped th `shouldBe` []
            theoryAxioms th `shouldBe`
                ["(assert (forall ((v_x Entity)) (=> (is_Service v_x) (prop_is_active v_x))))\n"]

