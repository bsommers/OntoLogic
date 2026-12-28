module Emitters.Python where

import OntoLogic
import IR
import IR.InstanceCheck
import Data.Char (isAlpha, isAlphaNum, isAscii)
import Data.List (intercalate)

emitPython :: Registry -> String
emitPython reg =
    let modelIR = compileRegistry reg
        plan = planAxioms reg
        classes = irClasses modelIR
        hasChecks = not (null (planChecks plan))
        pydanticImport = if hasChecks
                         then "from pydantic import BaseModel, Field, model_validator\n"
                         else "from pydantic import BaseModel, Field\n"
        hasOptional = any (\c -> any (\p -> compCardinality p == CardZeroOrOne) (compProperties c)) classes
        hasList = any (\c -> any (\p -> compCardinality p `elem` [CardZeroOrMore, CardOneOrMore]) (compProperties c)) classes
        typingImport = case (hasOptional, hasList) of
            (True, True)   -> "from typing import Optional, List\n"
            (True, False)  -> "from typing import Optional\n"
            (False, True)  -> "from typing import List\n"
            (False, False) -> ""
        importSection = pydanticImport ++ (if null typingImport then "\n" else typingImport ++ "\n")
    in -- Relations can reference a class declared later in the file (or the class
       -- itself). Before PEP 649 (Python 3.14) annotations are evaluated eagerly,
       -- so such a reference raises NameError at import; the future import defers
       -- it and model_rebuild resolves it once every class exists.
       "from __future__ import annotations\n\n" ++
       importSection ++
       concatMap (\c -> emitPythonClass (checksForClass plan (compClassName c)) c) classes ++
       concatMap (\c -> sanitizeIdent (compClassName c) ++ ".model_rebuild()\n") classes ++
       notEnforcedComment "#" (planNotEnforced plan)

emitPythonClass :: [InstanceCheck] -> CompiledClass -> String
emitPythonClass checks cls =
    "class " ++ sanitizeIdent (compClassName cls) ++ "(" ++ maybe "BaseModel" sanitizeIdent (compParentClass cls) ++ "):\n" ++
    (if null (compProperties cls) && null checks
     then "    pass\n\n"
     else concatMap emitFieldWithConstraints (compProperties cls) ++
          concatMap emitPythonCheck checks ++ "\n")

-- | One model validator per enforced axiom. Subclasses inherit it.
emitPythonCheck :: InstanceCheck -> String
emitPythonCheck chk =
    "\n    @model_validator(mode=\"after\")\n" ++
    "    def check_" ++ checkName chk ++ "(self):\n" ++
    concatMap (\l -> "        # " ++ l ++ "\n") (sourceLines chk) ++
    "        if not " ++ emitPythonCheckExpr (checkExpr chk) ++ ":\n" ++
    "            raise ValueError(\"axiom " ++ checkName chk ++ " violated: " ++ escapePy (checkSource chk) ++ "\")\n" ++
    "        return self\n"
  where
    sourceLines c = case lines (filter (/= '\r') (checkSource c)) of
        (l : ls) -> (checkName c ++ ": " ++ l) : map ("  " ++) ls
        []       -> [checkName c]

emitPythonCheckExpr :: CheckExpr -> String
emitPythonCheckExpr = foldCheck CheckAlg
    { algTrue    = "True"
    , algFalse   = "False"
    , algPresent = \f -> "(" ++ pyField f ++ " is not None)"
    , algBool    = \f -> "(" ++ pyField f ++ " is True)"
    , algCompare = \op a b -> "(" ++ pyOperand a ++ " " ++ pyOp op ++ " " ++ pyOperand b ++ ")"
    , algAnd     = \a b -> "(" ++ a ++ " and " ++ b ++ ")"
    , algOr      = \a b -> "(" ++ a ++ " or " ++ b ++ ")"
    , algNot     = \a -> "(not " ++ a ++ ")"
    , algImplies = \a b -> "((not " ++ a ++ ") or " ++ b ++ ")"
    , algIff     = \a b -> "(" ++ a ++ " == " ++ b ++ ")"
    }
  where
    pyOp op = case op of
        OpEq  -> "=="
        OpNe  -> "!="
        OpGt  -> ">"
        OpGte -> ">="
        OpLt  -> "<"
        OpLte -> "<="
    pyOperand (OField f) = pyField f
    pyOperand (OLit l) = case l of
        LitString s -> "\"" ++ escapePy s ++ "\""
        LitBool b   -> if b then "True" else "False"
        _           -> maybe "None" id (literalText l)

