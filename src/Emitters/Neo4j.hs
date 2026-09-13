module Emitters.Neo4j where

import OntoLogic

emitCypher :: Registry -> String
emitCypher reg = 
    "// Nodes and Hierarchy\n" ++
    concatMap emitNode (concepts reg) ++
    (if null (relations reg) then "" else "// Relationships\n" ++ concatMap emitRelation (relations reg)) ++
    "// Constraints\n" ++
    concatMap emitConstraint (properties reg) ++
    (if null auditQueries then "" else "// Axiom Validations\n" ++ auditQueries)
  where
    auditQueries = concatMap (emitAuditQueries reg) (concepts reg)

emitNode :: (Name, Maybe Name) -> String
emitNode (name, parent) = 
    "MERGE (n:OntologyClass {name: '" ++ escapeCypherString name ++ "'})\n" ++
    maybe "" (\p -> "MERGE (p:OntologyClass {name: '" ++ escapeCypherString p ++ "'})\nMERGE (n)-[:SUBCLASS_OF]->(p)\n") parent

emitRelation :: Relation -> String
emitRelation rel =
    "MERGE (s:OntologyClass {name: '" ++ escapeCypherString (relDomain rel) ++ "'})\n" ++
    "MERGE (t:OntologyClass {name: '" ++ escapeCypherString (relRange rel) ++ "'})\n" ++
    "MERGE (s)-[:RELATION {name: '" ++ escapeCypherString (relName rel) ++ "'}]->(t)\n"

escapeCypherString :: String -> String
escapeCypherString [] = []
escapeCypherString ('\'':cs) = "\\'" ++ escapeCypherString cs
escapeCypherString ('\\':cs) = "\\\\" ++ escapeCypherString cs
escapeCypherString (c:cs) = c : escapeCypherString cs

emitConstraint :: Property -> String
emitConstraint p = 
    "CREATE CONSTRAINT IF NOT EXISTS FOR (n:" ++ domain p ++ ") REQUIRE n." ++ propName p ++ " IS NOT NULL;\n"

emitAuditQueries :: Registry -> (Name, Maybe Name) -> String
emitAuditQueries reg (conceptName, _) =
    let consts = getLocalConstraints conceptName (axioms reg)
    in concatMap (emitAuditQuery reg conceptName) consts

emitAuditQuery :: Registry -> Name -> (String, String, String) -> String
emitAuditQuery reg conceptName (prop, op, val) =
    let cypherOp = mapCypherOp op
        cypherVal = formatCypherValue reg prop val
    in "// Axiom validation: " ++ conceptName ++ " " ++ prop ++ " " ++ op ++ " " ++ val ++ "\n" ++
       "MATCH (n:" ++ conceptName ++ ") WHERE NOT (n." ++ prop ++ " " ++ cypherOp ++ " " ++ cypherVal ++ ") RETURN elementId(n) AS invalid_node_id;\n"

mapCypherOp :: String -> String
mapCypherOp "gt"  = ">"
mapCypherOp "gte" = ">="
mapCypherOp "lt"  = "<"
mapCypherOp "lte" = "<="
mapCypherOp "eq"  = "="
mapCypherOp op    = op

formatCypherValue :: Registry -> String -> String -> String
formatCypherValue reg prop val =
    case findProperty prop (properties reg) of
        Just p ->
            case rangeType p of
                PTBoolean -> if val == "True" then "true" else if val == "False" then "false" else val
                PTString  -> "'" ++ escapeCypherString val ++ "'"
                _         -> val
        Nothing -> val

findProperty :: String -> [Property] -> Maybe Property
findProperty name props =
    case filter (\p -> propName p == name) props of
        (p:_) -> Just p
        []    -> Nothing
