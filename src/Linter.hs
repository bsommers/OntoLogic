module Linter where

import qualified Data.Map as Map
import qualified Data.Set as Set
import OntoLogic
import Text.Read (readMaybe)

lintRegistry :: Registry -> [String]
lintRegistry reg = 
    checkSymbolIntegrity reg ++
    checkCircularInheritance (Map.fromList $ concepts reg) ++ 
    checkContradictoryAxioms (axioms reg) ++
    checkGlobalPropertyContradictions reg

checkSymbolIntegrity :: Registry -> [String]
checkSymbolIntegrity reg =
    checkDuplicateConcepts (concepts reg) ++
    checkDuplicateProperties (properties reg) ++
    checkDuplicateRelations (relations reg) ++
    checkDuplicateNamespaces (namespaces reg) ++
    checkUndeclaredParents (concepts reg) ++
    checkUndeclaredDomains (concepts reg) (properties reg) ++
    checkUndeclaredRelationEndpoints (concepts reg) (relations reg)

checkDuplicateNamespaces :: [NamespaceDecl] -> [String]
checkDuplicateNamespaces nsList =
    [ "Duplicate namespace prefix declaration: " ++ p
    | (p, count) <- countOccurrences (map nsPrefix nsList)
    , count > 1
    ]

checkDuplicateConcepts :: [(Name, Maybe Name)] -> [String]
checkDuplicateConcepts cList =
    [ "Duplicate concept definition: " ++ name
    | (name, count) <- countOccurrences (map fst cList)
    , count > 1
    ]

checkDuplicateProperties :: [Property] -> [String]
checkDuplicateProperties pList =
    [ "Duplicate property definition: " ++ p ++ " on concept " ++ d
    | ((p, d), count) <- countOccurrences [ (propName prop, domain prop) | prop <- pList ]
    , count > 1
    ]

checkDuplicateRelations :: [Relation] -> [String]
checkDuplicateRelations rList =
    [ "Duplicate relation definition: " ++ r ++ " from " ++ d ++ " to " ++ rng
    | ((r, d, rng), count) <- countOccurrences [ (relName rel, relDomain rel, relRange rel) | rel <- rList ]
    , count > 1
    ]

checkUndeclaredParents :: [(Name, Maybe Name)] -> [String]
checkUndeclaredParents cList =
    let knownConcepts = Set.fromList (map fst cList)
    in [ "Undeclared parent concept: " ++ parent ++ " referenced by " ++ name
       | (name, Just parent) <- cList
       , not (Set.member parent knownConcepts)
       ]

checkUndeclaredDomains :: [(Name, Maybe Name)] -> [Property] -> [String]
checkUndeclaredDomains cList pList =
    let knownConcepts = Set.fromList (map fst cList)
    in [ "Undeclared domain concept: " ++ domain p ++ " in property " ++ propName p
       | p <- pList
       , not (Set.member (domain p) knownConcepts)
       ]

checkUndeclaredRelationEndpoints :: [(Name, Maybe Name)] -> [Relation] -> [String]
checkUndeclaredRelationEndpoints cList rList =
    let knownConcepts = Set.fromList (map fst cList)
    in concat
        [ [ "Undeclared domain concept: " ++ relDomain r ++ " in relation " ++ relName r
          | not (Set.member (relDomain r) knownConcepts)
          ] ++
          [ "Undeclared range concept: " ++ relRange r ++ " in relation " ++ relName r
          | not (Set.member (relRange r) knownConcepts)
          ]
        | r <- rList
        ]

countOccurrences :: Ord a => [a] -> [(a, Int)]
countOccurrences xs = Map.toList (Map.fromListWith (+) [ (x, 1) | x <- xs ])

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
    [ "Property contradiction on " ++ prop ++ ": " ++ op1 ++ " " ++ val1 ++ " and " ++ op2 ++ " " ++ val2
    | (op1, val1) <- cs
    , (op2, val2) <- cs
    , evalPairContradiction (op1, val1) (op2, val2)
    ]

-- | Shared pairwise contradiction evaluation between two comparison constraints
evalPairContradiction :: (String, String) -> (String, String) -> Bool
evalPairContradiction (op1, val1) (op2, val2) =
    case (readMaybe val1 :: Maybe Double, readMaybe val2 :: Maybe Double) of
        (Just v1, Just v2) ->
            case (op1, op2) of
                ("eq", "eq")   -> v1 /= v2
                ("eq", "lt")   -> v1 >= v2
                ("eq", "lte")  -> v1 > v2
                ("eq", "gt")   -> v1 <= v2
                ("eq", "gte")  -> v1 < v2
                ("gt", "lt")   -> v1 >= v2
                ("gte", "lt")  -> v1 >= v2
                ("gt", "lte")  -> v1 >= v2
                ("gte", "lte") -> v1 > v2
                _              -> False
        _ -> False

checkGlobalPropertyContradictions :: Registry -> [String]
checkGlobalPropertyContradictions reg =
    concatMap (checkConceptAxioms reg) (map fst (concepts reg))

-- | Contradictions between a concept's own bounds and the bounds it has or inherits.
checkConceptAxioms :: Registry -> Name -> [String]
checkConceptAxioms reg conceptName =
    let local = getLocalConstraints conceptName (axioms reg)
        allC  = getInheritedConstraints conceptName (concepts reg) (axioms reg)
    in nubOrd
        [ "Cross-axiom contradiction on " ++ conceptName ++ "." ++ p1 ++ ": " ++ o1 ++ " " ++ v1 ++ " and " ++ o2 ++ " " ++ v2
        | (p1, o1, v1) <- local
        , (p2, o2, v2) <- allC
        , p1 == p2
        , evalPairContradiction (o1, v1) (o2, v2) || evalPairContradiction (o2, v2) (o1, v1)
        ]
  where
    nubOrd = Set.toList . Set.fromList
