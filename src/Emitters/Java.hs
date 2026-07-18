module Emitters.Java where

import OntoLogic

emitJava :: Registry -> [(String, String)]
emitJava reg = 
    map (\(name, parent) -> (name, emitJavaClass (axioms reg) (properties reg) (name, parent))) (concepts reg)

emitJavaClass :: [FOL] -> [Property] -> (Name, Maybe Name) -> String
emitJavaClass axs allProps (name, parent) = 
    let consts = getLocalConstraints name axs
    in "package com.hivemq.generated;\n" ++
       "import jakarta.validation.constraints.*;\n\n" ++
       "public class " ++ name ++ maybe "" (\p -> " extends " ++ p) parent ++ " {\n" ++
       concatMap (emitFieldWithConstraints consts) (filter (\p -> domain p == name) allProps) ++
       "}\n"

emitFieldWithConstraints :: [(String, String, String)] -> Property -> String
emitFieldWithConstraints consts p = 
    let pConsts = filter (\(name, _, _) -> name == propName p) consts
        annotations = concatMap mapConstraintToAnnotation pConsts
    in "    @NotNull\n" ++ annotations ++ "    private " ++ mapType (rangeType p) ++ " " ++ propName p ++ ";\n"

mapConstraintToAnnotation :: (String, String, String) -> String
mapConstraintToAnnotation (_, "gt", val)  = "    @Min(" ++ show (read val + 1 :: Integer) ++ ")\n"
mapConstraintToAnnotation (_, "gte", val) = "    @Min(" ++ val ++ ")\n"
mapConstraintToAnnotation (_, "lt", val)  = "    @Max(" ++ show (read val - 1 :: Integer) ++ ")\n"
mapConstraintToAnnotation (_, "lte", val) = "    @Max(" ++ val ++ ")\n"
mapConstraintToAnnotation _ = ""

mapType :: String -> String
mapType "Integer" = "Integer"
mapType "Boolean" = "boolean"
mapType _         = "String"

