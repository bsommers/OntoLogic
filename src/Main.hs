module Main where

import Options.Applicative
import System.Exit (exitFailure)
import System.Process (callProcess)
import System.Directory (createDirectoryIfMissing)
import Control.Exception (try, IOException)

import OntoLogic
import IR (compileRegistry, irUnmappedAxioms)
import Loader (loadRegistryWithImports)
import Linter
import Emitters.Java (emitJavaWithPackage)
import Emitters.Python (emitPython)
import Emitters.Neo4j (emitCypher)
import Emitters.Owl (emitOwl)
import Emitters.Mermaid (emitMermaid)
import Emitters.D2 (emitD2)
import Emitters.JsonSchema (emitJsonSchema)
import Emitters.Shacl (emitShacl)
import Emitters.Rust (emitRust)
import Emitters.Go (emitGo)

data Args = Args
  { input       :: String
  , target      :: String
  , output      :: Maybe String
  , javaPackage :: Maybe String
  , render      :: Bool
  }

argsParser :: ParserInfo Args
argsParser = info (helper <*> opts) fullDesc
  where
    opts = Args
      <$> strOption (long "input" <> short 'i' <> help "Path to .logic file")
      <*> strOption (long "target" <> short 't' <> help "Target: java, python, rust, go, neo4j, owl, jsonschema, shacl, mermaid, d2, lint")
      <*> optional (strOption (long "output" <> short 'o' <> help "Output directory or file"))
      <*> optional (strOption (long "java-package" <> help "Java package name for generated models (default: com.hivemq.generated)"))
      <*> switch (long "render" <> help "Render output to image (requires mmdc or d2 CLI installed)")

main :: IO ()
main = do
    args <- execParser argsParser
    loadRes <- loadRegistryWithImports (input args)
    
    case loadRes of
        Left err -> do
            putStrLn err
            exitFailure
        Right registry -> do
            let errors = lintRegistry registry
            if not (null errors)
                then mapM_ putStrLn errors >> exitFailure
                else case (target args, output args) of
                    ("lint", _) -> processTarget "lint" "." (javaPackage args) (render args) registry
                    (t, Just out) -> processTarget t out (javaPackage args) (render args) registry
                    (t, Nothing) -> putStrLn ("Error: --output is required for target: " ++ t) >> exitFailure

processTarget :: String -> String -> Maybe String -> Bool -> Registry -> IO ()
processTarget "lint" _ _ _ _ = putStrLn "✅ Logic Validated successfully."

processTarget "java" out jPkg _ reg = do
    createDirectoryIfMissing True out
    warnUnmappedAxioms "Java" reg
    let pkg = maybe "com.hivemq.generated" id jPkg
    mapM_ (\(name, content) -> writeFile (out ++ "/" ++ name ++ ".java") content) (emitJavaWithPackage pkg reg)
    putStrLn $ "Generated Java models in " ++ out

processTarget "python" out _ _ reg = do
    createDirectoryIfMissing True out
    warnUnmappedAxioms "Python" reg
    writeFile (out ++ "/models.py") (emitPython reg)
    putStrLn $ "Generated Python models in " ++ out

processTarget "rust" out _ _ reg = do
    createDirectoryIfMissing True out
    warnUnmappedAxioms "Rust" reg
    writeFile (out ++ "/models.rs") (emitRust reg)
    putStrLn $ "Generated Rust models in " ++ out

processTarget "go" out _ _ reg = do
    createDirectoryIfMissing True out
    warnUnmappedAxioms "Go" reg
    writeFile (out ++ "/models.go") (emitGo reg)
    putStrLn $ "Generated Go models in " ++ out

processTarget "golang" out _ _ reg = do
    createDirectoryIfMissing True out
    warnUnmappedAxioms "Go" reg
    writeFile (out ++ "/models.go") (emitGo reg)
    putStrLn $ "Generated Go models in " ++ out

processTarget "neo4j" out _ _ reg = do
    createDirectoryIfMissing True out
    writeFile (out ++ "/graph.cypher") (emitCypher reg)
    putStrLn $ "Generated Neo4j Cypher in " ++ out

processTarget "owl" out _ _ reg = do
    createDirectoryIfMissing True out
    writeFile (out ++ "/ontology.owl") (emitOwl reg)
    putStrLn $ "Generated OWL ontology in " ++ out

processTarget "jsonschema" out _ _ reg = do
    createDirectoryIfMissing True out
    warnUnmappedAxioms "JSON Schema" reg
    writeFile (out ++ "/schema.json") (emitJsonSchema reg)
    putStrLn $ "Generated JSON Schema in " ++ out

processTarget "json" out _ _ reg = do
    createDirectoryIfMissing True out
    warnUnmappedAxioms "JSON Schema" reg
    writeFile (out ++ "/schema.json") (emitJsonSchema reg)
    putStrLn $ "Generated JSON Schema in " ++ out

processTarget "shacl" out _ _ reg = do
    createDirectoryIfMissing True out
    writeFile (out ++ "/shapes.ttl") (emitShacl reg)
    putStrLn $ "Generated SHACL shapes in " ++ out

processTarget "mermaid" out _ doRender reg = do
    createDirectoryIfMissing True out
    let outFile = out ++ "/class_diagram.mmd"
    writeFile outFile (emitMermaid reg)
    putStrLn $ "Generated Mermaid diagram in " ++ outFile
    if doRender
        then renderMermaid outFile
        else putStrLn "Skipping render (use --render to generate SVG)."

processTarget "d2" out _ doRender reg = do
    createDirectoryIfMissing True out
    let outFile = out ++ "/diagram.d2"
    writeFile outFile (emitD2 reg)
    putStrLn $ "Generated D2 diagram in " ++ outFile
    if doRender
        then renderD2 outFile
        else putStrLn "Skipping render (use --render to generate SVG)."

processTarget t _ _ _ _ = putStrLn ("Unknown target: " ++ t) >> exitFailure

warnUnmappedAxioms :: String -> Registry -> IO ()
warnUnmappedAxioms targetName reg = do
    let modelIR = compileRegistry reg
        unmapped = irUnmappedAxioms modelIR
    if null unmapped
        then return ()
        else do
            putStrLn $ "⚠️  Warning: " ++ show (length unmapped) ++ " complex / conditional axiom(s) could not be mapped to " ++ targetName ++ " field constraints:"
            mapM_ (\ax -> putStrLn $ "   - " ++ show ax) unmapped

-- Helpers for rendering
renderMermaid :: String -> IO ()
renderMermaid src = do
    let svg = src ++ ".svg"
    putStrLn $ "Rendering to " ++ svg ++ " using mmdc..."
    result <- try (callProcess "mmdc" ["-i", src, "-o", svg]) :: IO (Either IOException ())
    case result of
        Left _ -> putStrLn "⚠️  Error: 'mmdc' (Mermaid CLI) not found or failed. Install with 'npm install -g @mermaid-js/mermaid-cli'"
        Right _ -> putStrLn "✅ Rendered SVG successfully."

renderD2 :: String -> IO ()
renderD2 src = do
    let svg = src ++ ".svg"
    putStrLn $ "Rendering to " ++ svg ++ " using d2..."
    result <- try (callProcess "d2" [src, svg]) :: IO (Either IOException ())
    case result of
        Left _ -> putStrLn "⚠️  Error: 'd2' CLI not found or failed. Install from https://d2lang.com"
        Right _ -> putStrLn "✅ Rendered SVG successfully."
