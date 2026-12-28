module Emitters.JsonSchema (emitJsonSchema) where

import OntoLogic
import IR
import IR.InstanceCheck
import Data.Char (ord)
import Data.List (intercalate)
import Numeric (showHex)

-- | Emit a W3C / IETF JSON Schema (Draft 2020-12) representation of the ModelIR
emitJsonSchema :: Registry -> String
emitJsonSchema reg =
    let modelIR = compileRegistry reg
        plan = planAxioms reg
        classes = irClasses modelIR
        rendered c = [ (chk, renderCheck chk) | chk <- checksForClass plan (compClassName c) ]
        defs = intercalate ",\n" [ emitClassSchema [ r | (_, Just r) <- rendered c ] c | c <- classes ]
        inexpressible =
            [ NotEnforced (checkName chk) (checkSource chk) "compares two fields, which JSON Schema cannot express" (checkAxiom chk)
            | c <- classes, (chk, Nothing) <- rendered c ]
        notEnforced = planNotEnforced plan ++ inexpressible
        commentLine = case notEnforced of
            [] -> ""
            nes -> "  \"$comment\": " ++ jsonString (notEnforcedText nes) ++ ",\n"
    in "{\n" ++
       "  \"$schema\": \"https://json-schema.org/draft/2020-12/schema\",\n" ++
       "  \"$id\": \"https://ontologic.dev/schemas/ontology.json\",\n" ++
       "  \"title\": \"OntoLogic Compiled Schema\",\n" ++
       commentLine ++
       "  \"type\": \"object\",\n" ++
       "  \"$defs\": {\n" ++
       defs ++ "\n" ++
       "  }\n" ++
       "}\n"

-- | Plain-text body of the root $comment: each axiom the schema does not check,
--   with the reason.
notEnforcedText :: [NotEnforced] -> String
notEnforcedText nes =
    notEnforcedHeader ++ "\n" ++
    intercalate "\n" [ neName ne ++ " (" ++ neReason ne ++ "): " ++ neSource ne | ne <- nes ]

-- | A JSON string literal. Escapes quote, backslash and every control character;
--   other characters are written as they are (the file is UTF-8).
jsonString :: String -> String
jsonString str = "\"" ++ concatMap esc str ++ "\""
  where
    esc '"'  = "\\\""
    esc '\\' = "\\\\"
    esc '\n' = "\\n"
    esc '\r' = "\\r"
    esc '\t' = "\\t"
    esc c | ord c < 0x20 = "\\u" ++ replicate (4 - length h) '0' ++ h
          | otherwise = [c]
      where h = showHex (ord c) ""

