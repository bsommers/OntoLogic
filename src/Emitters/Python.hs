module Emitters.Python where

import OntoLogic
import Data.List (intercalate)
import Text.Read (readMaybe)

emitPython :: Registry -> String
emitPython reg = 
    "from pydantic import BaseModel, Field\n" ++
    "from typing import Optional, List\n\n" ++
    concatMap (emitPythonClass (axioms reg) (properties reg)) (concepts reg)

emitPythonClass :: [FOL] -> [Property] -> (Name, Maybe Name) -> String
emitPythonClass axs allProps (name, parent) = 
    let consts = getLocalConstraints name axs
        warnings = inheritedPropertyWarnings name consts allProps
    in "class " ++ name ++ "(" ++ maybe "BaseModel" id parent ++ "):\n" ++
       warnings ++
       concatMap (emitFieldWithConstraints consts) (filter (\p -> domain p == name) allProps) ++
       "    pass\n\n"

inheritedPropertyWarnings :: Name -> [(String, String, String)] -> [Property] -> String
inheritedPropertyWarnings name consts allProps =
    let inheritedPropsWithConstraints = filter (\p -> domain p /= name && any (\(prop, _, _) -> prop == propName p) consts) allProps
        warnComments = map (\p -> "    # Warning: Inherited property '" ++ propName p ++ "' has local constraints in subclass " ++ name ++ "\n") inheritedPropsWithConstraints
    in concat warnComments


emitFieldWithConstraints :: [(String, String, String)] -> Property -> String
emitFieldWithConstraints consts p = 
    let pConsts = filter (\(name, _, _) -> name == propName p) consts
        fieldArgs = mapConstraintToPydantic (rangeType p) pConsts
        fieldStr = if null fieldArgs then "" else " = Field(" ++ fieldArgs ++ ")"
    in "    " ++ propName p ++ ": " ++ mapType (rangeType p) ++ fieldStr ++ "\n"

isNumeric :: String -> Bool
isNumeric val =
    case (readMaybe val :: Maybe Double) of
        Just _  -> True
        Nothing -> False

mapConstraintToPydantic :: String -> [(String, String, String)] -> String
mapConstraintToPydantic rType constraints = 
    if rType /= "Integer"
    then ""
    else let args = filter (not . null) (map mapOpt constraints)
         in intercalate ", " args
  where
    mapOpt (_, "gt", val)  | isNumeric val = "gt=" ++ val
    mapOpt (_, "gte", val) | isNumeric val = "ge=" ++ val
    mapOpt (_, "lt", val)  | isNumeric val = "lt=" ++ val
    mapOpt (_, "lte", val) | isNumeric val = "le=" ++ val
    mapOpt _ = ""

mapType :: String -> String
mapType "Integer" = "int"
mapType "Boolean" = "bool"
mapType _         = "str"


