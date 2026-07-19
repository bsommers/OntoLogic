{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}
module OntoLogic where

import GHC.Generics
import Data.Hashable
import qualified Data.Map as Map

type Name = String

data FOL = Predicate Name [Term]
         | And FOL FOL
         | Or FOL FOL
         | Not FOL
         | Implies FOL FOL
         | Iff FOL FOL
         | ForAll Name FOL
         | Exists Name FOL
         deriving (Show, Eq, Generic)

data Term = Var Name | Constant String deriving (Show, Eq, Generic)

instance Hashable FOL
instance Hashable Term

data Registry = Registry 
    { concepts   :: [(Name, Maybe Name)] -- Simplified for Parsing, normally Map
    , axioms     :: [FOL]
    , properties :: [Property]
    } deriving (Show, Generic)

-- Helper to convert list to map if needed later
-- conceptsMap :: Registry -> Map.Map Name Name
-- conceptsMap r = Map.fromList (concepts r)

data Property = Property 
    { propName  :: Name
    , domain    :: Name
    , rangeType :: String 
    } deriving (Show, Generic)

getLocalConstraints :: Name -> [FOL] -> [(Name, String, String)]
getLocalConstraints conceptName axiomsList = concatMap extract axiomsList
  where
    extract (ForAll _ body) = extract body
    extract (Implies cond body) = 
        if matchesConcept cond 
        then extractSimplePredicates body
        else []
    extract _ = []

    matchesConcept (Predicate name [Var _]) = name == conceptName
    matchesConcept (And p1 p2) = matchesConcept p1 || matchesConcept p2
    matchesConcept _ = False

    extractSimplePredicates (Predicate op [Var prop, Constant val]) = [(prop, op, val)]
    extractSimplePredicates (And p1 p2) = extractSimplePredicates p1 ++ extractSimplePredicates p2
    extractSimplePredicates _ = []

isInherited :: Name -> Property -> [(Name, Maybe Name)] -> Bool
isInherited name p conceptsList =
    domain p `elem` getAncestors name conceptsList

getAncestors :: Name -> [(Name, Maybe Name)] -> [Name]
getAncestors name conceptsList =
    case lookup name conceptsList of
        Nothing -> []
        Just Nothing -> []
        Just (Just parent) -> parent : getAncestors parent conceptsList


