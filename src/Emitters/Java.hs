module Emitters.Java where

import OntoLogic

emitJava :: Registry -> [(String, String)]
emitJava reg = 
    map (\(name, parent) -> (name, emitJavaClass (properties reg) (name, parent))) (concepts reg)

emitJavaClass :: [Property] -> (Name, Maybe Name) -> String
emitJavaClass allProps (name, parent) = 
    "package com.hivemq.generated;\n" ++
    "import jakarta.validation.constraints.*;\n\n" ++
    "public class " ++ name ++ maybe "" (\p -> " extends " ++ p) parent ++ " {\n" ++
    concatMap emitField (filter (\p -> domain p == name) allProps) ++
    "}\n"

emitField :: Property -> String
emitField p = "    @NotNull\n    private " ++ mapType (rangeType p) ++ " " ++ propName p ++ ";\n"

mapType :: String -> String
mapType "Integer" = "Integer"
mapType "Boolean" = "boolean"
mapType _         = "String"
