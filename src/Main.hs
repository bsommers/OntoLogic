module Main where

import Options.Applicative
import Text.Megaparsec (parse, errorBundlePretty)
import qualified Data.Text.IO as TIO
import qualified Data.Text as T
import System.Exit (exitFailure)

import OntoLogic
import Parser
import Linter
import Emitters.Java (emitJava)
import Emitters.Python (emitPython)
import Emitters.Neo4j (emitCypher)
import Emitters.Owl (emitOwl)

data Args = Args
  { input  :: String
  , target :: String
  , output :: String
  }

argsParser :: ParserInfo Args
argsParser = info (helper <*> opts) fullDesc
  where
    opts = Args
      <$> strOption (long "input" <> short 'i' <> help "Path to .logic file")
      <*> strOption (long "target" <> short 't' <> help "Target: java, python, neo4j, owl, lint")
      <*> strOption (long "output" <> short 'o' <> help "Output directory or file")

main :: IO ()
main = do
    args <- execParser argsParser
    content <- TIO.readFile (input args)
    
    case parse parseRegistry (input args) content of
        Left err -> do
            putStrLn $ errorBundlePretty err
            exitFailure
        Right registry -> do
            let errors = lintRegistry registry
            if not (null errors)
                then mapM_ putStrLn errors >> error "Validation Failed."
                else processTarget (target args) (output args) registry

processTarget :: String -> String -> Registry -> IO ()
processTarget "lint" _ _ = putStrLn "✅ Logic Validated successfully."
processTarget "java" out reg = writeFile (out ++ "/Model.java") (emitJava reg)
processTarget "python" out reg = writeFile (out ++ "/models.py") (emitPython reg)
processTarget "neo4j" out reg = writeFile (out ++ "/graph.cypher") (emitCypher reg)
processTarget "owl" out reg = writeFile (out ++ "/ontology.owl") (emitOwl reg)
processTarget t _ _ = putStrLn $ "Unknown target: " ++ t
