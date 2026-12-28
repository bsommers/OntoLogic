module Emitters.Java where

import OntoLogic
import IR
import IR.InstanceCheck
import Data.Char (toUpper)
import Data.List (nub)

emitJava :: Registry -> [(String, String)]
emitJava = emitJavaWithPackage "ontologic.generated"

emitJavaWithPackage :: String -> Registry -> [(String, String)]
emitJavaWithPackage pkg reg =
    let modelIR = compileRegistry reg
        plan = planAxioms reg
    in map (\cls -> (sanitizeIdent (compClassName cls), emitJavaClass pkg (checksForClass plan (compClassName cls)) cls)) (irClasses modelIR)

-- | Comment for package-info.java naming each axiom the classes do not check.
javaNotEnforcedComment :: Registry -> String
javaNotEnforcedComment = notEnforcedComment "//" . planNotEnforced . planAxioms

emitJavaClass :: String -> [InstanceCheck] -> CompiledClass -> String
emitJavaClass pkg checks cls =
    "package " ++ pkg ++ ";\n" ++
    "import jakarta.validation.constraints.*;\n" ++
    (if null checks then "" else "import java.util.Objects;\n") ++
    "\n" ++
    "public class " ++ sanitizeIdent (compClassName cls) ++ maybe "" (\p -> " extends " ++ sanitizeIdent p) (compParentClass cls) ++ " {\n" ++
    concatMap (emitFieldOrGetter (compClassName cls)) (compProperties cls) ++
    concatMap emitJavaCheck checks ++
    "}\n"

-- | One Bean Validation @AssertTrue per enforced axiom; subclasses inherit it.
--   A null field is reported by @NotNull, so the check passes on it.
emitJavaCheck :: InstanceCheck -> String
emitJavaCheck chk =
    let nullable = nub [ f | f <- checkFields (checkExpr chk), fieldType f /= PTBoolean, not (fieldOptional f) ]
        guard = if null nullable then "" else
            "        if (" ++ foldr1 (\a b -> a ++ " || " ++ b) [ getter f ++ " == null" | f <- nullable ] ++ ") {\n" ++
            "            return true;\n" ++
            "        }\n"
    in concatMap (\l -> "    // " ++ l ++ "\n") (checkCommentLines chk) ++
       "    @AssertTrue(message = \"axiom " ++ checkName chk ++ " violated: " ++ escapeJava (checkSource chk) ++ "\")\n" ++
       "    public boolean is" ++ capitalize (checkName chk) ++ "Satisfied() {\n" ++
       guard ++
       "        return " ++ emitJavaCheckExpr (checkExpr chk) ++ ";\n" ++
       "    }\n\n"

checkFields :: CheckExpr -> [Field]
checkFields = foldCheck CheckAlg
    { algTrue = [], algFalse = []
    , algPresent = const []
    , algBool = \f -> [f]
    , algCompare = \_ a b -> [ f | OField f <- [a, b] ]
    , algAnd = (++), algOr = (++), algNot = id, algImplies = (++), algIff = (++)
    }

getter :: Field -> String
getter f = "get" ++ capitalize (sanitizeIdent (fieldName f)) ++ "()"

emitJavaCheckExpr :: CheckExpr -> String
emitJavaCheckExpr = foldCheck CheckAlg
    { algTrue    = "true"
    , algFalse   = "false"
    -- A boolean property is a primitive in the generated class, so it is never null.
    , algPresent = \f -> if fieldType f == PTBoolean then "true" else "(" ++ getter f ++ " != null)"
    , algBool    = \f -> "(" ++ getter f ++ " == true)"
    , algCompare = compareJava
    , algAnd     = \a b -> "(" ++ a ++ " && " ++ b ++ ")"
    , algOr      = \a b -> "(" ++ a ++ " || " ++ b ++ ")"
    , algNot     = \a -> "!" ++ a
    , algImplies = \a b -> "(!" ++ a ++ " || " ++ b ++ ")"
    , algIff     = \a b -> "(" ++ a ++ " == " ++ b ++ ")"
    }
  where
    isStringSide (OField f) = fieldType f == PTString
    isStringSide (OLit (LitString _)) = True
    isStringSide _ = False
    compareJava op a b
        | isStringSide a || isStringSide b = case op of
            OpNe -> "!Objects.equals(" ++ operand a ++ ", " ++ operand b ++ ")"
            _    -> "Objects.equals(" ++ operand a ++ ", " ++ operand b ++ ")"
        | otherwise = "(" ++ operand a ++ " " ++ compOpSymbol op ++ " " ++ operand b ++ ")"
    -- Boxed numbers compare by value once unboxed to double.
    operand (OField f)
        | fieldType f `elem` [PTInteger, PTFloat, PTDouble] = getter f ++ ".doubleValue()"
        | otherwise = getter f
    operand (OLit l) = case l of
        LitString str -> "\"" ++ escapeJava str ++ "\""
        LitBool b     -> if b then "true" else "false"
        _             -> maybe "0" id (literalText l)

escapeJava :: String -> String
escapeJava = escapeTargetString

capitalize :: String -> String
capitalize [] = []
capitalize (x:xs) = toUpper x : xs

emitFieldOrGetter :: Name -> CompiledProperty -> String
emitFieldOrGetter _ p =
    let annotations = if compPropType p `elem` [PTInteger, PTFloat, PTDouble]
                      then concatMap (mapConstraintToAnnotation (compPropType p)) (compConstraints p)
                      else ""
        pName = sanitizeIdent (compPropName p)
        rawType = mapJavaType (compPropType p)
        (pType, notNullAnn) = case compCardinality p of
            CardZeroOrOne  -> (rawType, "")
            CardZeroOrMore -> ("java.util.List<" ++ rawType ++ ">", "")
            CardOneOrMore  -> ("java.util.List<" ++ rawType ++ ">", "    @jakarta.validation.constraints.NotEmpty\n")
            _              -> (rawType, "    @NotNull\n")
    in if not (compIsInherited p)
       then "    private " ++ pType ++ " " ++ pName ++ ";\n\n" ++
            notNullAnn ++ annotations ++ "    public " ++ pType ++ " get" ++ capitalize pName ++ "() {\n" ++
            "        return this." ++ pName ++ ";\n" ++
            "    }\n\n" ++
            "    public void set" ++ capitalize pName ++ "(" ++ pType ++ " val) {\n" ++
            "        this." ++ pName ++ " = val;\n" ++
            "    }\n\n"
       else "    // Overridden inherited property with subclass constraints\n" ++
            "    @Override\n" ++
            notNullAnn ++ annotations ++ "    public " ++ pType ++ " get" ++ capitalize pName ++ "() {\n" ++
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
