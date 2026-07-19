module Emitters.Python where

import OntoLogic
import Data.List (intercalate)
import Text.Read (readMaybe)

emitPython :: Registry -> String
emitPython reg = 
    "from pydantic import BaseModel, Field\n" ++
    "from typing import Optional, List\n\n" ++
    concatMap (emitPythonClass (concepts reg) (axioms reg) (properties reg)) (concepts reg)

emitPythonClass :: [(Name, Maybe Name)] -> [FOL] -> [Property] -> (Name, Maybe Name) -> String
emitPythonClass conceptsList axs allProps (name, parent) = 
    let consts = getLocalConstraints name axs
        -- We emit properties that either belong directly to this concept OR are inherited by this concept and have constraints
        propertiesToEmit = filter (\p -> domain p == name || (domain p /= name && isInherited name p conceptsList && any (\(prop, _, _) -> prop == propName p) consts)) allProps
    in "class " ++ name ++ "(" ++ maybe "BaseModel" id parent ++ "):\n" ++
       (if null propertiesToEmit
        then "    pass\n\n"
        else concatMap (emitFieldWithConstraints name consts) propertiesToEmit ++ "\n")

isInherited :: Name -> Property -> [(Name, Maybe Name)] -> Bool
isInherited name p conceptsList =
    domain p `elem` getAncestors name conceptsList

getAncestors :: Name -> [(Name, Maybe Name)] -> [Name]
getAncestors name conceptsList =
    case lookup name conceptsList of
        Nothing -> []
        Just Nothing -> []
        Just (Just parent) -> parent : getAncestors parent conceptsList

emitFieldWithConstraints :: Name -> [(String, String, String)] -> Property -> String
emitFieldWithConstraints currentConcept consts p = 
    let pConsts = filter (\(name, _, _) -> name == propName p) consts
        fieldArgs = mapConstraintToPydantic (rangeType p) pConsts
        fieldStr = if null fieldArgs then "" else " = Field(" ++ fieldArgs ++ ")"
        comment = if domain p /= currentConcept
                  then "    # Overridden inherited property with subclass constraints\n"
                  else ""
    in comment ++ "    " ++ propName p ++ ": " ++ mapType (rangeType p) ++ fieldStr ++ "\n"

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



