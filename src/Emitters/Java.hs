module Emitters.Java where

import OntoLogic
import IR
import Data.Char (toUpper)

emitJava :: Registry -> [(String, String)]
emitJava = emitJavaWithPackage "com.hivemq.generated"

emitJavaWithPackage :: String -> Registry -> [(String, String)]
emitJavaWithPackage pkg reg =
    let modelIR = compileRegistry reg
    in map (\cls -> (sanitizeIdent (compClassName cls), emitJavaClass pkg cls)) (irClasses modelIR)

emitJavaClass :: String -> CompiledClass -> String
emitJavaClass pkg cls =
    "package " ++ pkg ++ ";\n" ++
    "import jakarta.validation.constraints.*;\n\n" ++
    "public class " ++ sanitizeIdent (compClassName cls) ++ maybe "" (\p -> " extends " ++ sanitizeIdent p) (compParentClass cls) ++ " {\n" ++
    concatMap (emitFieldOrGetter (compClassName cls)) (compProperties cls) ++
    "}\n"

capitalize :: String -> String
capitalize [] = []
capitalize (x:xs) = toUpper x : xs

emitFieldOrGetter :: Name -> CompiledProperty -> String
emitFieldOrGetter _ p =
    let annotations = if compPropType p `elem` [PTInteger, PTFloat, PTDouble]
                      then concatMap (mapConstraintToAnnotation (compPropType p)) (compConstraints p)
                      else ""
        pName = sanitizeIdent (compPropName p)
        pType = mapJavaType (compPropType p)
    in if not (compIsInherited p)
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

mapConstraintToAnnotation :: PropertyType -> BoundConstraint -> String
mapConstraintToAnnotation PTInteger (BoundConstraint OpGt (VInt n)) =
    "    @Min(" ++ show (n + 1) ++ ")\n"
mapConstraintToAnnotation PTInteger (BoundConstraint OpGte (VInt n)) =
    "    @Min(" ++ show n ++ ")\n"
mapConstraintToAnnotation PTInteger (BoundConstraint OpLt (VInt n)) =
    "    @Max(" ++ show (n - 1) ++ ")\n"
mapConstraintToAnnotation PTInteger (BoundConstraint OpLte (VInt n)) =
    "    @Max(" ++ show n ++ ")\n"
mapConstraintToAnnotation pType (BoundConstraint OpGt val) | pType `elem` [PTFloat, PTDouble] =
    "    @DecimalMin(value = \"" ++ valueToString val ++ "\", inclusive = false)\n"
mapConstraintToAnnotation pType (BoundConstraint OpGte val) | pType `elem` [PTFloat, PTDouble] =
    "    @DecimalMin(\"" ++ valueToString val ++ "\")\n"
mapConstraintToAnnotation pType (BoundConstraint OpLt val) | pType `elem` [PTFloat, PTDouble] =
    "    @DecimalMax(value = \"" ++ valueToString val ++ "\", inclusive = false)\n"
mapConstraintToAnnotation pType (BoundConstraint OpLte val) | pType `elem` [PTFloat, PTDouble] =
    "    @DecimalMax(\"" ++ valueToString val ++ "\")\n"
mapConstraintToAnnotation _ _ = ""

mapJavaType :: PropertyType -> String
mapJavaType PTInteger = "Integer"
mapJavaType PTFloat   = "Float"
mapJavaType PTDouble  = "Double"
mapJavaType PTBoolean = "boolean"
mapJavaType PTString  = "String"
mapJavaType (PTCustom n) = sanitizeIdent n
