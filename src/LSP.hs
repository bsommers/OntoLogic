{-# LANGUAGE OverloadedStrings #-}
module LSP (runLSPServer, handleLSPRequest, LSPState(..), initialLSPState) where

import System.IO (hFlush, stdout, stdin, hSetBuffering, BufferMode(..))
import qualified Data.Text as T
import qualified Data.Map.Strict as Map
import Text.Megaparsec (parse, errorBundlePretty)
import Data.List (isPrefixOf, isInfixOf)
import Data.Char (isAlphaNum)

import OntoLogic
import Parser (parseRegistry)
import Linter (lintRegistry)
import IR (compileRegistry, irClasses, compClassName, compParentClass, compProperties, compPropName, compPropType, compConstraints, CompiledProperty)

data LSPState = LSPState
    { lspDocs :: Map.Map String String          -- URI -> Content
    , lspRegistries :: Map.Map String Registry  -- URI -> Parsed Registry
    } deriving (Show, Eq)

initialLSPState :: LSPState
initialLSPState = LSPState Map.empty Map.empty

-- | Start the stdio JSON-RPC LSP Server Loop
runLSPServer :: IO ()
runLSPServer = do
    hSetBuffering stdin NoBuffering
    hSetBuffering stdout NoBuffering
    loop initialLSPState
  where
    loop state = do
        header <- readHeader
        case header of
            Nothing -> return ()
            Just len -> do
                body <- readContent len
                let (newState, responseOpt, notifs) = handleLSPRequest state body
                mapM_ sendNotification notifs
                case responseOpt of
                    Just resp -> sendResponse resp >> loop newState
                    Nothing   -> loop newState

    readHeader :: IO (Maybe Int)
    readHeader = do
        line <- getLineSafe
        case line of
            Nothing -> return Nothing
            Just l
                | "Content-Length: " `isPrefixOf` l -> do
                    let lenStr = drop 16 l
                    _ <- getLineSafe -- Read blank line \r\n
                    case (reads lenStr :: [(Int, String)]) of
                        [(n, _)] -> return (Just n)
                        _        -> return Nothing
                | otherwise -> readHeader

    readContent :: Int -> IO String
    readContent 0 = return ""
    readContent n = do
        c <- getChar
        rest <- readContent (n - 1)
        return (c : rest)

    getLineSafe = do
        line <- getLine
        return (Just (filter (/= '\r') line))

    sendResponse body = do
        let len = length body
        putStr $ "Content-Length: " ++ show len ++ "\r\n\r\n" ++ body
        hFlush stdout

    sendNotification = sendResponse

-- | Pure LSP Request Handler for Testing and Server Dispatch
handleLSPRequest :: LSPState -> String -> (LSPState, Maybe String, [String])
handleLSPRequest state rawJson =
    let reqId = extractJsonId rawJson
        method = extractJsonString "method" rawJson
    in case method of
        "initialize" ->
            let resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"capabilities\":{" ++
                       "\"textDocumentSync\":1," ++
                       "\"completionProvider\":{\"triggerCharacters\":[\"(\",\" \",\"\\\"\"]}," ++
                       "\"hoverProvider\":true," ++
                       "\"definitionProvider\":true" ++
                       "}}}"
            in (state, Just resp, [])

        "initialized" ->
            (state, Nothing, [])

        "textDocument/didOpen" ->
            let uri = extractJsonString "uri" rawJson
                text = extractJsonString "text" rawJson
                (newState, notif) = updateDoc state uri text
            in (newState, Nothing, [notif])

        "textDocument/didChange" ->
            let uri = extractJsonString "uri" rawJson
                text = extractJsonString "text" rawJson
                (newState, notif) = updateDoc state uri text
            in (newState, Nothing, [notif])

        "textDocument/completion" ->
            let uri = extractJsonString "uri" rawJson
                reg = Map.findWithDefault (Registry [] [] [] [] [] []) uri (lspRegistries state)
                items = getCompletions reg
                resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":[" ++ items ++ "]}"
            in (state, Just resp, [])

        "textDocument/hover" ->
            let uri = extractJsonString "uri" rawJson
                line = extractJsonInt "line" rawJson
                char = extractJsonInt "character" rawJson
                content = Map.findWithDefault "" uri (lspDocs state)
                reg = Map.findWithDefault (Registry [] [] [] [] [] []) uri (lspRegistries state)
                hoverText = getHoverInfo content line char reg
                resp = case hoverText of
                    Just md -> "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"" ++ escapeJson md ++ "\"}}}"
                    Nothing -> "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":null}"
            in (state, Just resp, [])

        "textDocument/definition" ->
            let uri = extractJsonString "uri" rawJson
                line = extractJsonInt "line" rawJson
                char = extractJsonInt "character" rawJson
                content = Map.findWithDefault "" uri (lspDocs state)
                loc = getDefinitionLocation content line char uri
                resp = case loc of
                    Just (targetUri, targetLine, targetChar) ->
                        "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"uri\":\"" ++ escapeJson targetUri ++ "\",\"range\":{\"start\":{\"line\":" ++ show targetLine ++ ",\"character\":" ++ show targetChar ++ "},\"end\":{\"line\":" ++ show targetLine ++ ",\"character\":" ++ show (targetChar + 10) ++ "}}}}"
                    Nothing -> "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":null}"
            in (state, Just resp, [])

        "shutdown" ->
            (state, Just ("{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":null}"), [])

        _ ->
            (state, Nothing, [])

updateDoc :: LSPState -> String -> String -> (LSPState, String)
updateDoc state uri content =
    case parse parseRegistry uri (T.pack content) of
        Left bundle ->
            let (errLine, errCol, errMsg) = case bundle of
                    _ -> (0 :: Int, 0 :: Int, errorBundlePretty bundle)
                diag = "{\"range\":{\"start\":{\"line\":" ++ show errLine ++ ",\"character\":" ++ show errCol ++ "},\"end\":{\"line\":" ++ show errLine ++ ",\"character\":100}},\"severity\":1,\"source\":\"ontologic-parser\",\"message\":\"" ++ escapeJson errMsg ++ "\"}"
                notif = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"" ++ escapeJson uri ++ "\",\"diagnostics\":[" ++ diag ++ "]}}"
                newState = state { lspDocs = Map.insert uri content (lspDocs state) }
            in (newState, notif)
        Right reg ->
            let lintErrors = lintRegistry reg
                diags = map makeLintDiag lintErrors
                notif = "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"" ++ escapeJson uri ++ "\",\"diagnostics\":[" ++ intercalateComma diags ++ "]}}"
                newState = state
                    { lspDocs = Map.insert uri content (lspDocs state)
                    , lspRegistries = Map.insert uri reg (lspRegistries state)
                    }
            in (newState, notif)

makeLintDiag :: String -> String
makeLintDiag msg =
    "{\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":100}},\"severity\":1,\"source\":\"ontologic-linter\",\"message\":\"" ++ escapeJson msg ++ "\"}"

