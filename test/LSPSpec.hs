module LSPSpec (spec) where

import Test.Hspec
import LSP
import System.Timeout (timeout)
import Control.Exception (evaluate)
import Data.Maybe (isJust)

spec :: Spec
spec = describe "Language Server Protocol (LSP) Engine" $ do
    it "handles 'initialize' request and advertises capabilities" $ do
        let initReq = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{}}"
            (_, respOpt, _) = handleLSPRequest initialLSPState initReq
        case respOpt of
            Nothing -> expectationFailure "Expected initialize response"
            Just resp -> do
                resp `shouldContain` "\"textDocumentSync\":1"
                resp `shouldContain` "\"completionProvider\""
                resp `shouldContain` "\"hoverProvider\":true"
                resp `shouldContain` "\"definitionProvider\":true"

    it "publishes empty diagnostics for valid .logic documents" $ do
        let openReq = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"uri\":\"file:///test.logic\",\"text\":\"(def-concept Server)\\n(def-property hostname Server String)\\n\"}}"
            (_, _, notifs) = handleLSPRequest initialLSPState openReq
        length notifs `shouldBe` 1
        let notif = head notifs
        notif `shouldContain` "\"diagnostics\":[]"
        notif `shouldContain` "textDocument/publishDiagnostics"

    it "publishes error diagnostics for syntax parse errors" $ do
        let badReq = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"uri\":\"file:///bad.logic\",\"text\":\"(def-concept Server (unclosed\"}}"
            (_, _, notifs) = handleLSPRequest initialLSPState badReq
        length notifs `shouldBe` 1
        let notif = head notifs
        notif `shouldContain` "\"severity\":1"
        notif `shouldContain` "ontologic-parser"

    it "publishes error diagnostics for semantic linter errors" $ do
        let circularReq = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"uri\":\"file:///circ.logic\",\"text\":\"(def-concept A B)\\n(def-concept B A)\\n\"}}"
            (_, _, notifs) = handleLSPRequest initialLSPState circularReq
        length notifs `shouldBe` 1
        let notif = head notifs
        notif `shouldContain` "\"severity\":1"
        notif `shouldContain` "Circular inheritance"

    it "provides completions for keywords, types, and active concepts" $ do
        let openReq = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"uri\":\"file:///doc.logic\",\"text\":\"(def-concept Asset)\\n(def-concept Vehicle Asset)\\n\"}}"
            (s1, _, _) = handleLSPRequest initialLSPState openReq
            compReq = "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"textDocument/completion\",\"params\":{\"uri\":\"file:///doc.logic\",\"line\":2,\"character\":5}}"
            (_, respOpt, _) = handleLSPRequest s1 compReq
        case respOpt of
            Nothing -> expectationFailure "Expected completion response"
            Just resp -> do
                resp `shouldContain` "def-concept"
                resp `shouldContain` "def-property"
                resp `shouldContain` "def-relation"
                resp `shouldContain` "Integer"
                resp `shouldContain` "Vehicle"
                resp `shouldContain` "Asset"

    it "provides Markdown hover documentation for concepts" $ do
        let content = "(def-concept Asset)\n(def-concept Server Asset)\n(def-property cpu Server Integer)\n"
            openReq = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"uri\":\"file:///hover.logic\",\"text\":\"" ++ content ++ "\"}}"
            (s1, _, _) = handleLSPRequest initialLSPState openReq
            hoverReq = "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"textDocument/hover\",\"params\":{\"uri\":\"file:///hover.logic\",\"line\":1,\"character\":14}}"
            (_, respOpt, _) = handleLSPRequest s1 hoverReq
        case respOpt of
            Nothing -> expectationFailure "Expected hover response"
            Just resp -> do
                resp `shouldContain` "### Concept `Server`"
                resp `shouldContain` "Subclass of"
                resp `shouldContain` "Asset"

    it "resolves jump-to-definition location for symbols" $ do
        let content = "(def-concept Node)\n(def-property ip Node String)\n"
            openReq = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"uri\":\"file:///def.logic\",\"text\":\"" ++ content ++ "\"}}"
            (s1, _, _) = handleLSPRequest initialLSPState openReq
            defReq = "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"textDocument/definition\",\"params\":{\"uri\":\"file:///def.logic\",\"line\":1,\"character\":18}}"
            (_, respOpt, _) = handleLSPRequest s1 defReq
        case respOpt of
            Nothing -> expectationFailure "Expected definition response"
            Just resp -> do
                resp `shouldContain` "file:///def.logic"
                resp `shouldContain` "\"line\":0"

    it "answers hover on a document with an inheritance cycle (#21)" $ do
        let openReq = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/didOpen\",\"params\":{\"uri\":\"file:///c.logic\",\"text\":\"(def-concept A B)\\n(def-concept B A)\\n(def-concept C)\\n(def-property w C Integer)\\n\"}}"
            (s1, _, _) = handleLSPRequest initialLSPState openReq
            hoverReq = "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"textDocument/hover\",\"params\":{\"textDocument\":{\"uri\":\"file:///c.logic\"},\"position\":{\"line\":0,\"character\":13}}}"
        r <- timeout 3000000 (evaluate (length (show (handleLSPRequest s1 hoverReq))))
        r `shouldSatisfy` isJust
