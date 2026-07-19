module Linter where

import qualified Data.Map as Map
import qualified Data.Set as Set
import OntoLogic
import Text.Read (readMaybe)

lintRegistry :: Registry -> [String]
lintRegistry reg = 
    checkCircularInheritance (Map.fromList $ concepts reg) ++ checkContradictoryAxioms (axioms reg)

checkCircularInheritance :: Map.Map Name (Maybe Name) -> [String]
checkCircularInheritance conceptMap = 
    concatMap (findCycle [] Set.empty) (Map.keys conceptMap)
  where
    findCycle path visited node
      | node `elem` path = ["Circular inheritance: " ++ show (node : path)]
      | Set.member node visited = []
      | otherwise = case Map.lookup node conceptMap of
          Nothing -> [] -- Node not found in map
          Just Nothing -> [] -- No parent
          Just (Just parent) -> findCycle (node : path) (Set.insert node visited) parent

checkContradictoryAxioms :: [FOL] -> [String]
checkContradictoryAxioms axs = concatMap checkAxiomContradiction axs

-- Recursively check an FOL term for contradictions
checkAxiomContradiction :: FOL -> [String]
checkAxiomContradiction ax =
    let subFormulas = getSubFormulas ax
    in concatMap (checkFormulaContradiction . getConjuncts) subFormulas

-- Flatten any nested logical ANDs
getConjuncts :: FOL -> [FOL]
getConjuncts (And p1 p2) = getConjuncts p1 ++ getConjuncts p2
getConjuncts p = [p]

-- Find logical subformulas where conjuncts are grouped
getSubFormulas :: FOL -> [FOL]
getSubFormulas f = f : case f of
    And p1 p2 -> getSubFormulas p1 ++ getSubFormulas p2
    Or p1 p2 -> getSubFormulas p1 ++ getSubFormulas p2
    Not p -> getSubFormulas p
    Implies p1 p2 -> getSubFormulas p1 ++ getSubFormulas p2
    Iff p1 p2 -> getSubFormulas p1 ++ getSubFormulas p2
    ForAll _ p -> getSubFormulas p
    Exists _ p -> getSubFormulas p
    _ -> []

checkFormulaContradiction :: [FOL] -> [String]
checkFormulaContradiction conjuncts =
    checkPropositionalContradiction conjuncts ++ checkRangeContradiction conjuncts

checkPropositionalContradiction :: [FOL] -> [String]
checkPropositionalContradiction conjuncts =
    [ "Axiom contradiction: " ++ show p ++ " and its negation both exist."
    | p <- conjuncts, Not p `elem` conjuncts
    ]

checkRangeContradiction :: [FOL] -> [String]
checkRangeContradiction conjuncts =
    let preds = [ (op, prop, val) | Predicate op [Var prop, Constant val] <- conjuncts ]
        grouped = Map.fromListWith (++) [ (prop, [(op, val)]) | (op, prop, val) <- preds ]
    in concatMap checkPropConstraints (Map.toList grouped)

checkPropConstraints :: (String, [(String, String)]) -> [String]
checkPropConstraints (prop, cs) =
    concat [ checkPair c1 c2 | c1 <- cs, c2 <- cs ]
  where
    checkPair (op1, val1) (op2, val2) =
      case (readMaybe val1 :: Maybe Double, readMaybe val2 :: Maybe Double) of
        (Just v1, Just v2) ->
          case (op1, op2) of
            ("eq", "eq") | v1 /= v2 -> ["Property contradiction on " ++ prop ++ ": eq " ++ val1 ++ " and eq " ++ val2]
            ("eq", "lt") | v1 >= v2 -> ["Property contradiction on " ++ prop ++ ": eq " ++ val1 ++ " and lt " ++ val2]
            ("eq", "lte") | v1 > v2 -> ["Property contradiction on " ++ prop ++ ": eq " ++ val1 ++ " and lte " ++ val2]
            ("eq", "gt") | v1 <= v2 -> ["Property contradiction on " ++ prop ++ ": eq " ++ val1 ++ " and gt " ++ val2]
            ("eq", "gte") | v1 < v2 -> ["Property contradiction on " ++ prop ++ ": eq " ++ val1 ++ " and gte " ++ val2]
            ("gt", "lt") | v1 >= v2 -> ["Property contradiction on " ++ prop ++ ": gt " ++ val1 ++ " and lt " ++ val2]
            ("gte", "lt") | v1 >= v2 -> ["Property contradiction on " ++ prop ++ ": gte " ++ val1 ++ " and lt " ++ val2]
            ("gt", "lte") | v1 >= v2 -> ["Property contradiction on " ++ prop ++ ": gt " ++ val1 ++ " and lte " ++ val2]
            ("gte", "lte") | v1 > v2 -> ["Property contradiction on " ++ prop ++ ": gte " ++ val1 ++ " and lte " ++ val2]
            _ -> []
        _ -> []