getCompletions :: Registry -> String
getCompletions reg =
    let keywords = ["def-concept", "def-property", "def-relation", "forall", "exists", "implies", "iff", "and", "or", "not", "import", "namespace"]
        types = ["Integer", "Float", "Double", "String", "Boolean"]
        conceptNames = map fst (concepts reg)
        propNames = map propName (properties reg)
        relNames = map relName (relations reg)
        
        kwItems = map (\k -> "{\"label\":\"" ++ k ++ "\",\"kind\":14,\"detail\":\"DSL Keyword\"}") keywords
        typeItems = map (\t -> "{\"label\":\"" ++ t ++ "\",\"kind\":7,\"detail\":\"Property Type\"}") types
        conceptItems = map (\c -> "{\"label\":\"" ++ c ++ "\",\"kind\":7,\"detail\":\"Concept Class\"}") conceptNames
        propItems = map (\p -> "{\"label\":\"" ++ p ++ "\",\"kind\":10,\"detail\":\"Property\"}") propNames
        relItems = map (\r -> "{\"label\":\"" ++ r ++ "\",\"kind\":6,\"detail\":\"Binary Relation\"}") relNames
    in intercalateComma (kwItems ++ typeItems ++ conceptItems ++ propItems ++ relItems)

getHoverInfo :: String -> Int -> Int -> Registry -> Maybe String
getHoverInfo content line char reg =
    let word = getWordAtPosition content line char
        modelIR = compileRegistry reg
        classes = irClasses modelIR
    in case filter (\c -> compClassName c == word) classes of
        (cls:_) ->
            let parentStr = case compParentClass cls of
                    Just p  -> "\n- **Subclass of:** `" ++ p ++ "`"
                    Nothing -> ""
                props = compProperties cls
                propLines = if null props then "" else "\n- **Properties:**\n" ++ unlines (map formatPropHover props)
            in Just $ "### Concept `" ++ compClassName cls ++ "`" ++ parentStr ++ propLines
        [] -> case filter (\p -> propName p == word) (properties reg) of
            (p:_) -> Just $ "### Property `" ++ propName p ++ "`\n- **Domain:** `" ++ domain p ++ "`\n- **Type:** `" ++ show (rangeType p) ++ "`"
            [] -> case filter (\r -> relName r == word) (relations reg) of
                (r:_) -> Just $ "### Relation `" ++ relName r ++ "`\n- **Domain:** `" ++ relDomain r ++ "`\n- **Range:** `" ++ relRange r ++ "`"
                [] -> Nothing

formatPropHover :: CompiledProperty -> String
formatPropHover p =
    let constraintsStr = case compConstraints p of
            [] -> ""
            cs -> " [" ++ unwords (map formatBound cs) ++ "]"
    in "  - `" ++ compPropName p ++ "`: `" ++ show (compPropType p) ++ "`" ++ constraintsStr

