module Emitters.TypeScript (emitTypeScript) where

import OntoLogic
import IR


-- | Emit TypeScript interfaces and Zod runtime validation schemas from ModelIR
emitTypeScript :: Registry -> String
emitTypeScript reg =
    let modelIR = compileRegistry reg
        classes = irClasses modelIR
    in "import { z } from \"zod\";\n\n" ++
       concatMap emitTypeScriptClass classes

emitTypeScriptClass :: CompiledClass -> String
emitTypeScriptClass cls =
    let cName = sanitizeIdent (compClassName cls)
        parent = compParentClass cls
        directProps = filter (not . compIsInherited) (compProperties cls)
        
        schemaDef = case parent of
            Nothing ->
                "export const " ++ cName ++ "Schema = z.object({\n" ++
                concatMap emitZodField directProps ++
                "});\n\n"
            Just pName ->
                "export const " ++ cName ++ "Schema = " ++ sanitizeIdent pName ++ "Schema.extend({\n" ++
                concatMap emitZodField directProps ++
                "});\n\n"

        typeAlias = "export type " ++ cName ++ " = z.infer<typeof " ++ cName ++ "Schema>;\n\n"
    in schemaDef ++ typeAlias

emitZodField :: CompiledProperty -> String
emitZodField p =
    let fName = sanitizeIdent (compPropName p)
        zType = mapZodType (compPropType p) (compConstraints p)
    in "  " ++ fName ++ ": " ++ zType ++ ",\n"

mapZodType :: PropertyType -> [BoundConstraint] -> String
mapZodType (PTCustom c) _ = "z.lazy(() => " ++ sanitizeIdent c ++ "Schema)"
mapZodType PTString _     = "z.string()"
mapZodType PTBoolean _    = "z.boolean()"
mapZodType PTInteger constraints =
    let base = "z.number().int()"
        bounds = concatMap mapNumericBound constraints
    in base ++ bounds
mapZodType PTFloat constraints =
    let base = "z.number()"
        bounds = concatMap mapNumericBound constraints
    in base ++ bounds
mapZodType PTDouble constraints =
    let base = "z.number()"
        bounds = concatMap mapNumericBound constraints
    in base ++ bounds

mapNumericBound :: BoundConstraint -> String
mapNumericBound (BoundConstraint OpGt val)  = ".gt(" ++ valueToString val ++ ")"
mapNumericBound (BoundConstraint OpGte val) = ".gte(" ++ valueToString val ++ ")"
mapNumericBound (BoundConstraint OpLt val)  = ".lt(" ++ valueToString val ++ ")"
mapNumericBound (BoundConstraint OpLte val) = ".lte(" ++ valueToString val ++ ")"
mapNumericBound (BoundConstraint OpEq val)  = ".refine((val) => val === " ++ valueToString val ++ ", { message: \"Must equal " ++ valueToString val ++ "\" })"
mapNumericBound _                           = ""
