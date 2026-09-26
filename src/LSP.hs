{-# LANGUAGE OverloadedStrings #-}
module LSP (runLSPServer, handleLSPRequest, handleLSPRequestIO, LSPState(..), initialLSPState, encodeMessage, readMessage) where

import System.IO (Handle, hFlush, stdout, stdin, hSetBinaryMode, hIsEOF)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BC
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Data.Text.Encoding.Error as TEE
import qualified Data.Map.Strict as Map
import Text.Megaparsec (parse, errorBundlePretty, ParseErrorBundle(..), errorOffset, reachOffset, PosState(..), SourcePos(..), unPos)
import qualified Data.List.NonEmpty as NE
import Data.Void (Void)
import System.FilePath (takeDirectory)
import Loader (stdlibSearchPaths, loadImportFrom)
import Data.List (isPrefixOf, isInfixOf)
import Data.Char (isAlphaNum, isSpace, isHexDigit, chr)

import OntoLogic
import Parser (parseRegistry, parseRegistryWithSource)
import Linter (lintRegistryFindings, lintRegistryFindingsWithSource, LintFinding(..))
import IR (compileRegistry, irClasses, compClassName, compParentClass, compProperties, compPropName, compPropType, compConstraints, CompiledProperty, compCardinality, compDefaultValue)
import Solver (checkConsistencyWith, explainUnsatWith, extractModel, Prover(AutoProver), SolverResult(..), UnsatExplanation(..))

data LSPState = LSPState
    { lspDocs :: Map.Map String String            -- URI -> Content
    , lspRegistries :: Map.Map String Registry    -- URI -> Parsed Registry
    , lspImportFiles :: Map.Map String [FilePath] -- URI -> files its imports resolved to
    } deriving (Show, Eq)

initialLSPState :: LSPState
initialLSPState = LSPState Map.empty Map.empty Map.empty

-- | Frame one message. Content-Length is the UTF-8 byte count, as the protocol
--   requires; counting characters desynchronises the stream on any non-ASCII content.
encodeMessage :: String -> BS.ByteString
encodeMessage body =
    let bytes = TE.encodeUtf8 (T.pack body)
    in BC.pack ("Content-Length: " ++ show (BS.length bytes) ++ "\r\n\r\n") <> bytes

-- | Read one framed message; Nothing at end of input or on a truncated body.
readMessage :: Handle -> IO (Maybe String)
readMessage h = do
    mLen <- readHeaders Nothing
    case mLen of
        Nothing -> return Nothing
        Just n -> do
            body <- BS.hGet h n
            return $ if BS.length body < n
                then Nothing
                else Just (T.unpack (TE.decodeUtf8With TEE.lenientDecode body))
  where
    readHeaders acc = do
        eof <- hIsEOF h
        if eof
            then return Nothing
            else do
                line <- BC.filter (/= '\r') <$> BS.hGetLine h
                if BS.null line
                    then maybe (readHeaders Nothing) (return . Just) acc
                    else readHeaders (contentLength line `orElse` acc)
    contentLength line =
        case BS.stripPrefix (BC.pack "Content-Length:") line of
            Just rest -> fst <$> BC.readInt (BC.dropWhile isSpace rest)
            Nothing   -> Nothing
    orElse new old = maybe old Just new

-- | Start the stdio JSON-RPC LSP Server Loop
runLSPServer :: IO ()
runLSPServer = do
    hSetBinaryMode stdin True
    hSetBinaryMode stdout True
    loop initialLSPState
  where
    loop state = do
        msg <- readMessage stdin
        case msg of
            Nothing -> return ()
            Just body
                | extractJsonString "method" body == "exit" -> return ()
                | otherwise -> do
                    (newState, responseOpt, notifs) <- handleLSPRequestIO state body
                    mapM_ send notifs
                    mapM_ send responseOpt
                    loop newState
    send body = BS.hPut stdout (encodeMessage body) >> hFlush stdout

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
                       "\"definitionProvider\":true," ++
                       "\"codeActionProvider\":true," ++
                       "\"executeCommandProvider\":{\"commands\":[\"ontologic.solve\",\"ontologic.explainUnsat\",\"ontologic.inspectModel\"]}" ++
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
                reg = Map.findWithDefault emptyRegistry uri (lspRegistries state)
                items = getCompletions reg
                resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":[" ++ items ++ "]}"
            in (state, Just resp, [])

        "textDocument/hover" ->
            let uri = extractJsonString "uri" rawJson
                line = extractJsonInt "line" rawJson
                char = extractJsonInt "character" rawJson
                content = Map.findWithDefault "" uri (lspDocs state)
                reg = Map.findWithDefault emptyRegistry uri (lspRegistries state)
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
            in (state, Just (definitionResponse reqId loc), [])

        "textDocument/codeAction" ->
            let uri = extractJsonString "uri" rawJson
                actions =
                    [ "{\"title\":\"Verify SMT Consistency (AutoProver)\",\"kind\":\"quickfix\",\"command\":{\"title\":\"Verify SMT Consistency\",\"command\":\"ontologic.solve\",\"arguments\":[\"" ++ escapeJson uri ++ "\"]}}"
                    , "{\"title\":\"Explain SMT Unsatisfiable Core\",\"kind\":\"quickfix\",\"command\":{\"title\":\"Explain UNSAT\",\"command\":\"ontologic.explainUnsat\",\"arguments\":[\"" ++ escapeJson uri ++ "\"]}}"
                    , "{\"title\":\"Inspect SMT Satisfying Model\",\"kind\":\"quickfix\",\"command\":{\"title\":\"Inspect Model\",\"command\":\"ontologic.inspectModel\",\"arguments\":[\"" ++ escapeJson uri ++ "\"]}}"
                    ]
                resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":[" ++ intercalateComma actions ++ "]}"
            in (state, Just resp, [])

        "workspace/executeCommand" ->
            let cmd = extractJsonString "command" rawJson
                resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"status\":\"executed\",\"command\":\"" ++ escapeJson cmd ++ "\"}}"
            in (state, Just resp, [])

        "shutdown" ->
            (state, Just ("{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":null}"), [])

        -- A notification has no id and must not be answered; a request must get a reply,
        -- and silence makes a client wait forever.
        _ | reqId == "null" -> (state, Nothing, [])
          | otherwise ->
            (state, Just ("{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++
                          ",\"error\":{\"code\":-32601,\"message\":\"Method not found: " ++
                          escapeJson method ++ "\"}}"), [])

updateDoc :: LSPState -> String -> String -> (LSPState, String)
updateDoc = updateDocWith emptyRegistry []

-- | Lint the document together with whatever its imports brought in, so a concept
--   defined in an imported file is not reported as undeclared. Problems that belong to
--   the imported files themselves are filtered out: they are not this document's fault.
updateDocWith :: Registry -> [String] -> LSPState -> String -> String -> (LSPState, String)
updateDocWith impReg impErrs state uri content =
    case parse parseRegistryWithSource uri (T.pack content) of
        Left bundle ->
            let (l, c) = parseErrorPosition bundle
                diag = mkDiag l c "ontologic-parser" (errorBundlePretty bundle)
            in ( state { lspDocs = Map.insert uri content (lspDocs state) }
               , publishDiagnostics uri [diag] )
        Right (reg, sourceTbl) ->
            let merged = deduplicateRegistry (reg <> impReg)
                inherited = map lintMessage (lintRegistryFindings impReg)
                own = filter ((`notElem` inherited) . lintMessage) (lintRegistryFindingsWithSource sourceTbl merged)
                place f = case lintPos f of
                    Just pos -> (posLine pos - 1, posCol pos - 1)
                    Nothing  -> case lintSymbol f >>= symbolPosition content of
                        Just (l, c) -> (l, c)
                        Nothing     -> (0, 0)
                diags = [ mkDiag (importLine content e) 0 "ontologic-imports" e | e <- impErrs ] ++
                        [ let (l, c) = place f in mkDiag l c "ontologic-linter" (lintMessage f) | f <- own ]
                newState = state
                    { lspDocs = Map.insert uri content (lspDocs state)
                    , lspRegistries = Map.insert uri merged (lspRegistries state)
                    }
            in (newState, publishDiagnostics uri diags)

mkDiag :: Int -> Int -> String -> String -> String
mkDiag line char source msg =
    "{\"range\":{\"start\":{\"line\":" ++ show line ++ ",\"character\":" ++ show char ++
    "},\"end\":{\"line\":" ++ show line ++ ",\"character\":100}},\"severity\":1,\"source\":\"" ++ source ++
    "\",\"message\":\"" ++ escapeJson msg ++ "\"}"

publishDiagnostics :: String -> [String] -> String
publishDiagnostics uri diags =
    "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"" ++
    escapeJson uri ++ "\",\"diagnostics\":[" ++ intercalateComma diags ++ "]}}"

-- | Line and column of the first parse error, zero-based for LSP.
parseErrorPosition :: ParseErrorBundle T.Text Void -> (Int, Int)
parseErrorPosition bundle =
    let err = NE.head (bundleErrors bundle)
        (_, pst) = reachOffset (errorOffset err) (bundlePosState bundle)
        pos = pstateSourcePos pst
    in (unPos (sourceLine pos) - 1, unPos (sourceColumn pos) - 1)

-- | Line and column of a symbol: its def-* declaration if present, else its first
--   whole-token occurrence. Nothing when the symbol does not appear in this document
--   (it came from an import), and the caller then falls back to (0, 0).
symbolPosition :: String -> Name -> Maybe (Int, Int)
symbolPosition content sym =
    case [ (i, col) | (i, l) <- numbered, definesWord sym l, Just col <- [tokenColumn sym l] ] of
        ((i, c):_) -> Just (i, c)
        [] -> case [ (i, c) | (i, l) <- numbered, Just c <- [tokenColumn sym l] ] of
            ((i, c):_) -> Just (i, c)
            []         -> Nothing
  where
    numbered = zip [0 ..] (lines content)

-- | Column of sym in the line, when it appears as a whole identifier.
tokenColumn :: Name -> String -> Maybe Int
tokenColumn sym l = go 0 l
  where
    go _ [] = Nothing
    go i rest
        | sym `isPrefixOf` rest && boundaryBefore i && boundaryAfter (drop (length sym) rest) = Just i
        | otherwise = go (i + 1) (tail rest)
    boundaryBefore 0 = True
    boundaryBefore i = not (isIdent (l !! (i - 1)))
    boundaryAfter [] = True
    boundaryAfter (c:_) = not (isIdent c)
    isIdent c = isAlphaNum c || c `elem` ("_:-" :: String)

-- | The line of the failing (import "...") form; the message ends with the path.
importLine :: String -> String -> Int
importLine content msg =
    let path = reverse (takeWhile (/= ' ') (reverse msg))
    in case [ i | (i, l) <- zip [0 ..] (lines content), "(import" `isInfixOf` l, path `isInfixOf` l ] of
        (i:_) -> i
        []    -> 0

-- | file:///a/b.logic -> /a/b.logic, with %XX decoded.
uriToPath :: String -> Maybe FilePath
uriToPath uri
    | "file://" `isPrefixOf` uri = Just (decode (drop 7 uri))
    | otherwise = Nothing
  where
    decode ('%':a:b:cs) | all isHexDigit [a, b] = chr (read ("0x" ++ [a, b])) : decode cs
    decode (c:cs) = c : decode cs
    decode [] = []

-- | Registry of everything the document imports, the files used, and any unresolved imports.
loadDocumentImports :: FilePath -> Registry -> IO (Registry, [FilePath], [String])
loadDocumentImports docPath reg = do
    libs <- stdlibSearchPaths
    let dirs = takeDirectory docPath : libs
    results <- mapM (loadImportFrom dirs . importPath) (imports reg)
    return ( mconcat [ r | Right (_, r) <- results ]
           , [ f | Right (f, _) <- results ]
           , [ e | Left e <- results ] )

-- | Server-side entry point: handles the requests that need the filesystem and
--   delegates the rest to the pure handler.
handleLSPRequestIO :: LSPState -> String -> IO (LSPState, Maybe String, [String])
handleLSPRequestIO state raw
    | method `elem` ["textDocument/didOpen", "textDocument/didChange"] =
        case (uriToPath uri, parse parseRegistry uri (T.pack text)) of
            (Just p, Right reg) -> do
                (impReg, impFiles, impErrs) <- loadDocumentImports p reg
                let (st, notif) = updateDocWith impReg impErrs state uri text
                return (st { lspImportFiles = Map.insert uri impFiles (lspImportFiles st) }, Nothing, [notif])
            _ -> return (handleLSPRequest state raw)
    | method == "textDocument/definition" = do
        let content = Map.findWithDefault "" uri (lspDocs state)
            word = getWordAtPosition content (extractJsonInt "line" raw) (extractJsonInt "character" raw)
        loc <- case findDefinitionLine word (lines content) 0 uri of
            Just l  -> return (Just l)
            Nothing -> searchImports word (Map.findWithDefault [] uri (lspImportFiles state))
        return (state, Just (definitionResponse (extractJsonId raw) loc), [])
    | method == "workspace/executeCommand" = do
        let cmd = extractJsonString "command" raw
            reqId = extractJsonId raw
            targetUri = case extractJsonFirstArgString raw of
                "" -> case extractJsonString "uri" raw of
                    "" -> case Map.keys (lspRegistries state) of
                        (u:_) -> u
                        []    -> ""
                    u  -> u
                u  -> u
            reg = Map.findWithDefault emptyRegistry targetUri (lspRegistries state)
        case cmd of
            "ontologic.solve" -> do
                res <- checkConsistencyWith AutoProver reg
                let (status, details) = case res of
                        Sat _        -> ("sat", "Satisfiable (SAT): Consistent Model Found")
                        Unsat        -> ("unsat", "Unsatisfiable (UNSAT): Logical Contradiction Detected")
                        Unknown u    -> ("unknown", u)
                        SolverError e-> ("error", e)
                    resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"status\":\"" ++ status ++ "\",\"details\":\"" ++ escapeJson details ++ "\"}}"
                return (state, Just resp, [])
            "ontologic.explainUnsat" -> do
                res <- explainUnsatWith AutoProver reg
                let (status, coreStr, details) = case res of
                        Left err -> ("error", "[]", err)
                        Right exp1 -> ("unsat", "[" ++ intercalateComma (map (\n -> "\"" ++ escapeJson n ++ "\"") (unsatCoreNames exp1)) ++ "]", unlines (unsatCoreDetails exp1))
                    resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"status\":\"" ++ status ++ "\",\"core\":" ++ coreStr ++ ",\"details\":\"" ++ escapeJson details ++ "\"}}"
                return (state, Just resp, [])
            "ontologic.inspectModel" -> do
                res <- checkConsistencyWith AutoProver reg
                let (status, modelStr) = case res of
                        Sat m        -> ("sat", maybe m id (extractModel res))
                        Unsat        -> ("unsat", "No satisfying model (UNSAT)")
                        Unknown u    -> ("unknown", u)
                        SolverError e-> ("error", e)
                    resp = "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"status\":\"" ++ status ++ "\",\"model\":\"" ++ escapeJson modelStr ++ "\"}}"
                return (state, Just resp, [])
            _ -> return (handleLSPRequest state raw)
    | otherwise = return (handleLSPRequest state raw)
  where
    method = extractJsonString "method" raw
    uri = extractJsonString "uri" raw
    text = extractJsonString "text" raw
    searchImports _ [] = return Nothing
    searchImports word (f:fs) = do
        content <- readFile f
        case findDefinitionLine word (lines content) 0 ("file://" ++ f) of
            Just l  -> return (Just l)
            Nothing -> searchImports word fs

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
            (p:_) ->
                let cardStr = case propCardinality p of
                        CardDefault -> ""
                        c -> "\n- **Cardinality:** `" ++ cardinalityToString c ++ "`"
                    defStr = case propDefault p of
                        Nothing -> ""
                        Just d  -> "\n- **Default:** `" ++ d ++ "`"
                in Just $ "### Property `" ++ propName p ++ "`\n- **Domain:** `" ++ domain p ++ "`\n- **Type:** `" ++ show (rangeType p) ++ "`" ++ cardStr ++ defStr
            [] -> case filter (\r -> relName r == word) (relations reg) of
                (r:_) ->
                    let cardStr = case relCardinality r of
                            CardDefault -> ""
                            c -> "\n- **Cardinality:** `" ++ cardinalityToString c ++ "`"
                    in Just $ "### Relation `" ++ relName r ++ "`\n- **Domain:** `" ++ relDomain r ++ "`\n- **Range:** `" ++ relRange r ++ "`" ++ cardStr
                [] -> Nothing

formatPropHover :: CompiledProperty -> String
formatPropHover p =
    let constraintsStr = case compConstraints p of
            [] -> ""
            cs -> " [" ++ unwords (map formatBound cs) ++ "]"
        cardStr = case compCardinality p of
            CardDefault -> ""
            c -> " (" ++ cardinalityToString c ++ ")"
        defStr = case compDefaultValue p of
            Nothing -> ""
            Just d  -> " = " ++ d
    in "  - `" ++ compPropName p ++ "`: `" ++ show (compPropType p) ++ "`" ++ cardStr ++ constraintsStr ++ defStr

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
    | definesWord word l = Just (uri, lineIdx, 0)
    | otherwise = findDefinitionLine word ls (lineIdx + 1) uri

-- | True when the line is a def-* form whose declared name is exactly word. Substring
--   matching sent "Tank" to the definition of "TankTruck".
definesWord :: String -> String -> Bool
definesWord word l =
    case words (map (\c -> if c `elem` ("()" :: String) then ' ' else c) l) of
        (kw:name:_) -> kw `elem` ["def-concept", "def-property", "def-relation"] && name == word
        _ -> False

definitionResponse :: String -> Maybe (String, Int, Int) -> String
definitionResponse reqId loc = case loc of
    Just (targetUri, targetLine, targetChar) ->
        "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":{\"uri\":\"" ++ escapeJson targetUri ++
        "\",\"range\":{\"start\":{\"line\":" ++ show targetLine ++ ",\"character\":" ++ show targetChar ++
        "},\"end\":{\"line\":" ++ show targetLine ++ ",\"character\":" ++ show (targetChar + 10) ++ "}}}}"
    Nothing -> "{\"jsonrpc\":\"2.0\",\"id\":" ++ formatId reqId ++ ",\"result\":null}"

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
extractJsonString key json = case afterKey key json of
    Just ('"':r) -> unescapeJson (extractUntilUnescapedQuote r)
    _            -> ""

-- | The text after "key" : , skipping whitespace on both sides of the colon. The old
--   helpers matched the literal "\"key\":\"" and so missed any pretty-printed JSON.
afterKey :: String -> String -> Maybe String
afterKey key json = go json
  where
    pat = "\"" ++ key ++ "\""
    go s = case findSubstring pat s of
        Nothing -> Nothing
        Just idx ->
            let afterPat = drop (idx + length pat) s
            in case dropWhile isSpace afterPat of
                (':':r) -> Just (dropWhile isSpace r)
                _       -> go afterPat

extractJsonId :: String -> String
extractJsonId json = case afterKey "id" json of
    Just ('"':r) -> "\"" ++ extractUntilUnescapedQuote r ++ "\""
    Just rest@(_:_)
        | "null" `isPrefixOf` rest -> "null"
        | otherwise -> let numStr = takeWhile (`elem` ("0123456789-" :: String)) rest
                       in if null numStr then "null" else numStr
    _ -> "null"

extractJsonInt :: String -> String -> Int
extractJsonInt key json = case afterKey key json of
    Just rest -> case reads (takeWhile (`elem` ("0123456789-" :: String)) rest) of
        [(n, _)] -> n
        _        -> 0
    Nothing -> 0

extractJsonFirstArgString :: String -> String
extractJsonFirstArgString json = case afterKey "arguments" json of
    Just rest ->
        let afterBracket = dropWhile isSpace (dropWhile (/= '[') rest)
        in case afterBracket of
            ('[':r) -> case dropWhile isSpace r of
                ('"':s) -> unescapeJson (extractUntilUnescapedQuote s)
                _       -> ""
            _       -> ""
    Nothing -> ""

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
unescapeJson ('\\':'u':a:b:c:d:cs)
    | all isHexDigit [a, b, c, d] = chr (read ("0x" ++ [a, b, c, d])) : unescapeJson cs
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
