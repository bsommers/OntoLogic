module Emitters.Java where

import OntoLogic
import Text.Read (readMaybe)
import Data.Char (toUpper)

emitJava :: Registry -> [(String, String)]
emitJava reg = 
    map (\(name, parent) -> (name, emitJavaClass (concepts reg) (axioms reg) (properties reg) (name, parent))) (concepts reg)

emitJavaClass :: [(Name, Maybe Name)] -> [FOL] -> [Property] -> (Name, Maybe Name) -> String
emitJavaClass conceptsList axs allProps (name, parent) = 
    let consts = getLocalConstraints name axs
        -- We emit properties that either belong directly to this concept OR are inherited by this concept, have constraints, and are of Integer type
        propertiesToEmit = filter (\p -> domain p == name || (domain p /= name && isInherited name p conceptsList && any (\(prop, _, _) -> prop == propName p) consts && rangeType p == "Integer")) allProps
    in "package com.hivemq.generated;\n" ++
       "import jakarta.validation.constraints.*;\n\n" ++
       "public class " ++ name ++ maybe "" (\p -> " extends " ++ p) parent ++ " {\n" ++
       concatMap (emitFieldOrGetter name consts) propertiesToEmit ++
       "}\n"

capitalize :: String -> String
capitalize [] = []
capitalize (x:xs) = toUpper x : xs

emitFieldOrGetter :: Name -> [(String, String, String)] -> Property -> String
emitFieldOrGetter currentConcept consts p = 
    let pConsts = filter (\(name, _, _) -> name == propName p) consts
        annotations = if rangeType p == "Integer"
                      then concatMap mapConstraintToAnnotation pConsts
                      else ""
        pName = propName p
        pType = mapType (rangeType p)
    in if domain p == currentConcept 
       then "    private " ++ pType ++ " " ++ pName ++ ";\n\n" ++
            "    @NotNull\n" ++ annotations ++ "    public " ++ pType ++ " get" ++ capitalize pName ++ "() {\n" ++
            "        return this." ++ pName ++ ";\n" ++
            "    }\n\n" ++
            "    public void set" ++ capitalize pName ++ "(" ++ pType ++ " val) {\n" ++
            "        this." ++ pName ++ " = val;\n" ++
            "    }\n\n"
       else "    // Overridden inherited property with subclass constraints\n" ++
            "    @Override\n" ++
            "    @NotNull\n" ++ annotations ++ "    public " ++ pType ++ " get" ++ capitalize pName ++ "() {\n" ++
            "        return super.get" ++ capitalize pName ++ "();\n" ++
            "    }\n\n"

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