-- | One allOf entry enforcing an axiom; Nothing when JSON Schema cannot say it.
renderCheck :: InstanceCheck -> Maybe String
renderCheck chk = do
    body <- foldCheck alg (checkExpr chk)
    Just ("{ \"$comment\": " ++ jsonString (checkName chk ++ ": " ++ checkSource chk) ++ ", \"allOf\": [" ++ body ++ "] }")
  where
    alg = CheckAlg
        { algTrue    = Just "true"
        , algFalse   = Just "false"
        , algPresent = \f -> Just ("{ \"required\": [" ++ jsonString (sanitizeIdent (fieldName f)) ++ "] }")
        , algBool    = \f -> Just (onField f "{ \"const\": true }")
        , algCompare = compareSchema
        , algAnd     = \a b -> (\x y -> "{ \"allOf\": [" ++ x ++ ", " ++ y ++ "] }") <$> a <*> b
        , algOr      = \a b -> (\x y -> "{ \"anyOf\": [" ++ x ++ ", " ++ y ++ "] }") <$> a <*> b
        , algNot     = fmap (\x -> "{ \"not\": " ++ x ++ " }")
        , algImplies = \a b -> implies <$> a <*> b
        , algIff     = \a b -> (\x y -> "{ \"allOf\": [" ++ implies x y ++ ", " ++ implies y x ++ "] }") <$> a <*> b
        }
    implies x y = "{ \"if\": " ++ x ++ ", \"then\": " ++ y ++ " }"
    onField f sub = "{ \"properties\": { " ++ jsonString (sanitizeIdent (fieldName f)) ++ ": " ++ sub ++ " } }"
    compareSchema op (OField f) (OLit l) = Just (onField f (keyword op (literal l)))
    compareSchema op (OLit l) (OField f) = Just (onField f (keyword (mirrored op) (literal l)))
    compareSchema _ _ _ = Nothing
    keyword op v = case op of
        OpEq  -> "{ \"const\": " ++ v ++ " }"
        OpNe  -> "{ \"not\": { \"const\": " ++ v ++ " } }"
        OpGt  -> "{ \"exclusiveMinimum\": " ++ v ++ " }"
        OpGte -> "{ \"minimum\": " ++ v ++ " }"
        OpLt  -> "{ \"exclusiveMaximum\": " ++ v ++ " }"
        OpLte -> "{ \"maximum\": " ++ v ++ " }"
    mirrored op = case op of
        OpGt  -> OpLt
        OpGte -> OpLte
        OpLt  -> OpGt
        OpLte -> OpGte
        o     -> o
    literal l = case l of
        LitString str -> jsonString str
        LitBool b     -> if b then "true" else "false"
        _             -> maybe "null" id (literalText l)

emitClassSchema :: [String] -> CompiledClass -> String
emitClassSchema checks cls =
    let cName = sanitizeIdent (compClassName cls)
        props = compProperties cls
        directProps = filter (not . compIsInherited) props
        parent = compParentClass cls
        requiredLine ps =
            let req = [ "\"" ++ sanitizeIdent (compPropName p) ++ "\""
                      | p <- ps
                      , compCardinality p `elem` [CardExactlyOne, CardOneOrMore, CardDefault]
                      ]
            in if null req then "" else ",\n      \"required\": [" ++ intercalate ", " req ++ "]"
        checkEntries indent = concatMap (\c -> ",\n" ++ indent ++ c) checks
    in case parent of
        Nothing ->
            "    \"" ++ cName ++ "\": {\n" ++
            "      \"type\": \"object\",\n" ++
            "      \"title\": \"" ++ compClassName cls ++ "\",\n" ++
            "      \"properties\": {\n" ++
            emitProperties directProps ++ "\n" ++
            "      }" ++ requiredLine directProps ++
            (if null checks then "" else ",\n      \"allOf\": [\n        " ++ intercalate ",\n        " checks ++ "\n      ]") ++ "\n" ++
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
               "          }" ++ requiredLine allClassProps ++ "\n" ++
               "        }" ++ checkEntries "        " ++ "\n" ++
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
        defField = case compDefaultValue p of
            Just d  -> ["\"default\": " ++ formatJsonDefault pType d]
            Nothing -> []
        innerFields = propertyTypeFields pType constraints
        fields = case compCardinality p of
            CardZeroOrMore ->
                [ "\"type\": \"array\""
                , "\"items\": {\n" ++ intercalate ",\n" (map ("            " ++) innerFields) ++ "\n          }"
                ] ++ defField
            CardOneOrMore ->
                [ "\"type\": \"array\""
                , "\"minItems\": 1"
                , "\"items\": {\n" ++ intercalate ",\n" (map ("            " ++) innerFields) ++ "\n          }"
                ] ++ defField
            _ ->
                innerFields ++ defField
    in "        \"" ++ pName ++ "\": {\n" ++
       intercalate ",\n" (map ("          " ++) fields) ++ "\n" ++
       "        }"

formatJsonDefault :: PropertyType -> String -> String
formatJsonDefault PTString s = show s
formatJsonDefault PTBoolean "True" = "true"
formatJsonDefault PTBoolean "true" = "true"
formatJsonDefault PTBoolean "False" = "false"
formatJsonDefault PTBoolean "false" = "false"
formatJsonDefault _ val = val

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