-- | self.<field>, or getattr with an escaped name when the sanitized name is not
--   a plain Python identifier.
pyField :: Field -> String
pyField f =
    let n = sanitizeIdent (fieldName f)
        plain = case n of
            (c : cs) -> (isAlpha c || c == '_') && all (\x -> isAlphaNum x || x == '_') (c : cs) && all isAscii n
            []       -> False
    in if plain then "self." ++ n else "getattr(self, '" ++ escapePySingleQuoted n ++ "')"

escapePy :: String -> String
escapePy = escapeTargetString

-- | escapeTargetString only escapes the double-quote delimiter; it is unsafe
-- for the single-quoted getattr(...) string literals this emitter writes.
-- identChar (Parser.hs) permits a literal single quote in an identifier, and
-- sanitizeIdent does not strip it, so an identifier's single quotes must be
-- escaped before placement inside a single-quoted Python string literal.
escapePySingleQuoted :: String -> String
escapePySingleQuoted = concatMap esc
  where
    esc '\\' = "\\\\"
    esc '\'' = "\\'"
    esc c    = [c]

emitFieldWithConstraints :: CompiledProperty -> String
emitFieldWithConstraints p =
    let baseType = mapPythonType (compPropType p)
        fieldArgs = mapConstraintToPydantic (compPropType p) (compConstraints p)
        comment = if compIsInherited p
                  then "    # Overridden inherited property with subclass constraints\n"
                  else ""
        fName = sanitizeIdent (compPropName p)
    in comment ++ case compCardinality p of
        CardZeroOrOne ->
            let fieldStr = if null fieldArgs then "None" else "Field(default=None, " ++ fieldArgs ++ ")"
            in "    " ++ fName ++ ": Optional[" ++ baseType ++ "] = " ++ fieldStr ++ "\n"
        CardZeroOrMore ->
            "    " ++ fName ++ ": List[" ++ baseType ++ "] = Field(default_factory=list)\n"
        CardOneOrMore ->
            "    " ++ fName ++ ": List[" ++ baseType ++ "] = Field(min_length=1)\n"
        _ ->
            case compDefaultValue p of
                Just d ->
                    let defStr = formatPyDefault (compPropType p) d
                        fieldStr = if null fieldArgs then defStr else "Field(default=" ++ defStr ++ ", " ++ fieldArgs ++ ")"
                    in "    " ++ fName ++ ": " ++ baseType ++ " = " ++ fieldStr ++ "\n"
                Nothing ->
                    let fieldStr = if null fieldArgs then "" else " = Field(" ++ fieldArgs ++ ")"
                    in "    " ++ fName ++ ": " ++ baseType ++ fieldStr ++ "\n"

formatPyDefault :: PropertyType -> String -> String
formatPyDefault PTString s = show s
formatPyDefault PTBoolean "true" = "True"
formatPyDefault PTBoolean "True" = "True"
formatPyDefault PTBoolean "false" = "False"
formatPyDefault PTBoolean "False" = "False"
formatPyDefault _ val = val

mapConstraintToPydantic :: PropertyType -> [BoundConstraint] -> String
mapConstraintToPydantic pType constraints = 
    if not (pType `elem` [PTInteger, PTFloat, PTDouble])
    then ""
    else let args = filter (not . null) (map mapOpt constraints)
          in intercalate ", " args
  where
    mapOpt (BoundConstraint OpGt val)  = "gt=" ++ valueToString val
    mapOpt (BoundConstraint OpGte val) = "ge=" ++ valueToString val
    mapOpt (BoundConstraint OpLt val)  = "lt=" ++ valueToString val
    mapOpt (BoundConstraint OpLte val) = "le=" ++ valueToString val
    mapOpt _ = ""

mapPythonType :: PropertyType -> String
mapPythonType PTInteger    = "int"
mapPythonType PTFloat      = "float"
mapPythonType PTDouble     = "float"
mapPythonType PTBoolean    = "bool"
mapPythonType PTString     = "str"
mapPythonType (PTCustom c) = sanitizeIdent c
