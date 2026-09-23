module TargetsSpec (spec) where

import Test.Hspec
import Control.Monad (forM_)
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
