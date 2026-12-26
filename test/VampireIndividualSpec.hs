module VampireIndividualSpec (spec) where

import Test.Hspec
import Data.List (isPrefixOf)
import Data.Text (pack)
import System.Directory (findExecutable)
import Text.Megaparsec (parse, errorBundlePretty)

import OntoLogic
import Parser (parseRegistry)
import Emitters.TPTP (emitTPTP)
import Solver

spec :: Spec
spec = do
    describe "TPTP: declared individuals" $ do
        it "prints an individual as its constant in a unary predicate" $
            lines (emitTPTP (load ["(def-concept A)", "(def-individual a A)", "(A a)"]))
                `shouldContain` ["fof(ax_1, axiom, is_A(c_a))."]

        it "keeps a quantified variable that shares an individual's name a variable" $
            lines (emitTPTP (load ["(def-concept A)", "(def-individual a A)", "(forall (a) (A a))"]))
                `shouldContain` ["fof(ax_1, axiom, (! [V_a] : is_A(V_a)))."]

        it "names each type formula of an individual uniquely" $
            let out = lines (emitTPTP (load ["(def-concept A)", "(def-concept B)", "(def-individual a A)", "(def-individual a B)"]))
            in [ takeWhile (/= ',') l | l <- out, "fof(ind_" `isPrefixOf` l ]
                   `shouldBe` ["fof(ind_a_type_A", "fof(ind_a_type_B"]

    describe "Vampire: declared individuals" $ do
        it "accepts disjoint concepts with one individual each" $ satisfiable
            [ "(def-concept Animal)", "(def-concept Cat Animal)", "(def-concept Dog Animal)"
            , "(def-individual tom Cat)", "(def-individual rex Dog)"
            , "(forall (x) (implies (Cat x) (not (Dog x))))", "(Cat tom)", "(Dog rex)" ]

        it "accepts facts that differ between two individuals" $ satisfiable
            [ "(def-concept Person)", "(def-concept Employee Person)"
            , "(def-individual alice Person)", "(def-individual bob Person)"
            , "(Employee alice)", "(not (Employee bob))" ]

        it "reasons from the declared type through a rule" $ unsatisfiable
            [ "(def-concept A)", "(def-concept B)", "(def-individual a A)"
            , "(forall (x) (implies (A x) (B x)))", "(not (B a))" ]

        it "finds a relation conflict about an individual" $ unsatisfiable
            [ "(def-concept Person)", "(def-concept Employee Person)", "(def-concept Badge)"
            , "(def-relation has_badge Employee Badge)", "(def-individual alice Person)"
            , "(Employee alice)"
            , "(forall (x) (implies (Employee x) (exists (y) (has_badge x y))))"
            , "(forall (x y) (not (has_badge x y)))" ]

        it "keeps a quantified variable that shares an individual's name universal" $ unsatisfiable
            [ "(def-concept A)", "(def-concept B)", "(def-individual a B)"
            , "(forall (a) (implies (A a) (B a)))", "(exists (z) (and (A z) (not (B z))))" ]
  where
    load = either (error . errorBundlePretty) id . parse parseRegistry "t" . pack . unlines
    withVampire action =
        findExecutable "vampire" >>= maybe (pendingWith "vampire not installed in PATH") (const action)
    satisfiable src = withVampire $ do
        res <- checkConsistencyWith Vampire (load src)
        res `shouldSatisfy` isSat
        findUnsatConceptsWith Vampire (load src) >>= (`shouldBe` Right [])
    unsatisfiable src = withVampire $
        checkConsistencyWith Vampire (load src) >>= (`shouldBe` Unsat)
    isSat (Sat _) = True
    isSat _       = False
