module Emitters.Python where

import OntoLogic
import Data.Graph (graphFromEdges, topSort)
import Data.List (intercalate)
import Text.Read (readMaybe)

topologicalSortConcepts :: [(Name, Maybe Name)] -> [(Name, Maybe Name)]
topologicalSortConcepts conceptList =
    let edges = [ (c, fst c, maybe [] (\p -> [p]) (snd c)) | c <- conceptList ]
        (graph, nodeFromVertex, _) = graphFromEdges edges
        sortedVertices = reverse (topSort graph)
    in map (\v -> let (c, _, _) = nodeFromVertex v in c) sortedVertices

emitPython :: Registry -> String
emitPython reg = 
    let sortedConcepts = topologicalSortConcepts (concepts reg)
    in "from pydantic import BaseModel, Field\n" ++
       "from typing import Optional, List\n\n" ++
       concatMap (emitPythonClass sortedConcepts (axioms reg) (properties reg)) sortedConcepts

emitPythonClass :: [(Name, Maybe Name)] -> [FOL] -> [Property] -> (Name, Maybe Name) -> String
emitPythonClass conceptsList axs allProps (name, parent) = 
    let consts = getLocalConstraints name axs
        -- We emit properties that either belong directly to this concept OR are inherited by this concept, have constraints, and are of numeric type
        propertiesToEmit = filter (\p -> domain p == name || (domain p /= name && isInherited name p conceptsList && any (\(prop, _, _) -> prop == propName p) consts && rangeType p `elem` ["Integer", "Float", "Double"])) allProps
    in "class " ++ name ++ "(" ++ maybe "BaseModel" id parent ++ "):\n" ++
       (if null propertiesToEmit
        then "    pass\n\n"
        else concatMap (emitFieldWithConstraints name consts) propertiesToEmit ++ "\n")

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
    if not (rType `elem` ["Integer", "Float", "Double"])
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
mapType "Float"   = "float"
mapType "Double"  = "float"
mapType "Boolean" = "bool"
mapType _         = "str"



