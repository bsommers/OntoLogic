module Emitters.Java where

import OntoLogic
import Text.Read (readMaybe)

emitJava :: Registry -> [(String, String)]
emitJava reg = 
    map (\(name, parent) -> (name, emitJavaClass (axioms reg) (properties reg) (name, parent))) (concepts reg)

emitJavaClass :: [FOL] -> [Property] -> (Name, Maybe Name) -> String
emitJavaClass axs allProps (name, parent) = 
    let consts = getLocalConstraints name axs
        warnings = inheritedPropertyWarnings name consts allProps
    in "package com.hivemq.generated;\n" ++
       "import jakarta.validation.constraints.*;\n\n" ++
       "public class " ++ name ++ maybe "" (\p -> " extends " ++ p) parent ++ " {\n" ++
       warnings ++
       concatMap (emitFieldWithConstraints consts) (filter (\p -> domain p == name) allProps) ++
       "}\n"

inheritedPropertyWarnings :: Name -> [(String, String, String)] -> [Property] -> String
inheritedPropertyWarnings name consts allProps =
    let inheritedPropsWithConstraints = filter (\p -> domain p /= name && any (\(prop, _, _) -> prop == propName p) consts) allProps
        warnComments = map (\p -> "    // Warning: Inherited property '" ++ propName p ++ "' has local constraints in subclass " ++ name ++ "\n") inheritedPropsWithConstraints
    in concat warnComments

emitFieldWithConstraints :: [(String, String, String)] -> Property -> String
emitFieldWithConstraints consts p = 
    let pConsts = filter (\(name, _, _) -> name == propName p) consts
        annotations = concatMap mapConstraintToAnnotation pConsts
    in "    @NotNull\n" ++ annotations ++ "    private " ++ mapType (rangeType p) ++ " " ++ propName p ++ ";\n"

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


