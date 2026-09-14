module Emitters.Python where

import OntoLogic
import IR
import Data.List (intercalate)

emitPython :: Registry -> String
emitPython reg = 
    let modelIR = compileRegistry reg
    in "from pydantic import BaseModel, Field\n" ++
       "from typing import Optional, List\n\n" ++
       concatMap emitPythonClass (irClasses modelIR)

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
