{-# LANGUAGE OverloadedStrings #-}
module REPL (runREPL, evalREPLCommand, REPLState(..), initialREPLState) where

import System.IO (hFlush, stdout, isEOF)
import qualified Data.Text as T
import Text.Megaparsec (parse, errorBundlePretty)
import Data.List (isPrefixOf)

import OntoLogic
import Parser (parseRegistry)
import Linter (lintRegistry)
import Loader (loadRegistryWithImports)
import IR (compileRegistry)
import Emitters.Java (emitJava)
import Emitters.Python (emitPython)
import Emitters.Rust (emitRust)
import Emitters.Go (emitGo)
import Emitters.JsonSchema (emitJsonSchema)
import Emitters.Shacl (emitShacl)
import Emitters.TypeScript (emitTypeScript)
import Emitters.OpenApi (emitOpenApi)
import Emitters.GraphQL (emitGraphQL)
import Emitters.SMT (emitSMT)
import Solver
    ( checkConsistencyWith
    , proveSubsumptionWith
    , findUnsatConceptsWith
    , Prover(..)
    , parseProver
    , proverName
    , SolverResult(..)
    , SubsumptionResult(..)
    )

data REPLState = REPLState
    { replRegistry :: Registry
    , replLoadedFile :: Maybe FilePath
    , replProver :: Prover
    } deriving (Show, Eq)

initialREPLState :: REPLState
initialREPLState = REPLState (Registry [] [] [] [] [] []) Nothing AutoProver

-- | Main interactive REPL loop
runREPL :: IO ()
runREPL = do
    putStrLn "╔════════════════════════════════════════════════════════════╗"
    putStrLn "║              OntoLogic Interactive REPL v1.0               ║"
    putStrLn "║   Type ':help' for commands or enter DSL expressions       ║"
    putStrLn "╚════════════════════════════════════════════════════════════╝"
    loop initialREPLState
  where
    loop state = do
        putStr "ontologic> "
        hFlush stdout
        eof <- isEOF
        if eof
            then putStrLn "\nGoodbye!"
            else do
                line <- getLine
                case trim line of
                    ":quit" -> putStrLn "Goodbye!"
                    ":q"    -> putStrLn "Goodbye!"
                    "exit"  -> putStrLn "Goodbye!"
                    ""      -> loop state
                    cmd     -> do
                        (newState, output) <- evalREPLCommand state cmd
                        putStrLn output
                        loop newState

-- | Evaluate a single REPL command or expression
evalREPLCommand :: REPLState -> String -> IO (REPLState, String)
evalREPLCommand state input
    | input `elem` [":help", ":?"] =
        return (state, unlines
            [ "Available REPL Commands:"
            , "  :load <file.logic>    Load a .logic file and all its imports"
            , "  :show                 Display active registry concepts, properties, relations"
            , "  :lint                 Run semantic linter checks"
            , "  :prover [name]        Show or set active SMT prover (z3, cvc5, vampire, auto)"
            , "  :solve / :check       Run SMT solver to check consistency & satisfiability"
            , "  :prove <A> <B>        Prove whether concept A is subsumed by concept B (A ⊑ B)"
            , "  :unsat                Detect empty/contradictory concepts using SMT solver"
            , "  :ir                   Display compiled ModelIR representation"
            , "  :emit <target>        Emit code (python, java, rust, go, ts, openapi, graphql, smt, json, shacl)"
            , "  :clear                Reset active session registry"
            , "  :quit / :q            Exit the REPL"
            , "  (def-concept ...)     Add DSL concept, property, relation, or axiom directly"
            ])

    | input == ":prover" =
        return (state, "Active SMT Prover: " ++ proverName (replProver state))

    | ":prover " `isPrefixOf` input =
        let pStr = trim (drop 8 input)
        in case parseProver pStr of
            Just p  -> return (state { replProver = p }, "✅ SMT Prover switched to: " ++ proverName p)
            Nothing -> return (state, "❌ Unknown prover backend '" ++ pStr ++ "'. Valid options: z3, cvc5, vampire, auto")

    | input == ":show" =
        let reg = replRegistry state
            report = unlines
                [ "Active Registry State:"
                , "  Concepts:   " ++ show (length (concepts reg)) ++ " -> " ++ show (map fst (concepts reg))
                , "  Properties: " ++ show (length (properties reg)) ++ " -> " ++ show (map propName (properties reg))
                , "  Relations:  " ++ show (length (relations reg)) ++ " -> " ++ show (map relName (relations reg))
                , "  Axioms:     " ++ show (length (axioms reg))
                , "  Prover:     " ++ proverName (replProver state)
                , "  Loaded:     " ++ maybe "<none>" id (replLoadedFile state)
                ]
        in return (state, report)

    | input == ":lint" =
        let errs = lintRegistry (replRegistry state)
        in if null errs
           then return (state, "✅ Semantic Linting Passed (0 errors).")
           else return (state, "❌ Linter Errors:\n" ++ unlines (map ("  - " ++) errs))

    | input == ":ir" =
        let ir = compileRegistry (replRegistry state)
        in return (state, "Compiled ModelIR:\n" ++ show ir)

    | input `elem` [":solve", ":check"] = do
        res <- checkConsistencyWith (replProver state) (replRegistry state)
        case res of
            Sat model -> return (state, "✅ SMT Satisfiable (SAT) via " ++ proverName (replProver state) ++ " — Consistent Model Found:\n" ++ model)
            Unsat -> return (state, "❌ SMT Unsatisfiable (UNSAT) via " ++ proverName (replProver state) ++ " — Logical Contradiction Detected!")
            Unknown out -> return (state, "⚠️  SMT Solver Result: " ++ out)
            SolverError err -> return (state, "❌ SMT Solver Error:\n" ++ err)

    | ":prove " `isPrefixOf` input = do
        let args = words (trim (drop 7 input))
        case args of
            [child, parent] -> do
                res <- proveSubsumptionWith (replProver state) (replRegistry state) child parent
                case res of
                    Subsumed -> return (state, "✅ Theorem Proved via " ++ proverName (replProver state) ++ ": '" ++ child ++ "' ⊑ '" ++ parent ++ "' (Every instance of " ++ child ++ " is necessarily a " ++ parent ++ ").")
                    NotSubsumed model -> return (state, "❌ Theorem Disproved via " ++ proverName (replProver state) ++ ": '" ++ child ++ "' is NOT subsumed by '" ++ parent ++ "'. Counterexample model:\n" ++ model)
                    ProofError err -> return (state, "❌ Solver Error in Subsumption Proof:\n" ++ err)
            _ -> return (state, "⚠️  Usage: :prove <ConceptA> <ConceptB>")

    | input == ":unsat" = do
        res <- findUnsatConceptsWith (replProver state) (replRegistry state)
        case res of
            Left err -> return (state, "❌ SMT Solver Error:\n" ++ err)
            Right [] -> return (state, "✅ All concepts are satisfiable (0 empty concepts) via " ++ proverName (replProver state) ++ ".")
            Right unsatList -> return (state, "❌ Unsatisfiable / Contradictory Concepts Found via " ++ proverName (replProver state) ++ ":\n" ++ unlines (map ("  - " ++) unsatList))

    | input == ":clear" =
        return (initialREPLState { replProver = replProver state }, "✨ Session registry cleared.")

    | ":load " `isPrefixOf` input = do
        let path = trim (drop 6 input)
        res <- loadRegistryWithImports path
        case res of
            Left err -> return (state, "❌ Error loading " ++ path ++ ": " ++ err)
            Right reg -> do
                let errs = lintRegistry reg
                    msg = if null errs
                          then "✅ Loaded " ++ path ++ " (" ++ show (length (concepts reg)) ++ " concepts, 0 lint errors)."
                          else "⚠️ Loaded " ++ path ++ " with " ++ show (length errs) ++ " lint warnings."
                return (REPLState reg (Just path) (replProver state), msg)

    | ":emit " `isPrefixOf` input =
        let target = trim (drop 6 input)
            reg = replRegistry state
        in case target of
            "python"    -> return (state, emitPython reg)
            "java"      -> return (state, unlines (map snd (emitJava reg)))
            "rust"      -> return (state, emitRust reg)
            "go"        -> return (state, emitGo reg)
            "golang"    -> return (state, emitGo reg)
            "ts"        -> return (state, emitTypeScript reg)
            "typescript" -> return (state, emitTypeScript reg)
            "zod"       -> return (state, emitTypeScript reg)
            "openapi"   -> return (state, emitOpenApi reg)
            "graphql"   -> return (state, emitGraphQL reg)
            "gql"       -> return (state, emitGraphQL reg)
            "smt"       -> return (state, emitSMT reg)
            "smtlib"    -> return (state, emitSMT reg)
            "json"      -> return (state, emitJsonSchema reg)
            "jsonschema" -> return (state, emitJsonSchema reg)
            "shacl"     -> return (state, emitShacl reg)
            other       -> return (state, "❌ Unknown emit target: " ++ other)

    | otherwise = do
        -- Try parsing as DSL S-expression
        case parse parseRegistry "<repl>" (T.pack input) of
            Left err -> return (state, "❌ Parse Error:\n" ++ errorBundlePretty err)
            Right directReg ->
                let merged = mergeRegistries (replRegistry state) directReg
                    errs = lintRegistry merged
                    lintMsg = if null errs then "" else "\n⚠️  Lint warning: " ++ head errs
                in return (state { replRegistry = merged }, "Added to registry." ++ lintMsg)

trim :: String -> String
trim = f . f
  where f = reverse . dropWhile (`elem` (" \t\r\n" :: String))

mergeRegistries :: Registry -> Registry -> Registry
mergeRegistries r1 r2 = Registry
    { concepts   = concepts r1 ++ concepts r2
    , axioms     = axioms r1 ++ axioms r2
    , properties = properties r1 ++ properties r2
    , relations  = relations r1 ++ relations r2
    , imports    = imports r1 ++ imports r2
    , namespaces = namespaces r1 ++ namespaces r2
    }
