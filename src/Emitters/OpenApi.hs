module Emitters.OpenApi (emitOpenApi) where

import OntoLogic
import IR


-- | Emit OpenAPI 3.1 Components & Schemas in YAML format from ModelIR
emitOpenApi :: Registry -> String
emitOpenApi reg =
    let modelIR = compileRegistry reg
        classes = irClasses modelIR
        schemas = concatMap emitOpenApiSchema classes
    in "openapi: 3.1.0\n" ++
       "info:\n" ++
       "  title: OntoLogic Compiled API Specification\n" ++
       "  version: 1.0.0\n" ++
       "components:\n" ++
       "  schemas:\n" ++
       schemas

emitOpenApiSchema :: CompiledClass -> String
emitOpenApiSchema cls =
    let cName = sanitizeIdent (compClassName cls)
        parent = compParentClass cls
        directProps = filter (not . compIsInherited) (compProperties cls)
    in case parent of
        Nothing ->
            "    " ++ cName ++ ":\n" ++
            "      type: object\n" ++
            "      title: " ++ compClassName cls ++ "\n" ++
            propsBlock "      " directProps
        Just pName ->
            let overriddenProps = filter compIsInherited (compProperties cls)
                allProps = if null overriddenProps then directProps else directProps ++ overriddenProps
            in "    " ++ cName ++ ":\n" ++
               "      title: " ++ compClassName cls ++ "\n" ++
               "      allOf:\n" ++
               "        - $ref: '#/components/schemas/" ++ sanitizeIdent pName ++ "'\n" ++
               "        - type: object\n" ++
               propsBlock "          " allProps

-- | A bare `properties:` key parses as null, which is not a valid schema; a concept
--   with no fields needs an explicit empty mapping.
propsBlock :: String -> [CompiledProperty] -> String
propsBlock indent ps
    | null ps   = indent ++ "properties: {}\n"
    | otherwise = indent ++ "properties:\n" ++ concatMap emitOpenApiField ps

emitOpenApiField :: CompiledProperty -> String
emitOpenApiField p =
    let fName = sanitizeIdent (compPropName p)
        pType = compPropType p
        constraints = compConstraints p
    in case pType of
        PTCustom c ->
            "        " ++ fName ++ ":\n" ++
            "          $ref: '#/components/schemas/" ++ sanitizeIdent c ++ "'\n"
        _ ->
            "        " ++ fName ++ ":\n" ++
            "          type: " ++ openApiTypeName pType ++ "\n" ++
            concatMap emitOpenApiConstraint constraints

openApiTypeName :: PropertyType -> String
openApiTypeName PTInteger = "integer"
openApiTypeName PTFloat   = "number"
openApiTypeName PTDouble  = "number"
openApiTypeName PTBoolean = "boolean"
openApiTypeName PTString  = "string"
openApiTypeName (PTCustom _) = "object"

emitOpenApiConstraint :: BoundConstraint -> String
emitOpenApiConstraint (BoundConstraint OpGt val)  = "          exclusiveMinimum: " ++ valueToString val ++ "\n"
emitOpenApiConstraint (BoundConstraint OpGte val) = "          minimum: " ++ valueToString val ++ "\n"
emitOpenApiConstraint (BoundConstraint OpLt val)  = "          exclusiveMaximum: " ++ valueToString val ++ "\n"
emitOpenApiConstraint (BoundConstraint OpLte val) = "          maximum: " ++ valueToString val ++ "\n"
emitOpenApiConstraint (BoundConstraint OpEq val)  = "          const: " ++ valueToString val ++ "\n"
emitOpenApiConstraint _                           = ""
