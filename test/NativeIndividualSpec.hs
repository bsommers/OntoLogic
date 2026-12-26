module NativeIndividualSpec (spec) where

import Test.Hspec
import Data.Text (pack)
import Text.Megaparsec (parse, errorBundlePretty)

import OntoLogic
import Parser (parseRegistry)
import FOLTheory (promoteFreeConstants)
import Solver

spec :: Spec
spec = describe "Native prover: declared individuals" $ do
    it "asserts the declared type of an individual" $
        check [ "(def-concept A)", "(def-individual a A)", "(forall (x) (not (A x)))" ]
            >>= (`shouldBe` Unsat)

    it "reasons from the declared type through a rule" $
        check [ "(def-concept A)", "(def-concept B)", "(def-individual a A)"
              , "(forall (x) (implies (A x) (B x)))", "(not (B a))" ]
            >>= (`shouldBe` Unsat)

    it "asserts every declared type of an individual" $
        check [ "(def-concept A)", "(def-concept B)", "(def-individual a A)", "(def-individual a B)"
              , "(forall (x) (not (and (A x) (B x))))" ]
            >>= (`shouldBe` Unsat)

    it "reads an individual as a constant, not as a universal variable" $
        check [ "(def-concept Person)", "(def-relation likes Person Person)"
              , "(def-individual alice Person)", "(def-individual bob Person)"
              , "(likes alice bob)", "(forall (x) (not (likes x x)))" ]
            >>= (`shouldSatisfy` isSat)

    it "keeps a quantified variable that shares an individual's name universal" $
        check [ "(def-concept A)", "(def-concept B)", "(def-individual a B)"
              , "(forall (a) (implies (A a) (B a)))", "(exists (z) (and (A z) (not (B z))))" ]
            >>= (`shouldBe` Unsat)

    it "reads promoted free constants as constants" $
        checkConsistencyWith NativeProver (promoteFreeConstants (load
            [ "(def-concept Plant)", "(def-concept Place)", "(def-relation located_in Plant Place)"
            , "(located_in plant1 berlin)", "(forall (x) (not (located_in x x)))" ]))
            >>= (`shouldSatisfy` isSat)
  where
    load = either (error . errorBundlePretty) id . parse parseRegistry "t" . pack . unlines
    check = checkConsistencyWith NativeProver . load
    isSat (Sat _) = True
    isSat _       = False
