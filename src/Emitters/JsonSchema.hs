module Emitters.JsonSchema (emitJsonSchema) where

import OntoLogic
import IR
import Data.List (intercalate)

-- | Emit a W3C / IETF JSON Schema (Draft 2020-12) representation of the ModelIR
emitJsonSchema :: Registry -> String
emitJsonSchema reg =
    let modelIR = compileRegistry reg
        classes = irClasses modelIR
        defs = intercalate ",\n" (map emitClassSchema classes)
    in "{\n" ++
       "  \"$schema\": \"https://json-schema.org/draft/2020-12/schema\",\n" ++
       "  \"$id\": \"https://ontologic.dev/schemas/ontology.json\",\n" ++
       "  \"title\": \"OntoLogic Compiled Schema\",\n" ++
       "  \"type\": \"object\",\n" ++
       "  \"$defs\": {\n" ++
       defs ++ "\n" ++
       "  }\n" ++
       "}\n"

emitClassSchema :: CompiledClass -> String
emitClassSchema cls =
    let cName = sanitizeIdent (compClassName cls)
        props = compProperties cls
        directProps = filter (not . compIsInherited) props
        parent = compParentClass cls
    in case parent of
        Nothing ->
            "    \"" ++ cName ++ "\": {\n" ++
            "      \"type\": \"object\",\n" ++
            "      \"title\": \"" ++ compClassName cls ++ "\",\n" ++
            "      \"properties\": {\n" ++
            emitProperties directProps ++ "\n" ++
            "      }\n" ++
            "    }"
        Just pName ->
            let overriddenProps = filter compIsInherited props
                allClassProps = if null overriddenProps then directProps else directProps ++ overriddenProps
            in "    \"" ++ cName ++ "\": {\n" ++
               "      \"title\": \"" ++ compClassName cls ++ "\",\n" ++
               "      \"allOf\": [\n" ++
               "        { \"$ref\": \"#/$defs/" ++ sanitizeIdent pName ++ "\" },\n" ++
               "        {\n" ++
               "          \"type\": \"object\",\n" ++
               "          \"properties\": {\n" ++
               emitProperties allClassProps ++ "\n" ++
               "          }\n" ++
               "        }\n" ++
               "      ]\n" ++
               "    }"

emitProperties :: [CompiledProperty] -> String
emitProperties [] = ""
emitProperties ps =
    let propEntries = map emitSingleProperty ps
    in intercalate ",\n" propEntries

emitSingleProperty :: CompiledProperty -> String
emitSingleProperty p =
    let pName = sanitizeIdent (compPropName p)
        pType = compPropType p
        constraints = compConstraints p
        fields = propertyTypeFields pType constraints
    in "        \"" ++ pName ++ "\": {\n" ++
       intercalate ",\n" (map ("          " ++) fields) ++ "\n" ++
       "        }"

propertyTypeFields :: PropertyType -> [BoundConstraint] -> [String]
propertyTypeFields (PTCustom c) _ =
    [ "\"$ref\": \"#/$defs/" ++ sanitizeIdent c ++ "\"" ]
propertyTypeFields pt constraints =
    let typeField = "\"type\": \"" ++ jsonTypeName pt ++ "\""
        constraintFields = mapConstraintToJsonSchema pt constraints
    in typeField : constraintFields

jsonTypeName :: PropertyType -> String
jsonTypeName PTInteger = "integer"
jsonTypeName PTFloat   = "number"
jsonTypeName PTDouble  = "number"
jsonTypeName PTBoolean = "boolean"
jsonTypeName PTString  = "string"
jsonTypeName (PTCustom _) = "object"

mapConstraintToJsonSchema :: PropertyType -> [BoundConstraint] -> [String]
mapConstraintToJsonSchema pt constraints
    | pt `notElem` [PTInteger, PTFloat, PTDouble] = []
    | otherwise = concatMap mapConstraint constraints
  where
    mapConstraint (BoundConstraint OpGt val)  = ["\"exclusiveMinimum\": " ++ valueToString val]
    mapConstraint (BoundConstraint OpGte val) = ["\"minimum\": " ++ valueToString val]
    mapConstraint (BoundConstraint OpLt val)  = ["\"exclusiveMaximum\": " ++ valueToString val]
    mapConstraint (BoundConstraint OpLte val) = ["\"maximum\": " ++ valueToString val]
    mapConstraint (BoundConstraint OpEq val)  = ["\"const\": " ++ valueToString val]
    mapConstraint _                           = []
