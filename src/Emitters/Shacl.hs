module Emitters.Shacl (emitShacl, emitShaclWithBase) where

import OntoLogic
import IR
import Data.List (intercalate)
import Data.Maybe (isJust)

-- | Emit W3C SHACL Shapes (Turtle format) from Registry and ModelIR
emitShacl :: Registry -> String
emitShacl reg = emitShaclWithBase (resolveBaseIri Nothing reg) reg

emitShaclWithBase :: String -> Registry -> String
emitShaclWithBase base reg =
    let modelIR = compileRegistry reg
        prefixes = emitPrefixes base (namespaces reg)
        fmt = formatIri (namespaces reg) base
        shapes = concatMap (emitNodeShape fmt) (irClasses modelIR)
    in prefixes ++ "\n" ++ shapes

emitPrefixes :: String -> [NamespaceDecl] -> String
emitPrefixes base customNs =
    "@prefix sh: <http://www.w3.org/ns/shacl#> .\n" ++
    "@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .\n" ++
    "@prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> .\n" ++
    "@prefix owl: <http://www.w3.org/2002/07/owl#> .\n" ++
    "@prefix xsd: <http://www.w3.org/2001/XMLSchema#> .\n" ++
    "@prefix ont: <" ++ base ++ "#> .\n" ++
    concatMap emitCustomPrefix customNs
  where
    -- Only namespaces that declared a URI. "prefix#" is a relative IRI, and nothing
    -- refers to such a prefix any more: formatIri writes those names out absolutely.
    emitCustomPrefix ns = case nsUri ns of
        Just u  -> "@prefix " ++ nsPrefix ns ++ ": <" ++ u ++ "> .\n"
        Nothing -> ""

emitNodeShape :: (Name -> String) -> CompiledClass -> String
emitNodeShape fmt cls =
    let cName = compClassName cls
        shapeIri = "ont:" ++ sanitizeIdent cName ++ "Shape"
        targetIri = fmt cName
        props = compProperties cls
        propShapes = map (emitPropertyShape fmt) props
        propBlock = if null propShapes
                    then "    sh:targetClass " ++ targetIri ++ " .\n\n"
                    else "    sh:targetClass " ++ targetIri ++ " ;\n" ++
                         intercalate " ;\n" propShapes ++ " .\n\n"
    in shapeIri ++ "\n" ++
       "    a sh:NodeShape ;\n" ++
       propBlock

emitPropertyShape :: (Name -> String) -> CompiledProperty -> String
emitPropertyShape fmt p =
    let pName = compPropName p
        pType = compPropType p
        constraints = compConstraints p
        pathLine = "        sh:path " ++ fmt pName ++ " ;"
        typeLine = case pType of
                     PTCustom c -> "        sh:class " ++ fmt c ++ " ;"
                     _          -> "        sh:datatype " ++ shaclDatatype pType ++ " ;"
        constraintLines = mapConstraintToShacl pType constraints
        allLines = pathLine : typeLine : map ("        " ++) constraintLines
        body = intercalate "\n" (init allLines) ++ "\n" ++ (stripTrailingSemicolon (last allLines))
    in "    sh:property [\n" ++ body ++ "\n    ]"

-- | A Turtle term for a declared name, resolving to the same IRI as 'resolveIri'
--   (and so as the OWL output). A declared prefix keeps its readable prefixed form,
--   which Turtle expands identically. An undeclared prefix used to be written as-is
--   with no @prefix line for it, which is not Turtle at all; it is now written out
--   as an absolute IRI.
formatIri :: [NamespaceDecl] -> String -> Name -> String
formatIri nss base name =
    case break (== ':') name of
        (pfx, ':':_) | isJust (namespaceUri pfx nss) -> name
                     | otherwise -> "<" ++ resolveIri nss base name ++ ">"
        _ -> "ont:" ++ name

shaclDatatype :: PropertyType -> String
shaclDatatype PTInteger = "xsd:integer"
shaclDatatype PTFloat   = "xsd:float"
shaclDatatype PTDouble  = "xsd:double"
shaclDatatype PTBoolean = "xsd:boolean"
shaclDatatype PTString  = "xsd:string"
shaclDatatype (PTCustom c) = "ont:" ++ c

mapConstraintToShacl :: PropertyType -> [BoundConstraint] -> [String]
mapConstraintToShacl pt constraints
    | pt `notElem` [PTInteger, PTFloat, PTDouble] = []
    | otherwise = concatMap mapConstraint constraints
  where
    mapConstraint (BoundConstraint OpGt val)  = ["sh:minExclusive " ++ valueToString val ++ " ;"]
    mapConstraint (BoundConstraint OpGte val) = ["sh:minInclusive " ++ valueToString val ++ " ;"]
    mapConstraint (BoundConstraint OpLt val)  = ["sh:maxExclusive " ++ valueToString val ++ " ;"]
    mapConstraint (BoundConstraint OpLte val) = ["sh:maxInclusive " ++ valueToString val ++ " ;"]
    mapConstraint (BoundConstraint OpEq val)  = ["sh:hasValue " ++ valueToString val ++ " ;"]
    mapConstraint _                           = []

stripTrailingSemicolon :: String -> String
stripTrailingSemicolon s =
    let rev = reverse s
        dropped = dropWhile (\c -> c == ' ' || c == ';') rev
    in reverse dropped
