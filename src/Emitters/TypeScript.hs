module Emitters.TypeScript (emitTypeScript) where

import Data.Maybe (fromMaybe)
import OntoLogic
import IR
import IR.InstanceCheck

-- | Emit TypeScript interfaces and Zod runtime validation schemas from ModelIR
emitTypeScript :: Registry -> String
emitTypeScript reg =
    let modelIR = compileRegistry reg
        classes = irClasses modelIR
        refs = [ (compClassName c, [ t | p <- compProperties c, PTCustom t <- [compPropType p] ])
               | c <- classes ]
        -- True when a field in `from` pointing at `to` closes a reference cycle, so the
        -- schema's inferred type would depend on itself.
        isCyclic from to = from `elem` reachableFrom refs to
        plan = planAxioms reg
        -- A class's checks plus every ancestor's, base class first.
        lineage c = reverse (c : getAncestors c (concepts reg))
        checksOf c = concatMap (checksForClass plan) (lineage c)
    in "import { z } from \"zod\";\n\n" ++
       concatMap (\c -> emitTypeScriptClass isCyclic checksOf c) classes ++
       notEnforcedComment "//" (planNotEnforced plan)

-- | Every class reachable from the given one by custom-typed properties, itself included.
reachableFrom :: [(Name, [Name])] -> Name -> [Name]
reachableFrom refs = go []
  where
    go seen n
        | n `elem` seen = seen
        | otherwise     = foldl go (n : seen) (fromMaybe [] (lookup n refs))

-- | A class whose lineage carries axiom checks gets two schemas: XObjectSchema
--   (a plain z.object that subclasses can .extend) and XSchema, which refines it
--   with every check of X and its ancestors. Other classes keep a single XSchema.
emitTypeScriptClass :: (Name -> Name -> Bool) -> (Name -> [InstanceCheck]) -> CompiledClass -> String
emitTypeScriptClass isCyclic checksOf cls =
    let cName = sanitizeIdent (compClassName cls)
        -- Direct properties plus inherited ones the subclass re-bounds: .extend() has to
        -- re-state an inherited property for the narrower bound to reach the schema.
        props = compProperties cls
        fields = concatMap (emitZodField (isCyclic (compClassName cls))) props
        checks = checksOf (compClassName cls)
        objectName n = sanitizeIdent n ++ (if null (checksOf n) then "Schema" else "ObjectSchema")
        objectExpr = case compParentClass cls of
            Nothing    -> "z.object({\n" ++ fields ++ "})"
            Just pName -> objectName pName ++ ".extend({\n" ++ fields ++ "})"
        schemaDef
            | null checks =
                "export const " ++ cName ++ "Schema = " ++ objectExpr ++ ";\n\n"
            | otherwise =
                "export const " ++ cName ++ "ObjectSchema = " ++ objectExpr ++ ";\n\n" ++
                "export const " ++ cName ++ "Schema = " ++ cName ++ "ObjectSchema" ++
                concatMap emitTsCheck checks ++ ";\n\n"
        typeAlias = "export type " ++ cName ++ " = z.infer<typeof " ++ cName ++ "Schema>;\n\n"
    in schemaDef ++ typeAlias

emitTsCheck :: InstanceCheck -> String
emitTsCheck chk =
    "\n" ++ concatMap (\l -> "  // " ++ l ++ "\n") (sourceLines chk) ++
    "  .refine((data) => " ++ emitTsCheckExpr (checkExpr chk) ++
    ", { message: \"axiom " ++ checkName chk ++ " violated: " ++ escapeJson (checkSource chk) ++ "\" })"
  where
    sourceLines c = case lines (filter (/= '\r') (checkSource c)) of
        (l : ls) -> (checkName c ++ ": " ++ l) : map ("  " ++) ls
        []       -> [checkName c]

emitTsCheckExpr :: CheckExpr -> String
emitTsCheckExpr = foldCheck CheckAlg
    { algTrue    = "true"
    , algFalse   = "false"
    , algPresent = \f -> "(" ++ tsField f ++ " !== undefined)"
    , algBool    = \f -> "(" ++ tsField f ++ " === true)"
    , algCompare = \op a b -> "(" ++ tsOperand a ++ " " ++ tsOp op ++ " " ++ tsOperand b ++ ")"
    , algAnd     = \a b -> "(" ++ a ++ " && " ++ b ++ ")"
    , algOr      = \a b -> "(" ++ a ++ " || " ++ b ++ ")"
    , algNot     = \a -> "!" ++ a
    , algImplies = \a b -> "(!" ++ a ++ " || " ++ b ++ ")"
    , algIff     = \a b -> "(" ++ a ++ " === " ++ b ++ ")"
    }
  where
    tsField f = "data." ++ sanitizeIdent (fieldName f)
    tsOp op = case op of
        OpEq  -> "==="
        OpNe  -> "!=="
        OpGt  -> ">"
        OpGte -> ">="
        OpLt  -> "<"
        OpLte -> "<="
    tsOperand (OField f) = tsField f
    tsOperand (OLit l) = case l of
        LitString str -> "\"" ++ escapeJson str ++ "\""
        LitBool b     -> if b then "true" else "false"
        _             -> fromMaybe "undefined" (literalText l)

emitZodField :: (Name -> Bool) -> CompiledProperty -> String
emitZodField cyclic p =
    let fName = sanitizeIdent (compPropName p)
        baseZType = mapZodType cyclic (compPropType p) (compConstraints p)
        cardZType = case compCardinality p of
            CardZeroOrOne  -> baseZType ++ ".optional()"
            CardZeroOrMore -> "z.array(" ++ baseZType ++ ")"
            CardOneOrMore  -> "z.array(" ++ baseZType ++ ").nonempty()"
            _              -> baseZType
        defZType = case compDefaultValue p of
            Just d  -> cardZType ++ ".default(" ++ formatTsDefault (compPropType p) d ++ ")"
            Nothing -> cardZType
    in "  " ++ fName ++ ": " ++ defZType ++ ",\n"

formatTsDefault :: PropertyType -> String -> String
formatTsDefault PTString s = show s
formatTsDefault PTBoolean "True" = "true"
formatTsDefault PTBoolean "true" = "true"
formatTsDefault PTBoolean "False" = "false"
formatTsDefault PTBoolean "false" = "false"
formatTsDefault _ val = val

mapZodType :: (Name -> Bool) -> PropertyType -> [BoundConstraint] -> String
mapZodType cyclic (PTCustom c) _
    -- Annotating the thunk's return type breaks the self-referential inference that
    -- tsc rejects with TS7022/TS7024; non-cyclic references keep their precise type.
    | cyclic c  = "z.lazy((): z.ZodTypeAny => " ++ sanitizeIdent c ++ "Schema)"
    | otherwise = "z.lazy(() => " ++ sanitizeIdent c ++ "Schema)"
mapZodType _ PTString _     = "z.string()"
mapZodType _ PTBoolean _    = "z.boolean()"
mapZodType _ PTInteger constraints =
    let base = "z.number().int()"
        bounds = concatMap mapNumericBound constraints
    in base ++ bounds
mapZodType _ PTFloat constraints =
    let base = "z.number()"
        bounds = concatMap mapNumericBound constraints
    in base ++ bounds
mapZodType _ PTDouble constraints =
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

escapeJson :: String -> String
escapeJson = escapeTargetString