formatBound :: BoundConstraint -> String
formatBound (BoundConstraint op val) = show op ++ " " ++ valueToString val

getDefinitionLocation :: String -> Int -> Int -> String -> Maybe (String, Int, Int)
getDefinitionLocation content line char uri =
    let word = getWordAtPosition content line char
        linesList = lines content
    in if null word
       then Nothing
       else findDefinitionLine word linesList 0 uri

findDefinitionLine :: String -> [String] -> Int -> String -> Maybe (String, Int, Int)
findDefinitionLine _ [] _ _ = Nothing
findDefinitionLine word (l:ls) lineIdx uri
    | ("(def-concept " ++ word) `isInfixOf` l || ("(def-property " ++ word) `isInfixOf` l || ("(def-relation " ++ word) `isInfixOf` l =
        Just (uri, lineIdx, 0)
    | otherwise = findDefinitionLine word ls (lineIdx + 1) uri

getWordAtPosition :: String -> Int -> Int -> String
getWordAtPosition content lineIdx charIdx =
    let allLines = lines content
    in if lineIdx < 0 || lineIdx >= length allLines
       then ""
       else let lineStr = allLines !! lineIdx
                (before, after) = splitAt charIdx lineStr
                wBefore = reverse (takeWhile isIdentChar (reverse before))
                wAfter = takeWhile isIdentChar after
            in wBefore ++ wAfter
  where
    isIdentChar c = isAlphaNum c || c `elem` ("_:-" :: String)

-- Helpers for minimal JSON parsing / formatting without heavy dependencies
extractJsonString :: String -> String -> String
extractJsonString key json =
    let pattern = "\"" ++ key ++ "\":\""
    in case findSubstring pattern json of
        Nothing -> ""
        Just idx ->
            let rest = drop (idx + length pattern) json
                raw = extractUntilUnescapedQuote rest
            in unescapeJson raw

extractJsonId :: String -> String
extractJsonId json =
    let pattern = "\"id\":"
    in case findSubstring pattern json of
        Nothing -> "null"
        Just idx ->
            let rest = dropWhile (`elem` (" \t" :: String)) (drop (idx + length pattern) json)
            in case rest of
                ('"':cs) -> "\"" ++ extractUntilUnescapedQuote cs ++ "\""
                ('n':'u':'l':'l':_) -> "null"
                _ ->
                    let numStr = takeWhile (`elem` ("0123456789-" :: String)) rest
                    in if null numStr then "null" else numStr

extractJsonInt :: String -> String -> Int
extractJsonInt key json =
    let pattern = "\"" ++ key ++ "\":"
    in case findSubstring pattern json of
        Nothing -> 0
        Just idx ->
            let rest = dropWhile (`elem` (" \t" :: String)) (drop (idx + length pattern) json)
                numStr = takeWhile (`elem` ("0123456789-" :: String)) rest
            in case reads numStr of
                [(n, _)] -> n
                _        -> 0

extractUntilUnescapedQuote :: String -> String
extractUntilUnescapedQuote [] = []
extractUntilUnescapedQuote ('\\':c:cs) = '\\' : c : extractUntilUnescapedQuote cs
extractUntilUnescapedQuote ('"':_) = []
extractUntilUnescapedQuote (c:cs) = c : extractUntilUnescapedQuote cs

unescapeJson :: String -> String
unescapeJson [] = []
unescapeJson ('\\':'n':cs)  = '\n' : unescapeJson cs
unescapeJson ('\\':'r':cs)  = '\r' : unescapeJson cs
unescapeJson ('\\':'t':cs)  = '\t' : unescapeJson cs
unescapeJson ('\\':'"':cs)  = '"'  : unescapeJson cs
unescapeJson ('\\':'\\':cs) = '\\' : unescapeJson cs
unescapeJson (c:cs)         = c    : unescapeJson cs

findSubstring :: String -> String -> Maybe Int
findSubstring pat str = go 0 str
  where
    go _ [] = Nothing
    go idx s@(_:cs)
        | pat `isPrefixOf` s = Just idx
        | otherwise          = go (idx + 1) cs

formatId :: String -> String
formatId "" = "null"
formatId s  = s

escapeJson :: String -> String
escapeJson [] = []
escapeJson ('\\':cs) = "\\\\" ++ escapeJson cs
escapeJson ('"':cs)  = "\\\"" ++ escapeJson cs
escapeJson ('\n':cs) = "\\n" ++ escapeJson cs
escapeJson ('\r':cs) = "\\r" ++ escapeJson cs
escapeJson ('\t':cs) = "\\t" ++ escapeJson cs
escapeJson (c:cs)    = c : escapeJson cs

intercalateComma :: [String] -> String
intercalateComma [] = ""
intercalateComma [x] = x
intercalateComma (x:xs) = x ++ "," ++ intercalateComma xs
