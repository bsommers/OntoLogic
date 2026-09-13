{-# LANGUAGE OverloadedStrings #-}
module Loader 
    ( loadRegistryWithImports
    , loadRegistryWithImportsFromSearchPaths
    , resolveImports
    ) where

import qualified Data.Text.IO as TIO
import Text.Megaparsec (parse, errorBundlePretty)
import System.FilePath ((</>), takeDirectory, isAbsolute, normalise)
import System.Directory (doesFileExist, doesDirectoryExist, canonicalizePath)
import qualified Data.Set as Set
import Data.List (intercalate, nub)

import OntoLogic
import Parser (parseRegistry)

-- | Load a .logic file and all its transitive imports relative to file's location
loadRegistryWithImports :: FilePath -> IO (Either String Registry)
loadRegistryWithImports rootFile = do
    hasStdLib <- doesDirectoryExist "ontologic-lib"
    let defaultPaths = if hasStdLib then [".", "ontologic-lib"] else ["."]
    loadRegistryWithImportsFromSearchPaths defaultPaths rootFile

-- | Load with additional search paths (e.g. standard library directories)
loadRegistryWithImportsFromSearchPaths :: [FilePath] -> FilePath -> IO (Either String Registry)
loadRegistryWithImportsFromSearchPaths searchPaths rootFile = do
    exists <- doesFileExist rootFile
    if not exists
    then return $ Left ("File not found: " ++ rootFile)
    else do
        canonRoot <- canonicalizePath rootFile
        resolveImports searchPaths canonRoot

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

mergeRegistries :: Registry -> Registry -> Registry
mergeRegistries r1 r2 = Registry
    { concepts   = concepts r1 ++ concepts r2
    , axioms     = axioms r1 ++ axioms r2
    , properties = properties r1 ++ properties r2
    , relations  = relations r1 ++ relations r2
    , imports    = imports r1 ++ imports r2
    , namespaces = namespaces r1 ++ namespaces r2
    }

emptyRegistry :: Registry
emptyRegistry = Registry [] [] [] [] [] []

deduplicateRegistry :: Registry -> Registry
deduplicateRegistry reg = Registry
    { concepts   = nub (concepts reg)
    , axioms     = nub (axioms reg)
    , properties = nub (properties reg)
    , relations  = nub (relations reg)
    , imports    = nub (imports reg)
    , namespaces = nubByPrefix (namespaces reg)
    }
  where
    nubByPrefix ns = foldr (\n acc -> if any (\x -> nsPrefix x == nsPrefix n) acc then acc else n : acc) [] ns
