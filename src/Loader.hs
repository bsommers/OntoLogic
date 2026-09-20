{-# LANGUAGE OverloadedStrings #-}
module Loader 
    ( loadRegistryWithImports
    , loadRegistryWithLibPaths
    , loadRegistryWithImportsFromSearchPaths
    , stdlibSearchPaths
    , resolveImports
    , findImportFile
    , loadImportFrom
    ) where

import qualified Data.Text.IO as TIO
import Text.Megaparsec (parse, errorBundlePretty)
import System.FilePath ((</>), takeDirectory, isAbsolute, normalise)
import System.Directory (doesFileExist, doesDirectoryExist, canonicalizePath)
import System.Environment (lookupEnv, getExecutablePath)
import System.FilePath (splitSearchPath)
import Control.Monad (filterM)
import Paths_ontologic (getDataDir)
import qualified Data.Set as Set
import Data.List (intercalate)

import OntoLogic
import Parser (parseRegistry)

-- | Standard-library directories that exist, highest priority first.
stdlibSearchPaths :: IO [FilePath]
stdlibSearchPaths = do
    envPaths <- maybe [] splitSearchPath <$> lookupEnv "ONTOLOGIC_PATH"
    exeDir <- takeDirectory <$> getExecutablePath
    dataDir <- getDataDir
    filterM doesDirectoryExist $
        envPaths ++
        [ exeDir </> ".." </> "ontologic-lib"   -- release layout: bin/ontologic + ontologic-lib/
        , exeDir </> "ontologic-lib"
        , dataDir </> "ontologic-lib"            -- cabal/stack install
        , "ontologic-lib"                        -- running from a source checkout
        , "."                                    -- last: CWD-relative paths still work, but cannot shadow the stdlib
        ]

-- | Load a .logic file and its transitive imports using the default library paths.
loadRegistryWithImports :: FilePath -> IO (Either String Registry)
loadRegistryWithImports = loadRegistryWithLibPaths []

-- | Like 'loadRegistryWithImports', searching the given directories before the defaults.
loadRegistryWithLibPaths :: [FilePath] -> FilePath -> IO (Either String Registry)
loadRegistryWithLibPaths extra rootFile = do
    defaults <- stdlibSearchPaths
    loadRegistryWithImportsFromSearchPaths (extra ++ defaults) rootFile

-- | Load with additional search paths (e.g. standard library directories)
loadRegistryWithImportsFromSearchPaths :: [FilePath] -> FilePath -> IO (Either String Registry)
loadRegistryWithImportsFromSearchPaths searchPaths rootFile = do
    exists <- doesFileExist rootFile
    if not exists
    then return $ Left ("File not found: " ++ rootFile)
    else do
        canonRoot <- canonicalizePath rootFile
        resolveImports searchPaths canonRoot

-- | Locate one import by name in the given directories, in order.
findImportFile :: [FilePath] -> FilePath -> IO (Either String FilePath)
findImportFile _ rawPath | isAbsolute rawPath = do
    exists <- doesFileExist rawPath
    if exists
    then return $ Right (normalise rawPath)
    else return $ Left ("Import not found: " ++ rawPath)
findImportFile [] rawPath = return $ Left ("Import not found: " ++ rawPath)
findImportFile (dir:dirs) rawPath = do
    let candidate = dir </> rawPath
    exists <- doesFileExist candidate
    if exists
    then return $ Right (normalise candidate)
    else findImportFile dirs rawPath

-- | Resolve one import by name and load it with its own transitive imports.
--   The language server needs the resolved path as well as the registry.
loadImportFrom :: [FilePath] -> FilePath -> IO (Either String (FilePath, Registry))
loadImportFrom dirs rawPath = do
    found <- findImportFile dirs rawPath
    case found of
        Left err -> return (Left err)
        Right p -> do
            canon <- canonicalizePath p
            reg <- resolveImports dirs canon
            return (fmap (\r -> (canon, r)) reg)

-- | Internal recursive import resolver
resolveImports :: [FilePath] -> FilePath -> IO (Either String Registry)
resolveImports searchPaths rootCanonPath = do
    res <- go Set.empty [] rootCanonPath
    case res of
        Left err -> return $ Left err
        Right (_, reg) -> return $ Right (deduplicateRegistry reg)
  where
    go :: Set.Set FilePath -> [FilePath] -> FilePath -> IO (Either String (Set.Set FilePath, Registry))
    go finished visiting currentPath
        -- Cycle detection: file is currently in the active traversal stack
        | currentPath `elem` visiting =
            let cycleChain = reverse (currentPath : visiting)
            in return $ Left ("Circular import dependency detected: " ++ intercalate " -> " cycleChain)
        -- Diamond import: file has already been fully processed
        | Set.member currentPath finished = return $ Right (finished, emptyRegistry)
        | otherwise = do
            fileContent <- TIO.readFile currentPath
            case parse parseRegistry currentPath fileContent of
                Left err -> return $ Left ("Parse error in " ++ currentPath ++ ":\n" ++ errorBundlePretty err)
                Right directReg -> do
                    let currentDir = takeDirectory currentPath
                        allSearchPaths = currentDir : searchPaths
                        importDecls = imports directReg
                    
                    -- Process each import recursively
                    subRes <- foldMImport allSearchPaths finished (currentPath : visiting) directReg importDecls
                    case subRes of
                        Left err -> return $ Left err
                        Right (newFinished, mergedReg) ->
                            return $ Right (Set.insert currentPath newFinished, mergedReg)

    foldMImport :: [FilePath] -> Set.Set FilePath -> [FilePath] -> Registry -> [ImportDecl] -> IO (Either String (Set.Set FilePath, Registry))
    foldMImport _ finished _ accReg [] = return $ Right (finished, accReg)
    foldMImport searchDirs finished visiting accReg (imp:rest) = do
        foundPathRes <- findImportFile searchDirs (importPath imp)
        case foundPathRes of
            Left err -> return $ Left err
            Right targetPath -> do
                canonTarget <- canonicalizePath targetPath
                subRes <- go finished visiting canonTarget
                case subRes of
                    Left err -> return $ Left err
                    Right (newFinished, subReg) ->
                        let merged = mergeRegistries accReg subReg
                        in foldMImport searchDirs newFinished visiting merged rest


