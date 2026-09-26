module TargetsSpec (spec) where

import Test.Hspec
import Control.Monad (forM_)
import Data.List (isInfixOf)
import OntoLogic
import Targets
import REPL (evalREPLCommand, initialREPLState)

spec :: Spec
spec = describe "Shared emit-target table (#34)" $ do
    it "resolves every name and alias" $
        forM_ targets $ \t ->
            forM_ (targetName t : targetAliases t) $ \n ->
                fmap targetName (lookupTarget n) `shouldBe` Just (targetName t)

    -- Target holds a function, so it has no Show instance; compare resolved names.
    it "includes the targets the REPL used to lack" $
        forM_ ["mermaid", "d2", "neo4j", "owl"] $ \n ->
            fmap targetName (lookupTarget n) `shouldBe` Just n

    it "lists every target in the CLI help" $
        forM_ targets $ \t -> targetHelp `shouldContain` targetName t

    it "can emit every target from the REPL" $ do
        (s1, _) <- evalREPLCommand initialREPLState "(def-concept Robot)"
        forM_ targets $ \t -> do
            (_, out) <- evalREPLCommand s1 (":emit " ++ targetName t)
            out `shouldNotContain` "Unknown emit target"

    it "produces at least one file per target" $
        forM_ targets $ \t ->
            targetEmit t defaultEmitOptions (emptyRegistry { concepts = [("A", Nothing)] }) `shouldSatisfy` (not . null)

    it "emits graph.cypher and constraints.cypher for neo4j (#48)" $ do
        case lookupTarget "neo4j" of
            Nothing -> expectationFailure "neo4j target not found"
            Just tgt -> do
                let files = map fst (targetEmit tgt defaultEmitOptions (emptyRegistry { concepts = [("A", Nothing)] }))
                files `shouldBe` ["graph.cypher", "constraints.cypher"]

    it "honors Neo4jEdition in targetEmit options" $ do
        case lookupTarget "neo4j" of
            Nothing -> expectationFailure "neo4j target not found"
            Just tgt -> do
                let reg = (emptyRegistry { concepts = [("A", Nothing)], properties = [Property "p" "A" PTString] })
                    filesComm = targetEmit tgt (defaultEmitOptions { optNeo4jEdition = Neo4jCommunity }) reg
                    filesEnt = targetEmit tgt (defaultEmitOptions { optNeo4jEdition = Neo4jEnterprise }) reg
                lookup "constraints.cypher" filesComm `shouldSatisfy` (\m -> case m of Just c -> "Community Edition" `isInfixOf` c && "// CREATE CONSTRAINT" `isInfixOf` c; Nothing -> False)
                lookup "constraints.cypher" filesEnt `shouldSatisfy` (\m -> case m of Just c -> "Enterprise Edition" `isInfixOf` c && "\nCREATE CONSTRAINT" `isInfixOf` c; Nothing -> False)

    it "parses neo4j edition names case-insensitively" $ do
        parseNeo4jEdition "community" `shouldBe` Just Neo4jCommunity
        parseNeo4jEdition "Enterprise" `shouldBe` Just Neo4jEnterprise
        parseNeo4jEdition "invalid" `shouldBe` Nothing
