module Emitters.Python where

import OntoLogic
import IR
import Data.List (intercalate)
import Text.Read (readMaybe)

emitPython :: Registry -> String
emitPython reg =
    let classes = irClasses (compileRegistry reg)
        hasConditional = any (not . null . compConditionalAxioms) classes
        pydanticImport = if hasConditional
                         then "from pydantic import BaseModel, Field, model_validator\n\n"
                         else "from pydantic import BaseModel, Field\n\n"
    in -- Relations can reference a class declared later in the file (or the class
       -- itself). Before PEP 649 (Python 3.14) annotations are evaluated eagerly,
       -- so such a reference raises NameError at import; the future import defers
       -- it and model_rebuild resolves it once every class exists.
       "from __future__ import annotations\n\n" ++
       pydanticImport ++
       concatMap emitPythonClass classes ++
       concatMap (\c -> sanitizeIdent (compClassName c) ++ ".model_rebuild()\n") classes

emitPythonClass :: CompiledClass -> String
emitPythonClass cls =
    "class " ++ sanitizeIdent (compClassName cls) ++ "(" ++ maybe "BaseModel" sanitizeIdent (compParentClass cls) ++ "):\n" ++
    (if null (compProperties cls) && null (compConditionalAxioms cls)
     then "    pass\n\n"
     else concatMap emitFieldWithConstraints (compProperties cls) ++
          emitPythonConditionalValidators (compConditionalAxioms cls) ++ "\n")

emitPythonConditionalValidators :: [ConditionalConstraint] -> String
emitPythonConditionalValidators [] = ""
emitPythonConditionalValidators axs =
    "\n    @model_validator(mode=\"after\")\n" ++
    "    def validate_conditional_constraints(self):\n" ++
    concatMap emitSingleValidator axs ++
    "        return self\n"

emitSingleValidator :: ConditionalConstraint -> String
emitSingleValidator ax =
    "        if " ++ emitPythonExpr (condPremise ax) ++ " and not (" ++ emitPythonExpr (condConclusion ax) ++ "):\n" ++
    "            raise ValueError(\"Constraint failed: " ++ escapePy (condDescription ax) ++ "\")\n"

emitPythonExpr :: FOL -> String
emitPythonExpr (Predicate op args)
    | op `elem` ["eq", "ne", "gt", "gte", "lt", "lte"] =
        case args of
            [Var prop, Constant val] -> emitPythonBinary op prop val
            [Constant val, Var prop] -> emitPythonBinary (invertCompOp op) prop val
            _ -> "True"
    | otherwise =
        case args of
            (Var prop:_) -> "(str(getattr(self, '" ++ sanitizeIdent prop ++ "', None)).lower() == 'true')"
            []           -> "(str(getattr(self, '" ++ sanitizeIdent op ++ "', None)).lower() == 'true')"
            _            -> "True"
emitPythonExpr (And p1 p2) = "(" ++ emitPythonExpr p1 ++ " and " ++ emitPythonExpr p2 ++ ")"
emitPythonExpr (Or p1 p2)  = "(" ++ emitPythonExpr p1 ++ " or " ++ emitPythonExpr p2 ++ ")"
emitPythonExpr (Not p)     = "not (" ++ emitPythonExpr p ++ ")"
emitPythonExpr _           = "True"

emitPythonBinary :: String -> Name -> String -> String
emitPythonBinary op prop val =
    let fld = "self." ++ sanitizeIdent prop
    in case op of
        "eq" | val `elem` ["True", "true"]   -> "(str(getattr(self, '" ++ sanitizeIdent prop ++ "', None)).lower() == 'true')"
             | val `elem` ["False", "false"] -> "(str(getattr(self, '" ++ sanitizeIdent prop ++ "', None)).lower() == 'false')"
             | isNumber val                  -> "(" ++ fld ++ " is not None and " ++ fld ++ " == " ++ val ++ ")"
             | otherwise                     -> "(" ++ fld ++ " == \"" ++ escapePy val ++ "\")"
        "ne" | val `elem` ["True", "true"]   -> "(str(getattr(self, '" ++ sanitizeIdent prop ++ "', None)).lower() != 'true')"
             | val `elem` ["False", "false"] -> "(str(getattr(self, '" ++ sanitizeIdent prop ++ "', None)).lower() != 'false')"
             | isNumber val                  -> "(" ++ fld ++ " is None or " ++ fld ++ " != " ++ val ++ ")"
             | otherwise                     -> "(" ++ fld ++ " != \"" ++ escapePy val ++ "\")"
        "gt"  -> "(" ++ fld ++ " is not None and " ++ fld ++ " > " ++ val ++ ")"
        "gte" -> "(" ++ fld ++ " is not None and " ++ fld ++ " >= " ++ val ++ ")"
        "lt"  -> "(" ++ fld ++ " is not None and " ++ fld ++ " < " ++ val ++ ")"
        "lte" -> "(" ++ fld ++ " is not None and " ++ fld ++ " <= " ++ val ++ ")"
        _     -> "True"

invertCompOp :: String -> String
invertCompOp "gt"  = "lt"
invertCompOp "gte" = "lte"
invertCompOp "lt"  = "gt"
invertCompOp "lte" = "gte"
invertCompOp op    = op

escapePy :: String -> String
escapePy = concatMap (\c -> if c == '"' then "\\\"" else [c])

isNumber :: String -> Bool
isNumber s = case (readMaybe s :: Maybe Double) of
    Just _  -> True
    Nothing -> False

emitFieldWithConstraints :: CompiledProperty -> String
emitFieldWithConstraints p =
    let fieldArgs = mapConstraintToPydantic (compPropType p) (compConstraints p)
        fieldStr = if null fieldArgs then "" else " = Field(" ++ fieldArgs ++ ")"
        comment = if compIsInherited p
                  then "    # Overridden inherited property with subclass constraints\n"
                  else ""
    in comment ++ "    " ++ sanitizeIdent (compPropName p) ++ ": " ++ mapPythonType (compPropType p) ++ fieldStr ++ "\n"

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
