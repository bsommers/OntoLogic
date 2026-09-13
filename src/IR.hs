{-# LANGUAGE DeriveGeneric #-}
module IR where

import GHC.Generics
import Data.Graph (graphFromEdges, topSort)
import qualified Data.Map as Map
import qualified Data.Set as Set
import OntoLogic

-- | Compiled representation of a single property attached to a class
data CompiledProperty = CompiledProperty
    { compPropName    :: Name
    , compPropType    :: PropertyType
    , compConstraints :: [BoundConstraint]
    , compIsInherited :: Bool
    , compOriginClass :: Name
    } deriving (Show, Eq, Generic)

-- | Compiled representation of a class and its resolved properties
data CompiledClass = CompiledClass
    { compClassName   :: Name
    , compParentClass :: Maybe Name
    , compProperties  :: [CompiledProperty]
    } deriving (Show, Eq, Generic)

-- | Intermediate Representation for the entire ontology model
data ModelIR = ModelIR
    { irClasses        :: [CompiledClass]  -- Topologically sorted (base classes first)
    , irUnmappedAxioms :: [FOL]            -- Complex, relational, or conditional axioms
    } deriving (Show, Eq, Generic)

-- | Compile a parsed Registry into the typed ModelIR
compileRegistry :: Registry -> ModelIR
compileRegistry reg =
    let sortedConcepts = topologicalSortConcepts (concepts reg)
        classes = map (compileClass (concepts reg) (axioms reg) (properties reg)) sortedConcepts
        unmapped = filter (isUnmappedAxiom (concepts reg)) (axioms reg)
    in ModelIR
        { irClasses = classes
        , irUnmappedAxioms = unmapped
        }

-- | Topologically sort concepts so parents precede children
topologicalSortConcepts :: [(Name, Maybe Name)] -> [(Name, Maybe Name)]
topologicalSortConcepts conceptList =
    let edges = [ (c, fst c, maybe [] (\p -> [p]) (snd c)) | c <- conceptList ]
        (graph, nodeFromVertex, _) = graphFromEdges edges
        sortedVertices = reverse (topSort graph)
    in map (\v -> let (c, _, _) = nodeFromVertex v in c) sortedVertices

-- | Compile a single concept into its CompiledClass representation
compileClass :: [(Name, Maybe Name)] -> [FOL] -> [Property] -> (Name, Maybe Name) -> CompiledClass
compileClass conceptsList axs allProps (name, parent) =
    let rawConstraints = getLocalConstraints name axs
        boundConstraintsMap = groupConstraints rawConstraints

        -- Preserves original definition order from allProps
        resolvedProps = concatMap (resolveProperty name conceptsList boundConstraintsMap) allProps
    in CompiledClass
        { compClassName = name
        , compParentClass = parent
        , compProperties = resolvedProps
        }

resolveProperty :: Name -> [(Name, Maybe Name)] -> Map.Map Name [BoundConstraint] -> Property -> [CompiledProperty]
resolveProperty name conceptsList boundConstraintsMap p
    -- Direct property belonging to this concept
    | domain p == name =
        [ CompiledProperty
            { compPropName = propName p
            , compPropType = rangeType p
            , compConstraints = Map.findWithDefault [] (propName p) boundConstraintsMap
            , compIsInherited = False
            , compOriginClass = domain p
            }
        ]
    -- Inherited property specialized with subclass constraints
    | isInherited name p conceptsList && Map.member (propName p) boundConstraintsMap && rangeType p `elem` [PTInteger, PTFloat, PTDouble] =
        [ CompiledProperty
            { compPropName = propName p
            , compPropType = rangeType p
            , compConstraints = Map.findWithDefault [] (propName p) boundConstraintsMap
            , compIsInherited = True
            , compOriginClass = domain p
            }
        ]
    | otherwise = []

-- | Group raw (prop, op, val) string triples into typed BoundConstraint records preserving order
groupConstraints :: [(Name, String, String)] -> Map.Map Name [BoundConstraint]
groupConstraints consts =
    Map.fromListWith (\new old -> old ++ new)
        [ (prop, [BoundConstraint op val])
        | (prop, opStr, valStr) <- consts
        , Just op <- [parseCompOp opStr]
        , let val = parseValue valStr
        , isNumericValue val
        ]

-- | Identify whether an axiom contains complex/conditional/relational logic unmapped to simple field bounds
isUnmappedAxiom :: [(Name, Maybe Name)] -> FOL -> Bool
isUnmappedAxiom conceptsList ax =
    case ax of
        ForAll var (Implies cond body) ->
            not (isSimpleConceptMembership var conceptsList cond && isSimpleFieldPredicate body)
        _ -> True
  where
    knownConceptNames = Set.fromList (map fst conceptsList)

    isSimpleConceptMembership var _ (Predicate cName [Var v]) =
        v == var && Set.member cName knownConceptNames
    isSimpleConceptMembership _ _ _ = False

    isSimpleFieldPredicate (Predicate _ [Var _, Constant _]) = True
    isSimpleFieldPredicate (And p1 p2) = isSimpleFieldPredicate p1 && isSimpleFieldPredicate p2
    isSimpleFieldPredicate _ = False
