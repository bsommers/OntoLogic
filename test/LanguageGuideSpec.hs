{-# LANGUAGE OverloadedStrings #-}
module LanguageGuideSpec (spec) where

import Test.Hspec
import Text.Megaparsec (parse, errorBundlePretty)
import qualified Data.Text.IO as TIO

import OntoLogic
import Parser (parseRegistry)
import Linter (lintRegistry)
import Loader (loadRegistryWithImports)

spec :: Spec
spec = do
  describe "Beginner examples (examples/learn/): positive" $ do
    mapM_ positiveFileSpec
      [ "examples/learn/01-concepts.logic"
      , "examples/learn/02-properties.logic"
      , "examples/learn/03-relations.logic"
      , "examples/learn/04-axioms.logic"
      , "examples/learn/05-individuals.logic"
      , "examples/domains/port-terminal.logic"
      , "examples/domains/water-treatment.logic"
      ]

    it "06-import-user.logic loads with its import and the merged registry lints clean" $ do
      let path = "examples/learn/06-import-user.logic"
      result <- loadRegistryWithImports path
      case result of
        Left err -> expectationFailure ("Failed to load " ++ path ++ " with imports: " ++ err)
        Right reg -> lintRegistry reg `shouldBe` []

    it "worked-reefer-handoff.logic parses, lints clean, and declares concepts and an axiom" $ do
      let path = "examples/learn/worked-reefer-handoff.logic"
      content <- TIO.readFile path
      case parse parseRegistry path content of
        Left err -> expectationFailure ("Parse error in " ++ path ++ ":\n" ++ errorBundlePretty err)
        Right reg -> do
          lintRegistry reg `shouldBe` []
          concepts reg `shouldNotBe` []
          axioms reg `shouldNotBe` []

  describe "Beginner examples (examples/learn/negative/): negative" $ do
    mapM_ negativeFileSpec
      [ "examples/learn/negative/cycle.logic"
      , "examples/learn/negative/duplicate.logic"
      ]

  describe "Newcomer-mistake sanity checks (inline)" $ do
    it "parses a parenthesised forall/implies/eq axiom as a single-axiom registry" $ do
      let input = "(forall (x) (implies (Pump x) (eq pressure 10)))"
      case parse parseRegistry "" input of
        Left err -> expectationFailure (errorBundlePretty err)
        Right reg ->
          axioms reg `shouldBe`
            [ ForAll "x" (Implies (Predicate "Pump" [Var "x"])
                                   (Eq (Var "pressure") (Constant "10"))) ]

    -- Current behaviour: parseDefConcept reads the concept name with the plain
    -- `identifier` parser, which has no reserved-word check (that check only
    -- guards FOL predicate/function positions). So "forall" is accepted here
    -- as an ordinary concept name rather than rejected.
    it "accepts (def-concept forall) as a plain concept named 'forall' (current behaviour)" $ do
      let input = "(def-concept forall)"
      case parse parseRegistry "" input of
        Left err -> expectationFailure (errorBundlePretty err)
        Right reg -> concepts reg `shouldBe` [("forall", Nothing)]

    it "parses a property with an explicit cardinality and default value" $ do
      let input = "(def-property temp Oven Integer :cardinality 1..1 :default 20)"
      case parse parseRegistry "" input of
        Left err -> expectationFailure (errorBundlePretty err)
        Right reg -> case properties reg of
          [prop] -> do
            propName prop `shouldBe` "temp"
            propCardinality prop `shouldBe` CardExactlyOne
          other -> expectationFailure ("expected exactly one property, got " ++ show other)

positiveFileSpec :: FilePath -> Spec
positiveFileSpec path =
  it (path ++ " parses and lints clean") $ do
    content <- TIO.readFile path
    case parse parseRegistry path content of
      Left err -> expectationFailure ("Parse error in " ++ path ++ ":\n" ++ errorBundlePretty err)
      Right reg -> lintRegistry reg `shouldBe` []

negativeFileSpec :: FilePath -> Spec
negativeFileSpec path =
  it (path ++ " parses but lints with at least one error") $ do
    content <- TIO.readFile path
    case parse parseRegistry path content of
      Left err -> expectationFailure ("Parse error in " ++ path ++ ":\n" ++ errorBundlePretty err)
      Right reg -> lintRegistry reg `shouldNotBe` []
