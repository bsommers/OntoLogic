module Emitters.Java where

import OntoLogic
import Text.Read (readMaybe)

emitJava :: Registry -> [(String, String)]
emitJava reg = 
    map (\(name, parent) -> (name, emitJavaClass (concepts reg) (axioms reg) (properties reg) (name, parent))) (concepts reg)

emitJavaClass :: [(Name, Maybe Name)] -> [FOL] -> [Property] -> (Name, Maybe Name) -> String
emitJavaClass conceptsList axs allProps (name, parent) = 
    let consts = getLocalConstraints name axs
        -- We emit properties that either belong directly to this concept OR are inherited by this concept and have constraints
        propertiesToEmit = filter (\p -> domain p == name || (domain p /= name && isInherited name p conceptsList && any (\(prop, _, _) -> prop == propName p) consts)) allProps
    in "package com.hivemq.generated;\n" ++
       "import jakarta.validation.constraints.*;\n\n" ++
       "public class " ++ name ++ maybe "" (\p -> " extends " ++ p) parent ++ " {\n" ++
       concatMap (emitFieldWithConstraints name consts) propertiesToEmit ++
       "}\n"

isInherited :: Name -> Property -> [(Name, Maybe Name)] -> Bool
isInherited name p conceptsList =
    domain p `elem` getAncestors name conceptsList

getAncestors :: Name -> [(Name, Maybe Name)] -> [Name]
getAncestors name conceptsList =
    case lookup name conceptsList of
        Nothing -> []
        Just Nothing -> []
        Just (Just parent) -> parent : getAncestors parent conceptsList

emitFieldWithConstraints :: Name -> [(String, String, String)] -> Property -> String
emitFieldWithConstraints currentConcept consts p = 
    let pConsts = filter (\(name, _, _) -> name == propName p) consts
        annotations = concatMap mapConstraintToAnnotation pConsts
        comment = if domain p /= currentConcept 
                  then "    // Overridden inherited property with subclass constraints\n"
                  else ""
    in comment ++ "    @NotNull\n" ++ annotations ++ "    private " ++ mapType (rangeType p) ++ " " ++ propName p ++ ";\n"

mapConstraintToAnnotation :: (String, String, String) -> String
mapConstraintToAnnotation (_, "gt", val)  = 
    case readMaybe val :: Maybe Integer of
        Just n  -> "    @Min(" ++ show (n + 1) ++ ")\n"
        Nothing -> ""
mapConstraintToAnnotation (_, "gte", val) = 
    case readMaybe val :: Maybe Integer of
        Just n  -> "    @Min(" ++ show n ++ ")\n"
        Nothing -> ""
mapConstraintToAnnotation (_, "lt", val)  = 
    case readMaybe val :: Maybe Integer of
        Just n  -> "    @Max(" ++ show (n - 1) ++ ")\n"
        Nothing -> ""
mapConstraintToAnnotation (_, "lte", val) = 
    case readMaybe val :: Maybe Integer of
        Just n  -> "    @Max(" ++ show n ++ ")\n"
        Nothing -> ""
mapConstraintToAnnotation _ = ""

mapType :: String -> String
mapType "Integer" = "Integer"
mapType "Boolean" = "boolean"
mapType _         = "String"



