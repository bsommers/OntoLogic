module IndividualTypesSpec (spec) where

import Test.Hspec
import Data.Text (pack)
import System.Directory (findExecutable)
import Text.Megaparsec (parse, errorBundlePretty)

import OntoLogic
import Parser (parseRegistry)
import Solver

spec :: Spec
spec = describe "SMT backends: individuals with several types" $
    mapM_ backend [(Z3, "z3"), (CVC5, "cvc5")]
  where
    backend (prover, exe) = describe (proverName prover) $ do
        let withSolver act = findExecutable exe >>= maybe (pendingWith (exe ++ " not installed")) (const act)
        it "asserts every declared type of an individual" $ withSolver $
            checkConsistencyWith prover (load contradictory) >>= (`shouldBe` Unsat)
        it "stays satisfiable when the types are compatible" $ withSolver $
            checkConsistencyWith prover (load compatible) >>= (`shouldSatisfy` isSat)
        it "explains the contradiction by both typings" $ withSolver $ do
            res <- explainUnsatWith prover (load contradictory)
            case res of
                Left err -> expectationFailure err
                Right core -> do
                    unwords (unsatCoreDetails core) `shouldContain` "Individual typing: a : A"
                    unwords (unsatCoreDetails core) `shouldContain` "Individual typing: a : B"
    contradictory =
        [ "(def-concept A)", "(def-concept B)", "(def-concept T)", "(def-relation r T T)"
        , "(def-individual a A)", "(def-individual a B)"
        , "(forall (x) (implies (A x) (exists (y) (r x y))))"
        , "(forall (x y) (implies (B x) (not (r x y))))" ]
    compatible =
        [ "(def-concept A)", "(def-concept B)", "(def-individual a A)", "(def-individual a B)"
        , "(forall (x) (implies (A x) (B x)))" ]
    load = either (error . errorBundlePretty) id . parse parseRegistry "t" . pack . unlines
    isSat (Sat _) = True
    isSat _       = False
