module Emitters.Python where

import OntoLogic
import IR
import Data.List (intercalate)

emitPython :: Registry -> String
emitPython reg =
    let classes = irClasses (compileRegistry reg)
    in -- Relations can reference a class declared later in the file (or the class
       -- itself). Before PEP 649 (Python 3.14) annotations are evaluated eagerly,
       -- so such a reference raises NameError at import; the future import defers
       -- it and model_rebuild resolves it once every class exists.
       "from __future__ import annotations\n\n" ++
       "from pydantic import BaseModel, Field\n\n" ++
       concatMap emitPythonClass classes ++
       concatMap (\c -> sanitizeIdent (compClassName c) ++ ".model_rebuild()\n") classes

emitPythonClass :: CompiledClass -> String
emitPythonClass cls =
    "class " ++ sanitizeIdent (compClassName cls) ++ "(" ++ maybe "BaseModel" sanitizeIdent (compParentClass cls) ++ "):\n" ++
    (if null (compProperties cls)
     then "    pass\n\n"
     else concatMap emitFieldWithConstraints (compProperties cls) ++ "\n")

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
