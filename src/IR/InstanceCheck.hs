-- | Emitter-neutral translation of instance-local axioms.
--
--   An axiom is instance-local when it constrains one instance through its own
--   fields only:
--
--   > (forall (x) (implies (C x) body))
--   > (forall (x) (implies (and (C x) premise ...) body))
--   > (forall ((x C)) body)
--
--   where body and premise are built from and/or/not/implies/iff/true/false over
--
--   * a comparison of a field of C (own or inherited) with a constant
--     (@(gt power 10)@, @(lt 10 power)@, @(gt x power 10)@, @(eq mode "manual")@,
--     @(= (power x) 10)@),
--   * a comparison of two fields of the same instance (@(lt start finish)@,
--     @(= (a x) (b x))@),
--   * a boolean field (@(is_active)@, @(is_active x)@),
--   * membership of the subject in C or one of its ancestors (always true).
--
--   An optional field is compared only when present: on an absent field @ne@ holds and
--   every other comparison, or a bare boolean, is false.
--
--   Everything else (relations, other instances, nested quantifiers, collection fields, ill-typed comparisons) is 'NotEnforced' with a reason, so an
--   emitter can say why it does not check the axiom instead of dropping it.
--
--   Axioms are named @ax_N@ (1-based position in the registry), the same names the
--   solver gives them in unsat cores.
module IR.InstanceCheck
    ( Field(..)
    , Literal(..)
    , Operand(..)
    , CheckExpr(..)
    , InstanceCheck(..)
    , NotEnforced(..)
    , AxiomPlan(..)
    , AxiomStatus(..)
    , planAxioms
    , classifyAxiom
    , axiomName
    , checksForClass
    , CheckAlg(..)
    , foldCheck
    , literalText
    , compOpSymbol
    , isRealComparison
    , checkCommentLines
    , notEnforcedComment
    , notEnforcedHeader
    ) where

import Data.Char (toLower)
import Data.List (nub)
import OntoLogic

-- | A scalar field of the checked instance.
data Field = Field
    { fieldName :: Name
    , fieldType :: PropertyType
    , fieldOptional :: Bool   -- ^ may be absent (cardinality 0..1)
    } deriving (Show, Eq)

data Literal
    = LitInt Integer
    | LitDouble Double
    | LitString String
    | LitBool Bool
    deriving (Show, Eq)

data Operand
    = OField Field
    | OLit Literal
    deriving (Show, Eq)

-- | Boolean condition over one instance's fields.
data CheckExpr
    = CTrue
    | CFalse
    | CPresent Field                      -- ^ the optional field has a value
    | CBoolField Field                    -- ^ the boolean field is true
    | CCompare CompOp Operand Operand     -- ^ left `op` right; at least one side is a field
    | CAnd CheckExpr CheckExpr
    | COr CheckExpr CheckExpr
    | CNot CheckExpr
    | CImplies CheckExpr CheckExpr
    | CIff CheckExpr CheckExpr
    deriving (Show, Eq)

-- | An axiom that generated code can enforce on every instance of 'checkClass'
--   (and, through inheritance, its subclasses).
data InstanceCheck = InstanceCheck
    { checkName   :: String      -- ^ ax_N
    , checkClass  :: Name
    , checkSource :: String      -- ^ the axiom as written (formatFOL)
    , checkExpr   :: CheckExpr
    , checkAxiom  :: FOL
    } deriving (Show, Eq)

data NotEnforced = NotEnforced
    { neName   :: String
    , neSource :: String
    , neReason :: String
    , neAxiom  :: FOL
    } deriving (Show, Eq)

data AxiomStatus
    = ByFieldBounds              -- ^ already enforced by per-field bounds (gt/gte/lt/lte)
    | InstanceLocal Name CheckExpr
    | Unmapped String
    deriving (Show, Eq)

data AxiomPlan = AxiomPlan
    { planChecks      :: [InstanceCheck]
    , planNotEnforced :: [NotEnforced]
    } deriving (Show, Eq)

axiomName :: Int -> String
axiomName i = "ax_" ++ show i

planAxioms :: Registry -> AxiomPlan
planAxioms reg =
    let classified = [ (axiomName i, ax, classifyAxiom reg ax) | (i, ax) <- zip [1 :: Int ..] (axioms reg) ]
    in AxiomPlan
        { planChecks      = [ InstanceCheck n c (formatFOL ax) e ax | (n, ax, InstanceLocal c e) <- classified ]
        , planNotEnforced = [ NotEnforced n (formatFOL ax) r ax | (n, ax, Unmapped r) <- classified ]
        }

-- | Checks declared on exactly this class (subclasses inherit them).
checksForClass :: AxiomPlan -> Name -> [InstanceCheck]
checksForClass plan c = filter ((== c) . checkClass) (planChecks plan)

------------------------------------------------------------------------------
-- Classification

conceptNames :: Registry -> [Name]
conceptNames = map fst . concepts

-- | Scalar data fields visible on a class (own and inherited), by name.
--   Left gives the reason a name cannot be used as a checked field.
lookupField :: Registry -> Name -> Name -> Maybe (Either String Field)
lookupField = lookupFieldWith [CardZeroOrMore, CardOneOrMore]

-- | Like 'lookupField' but rejects only the listed cardinalities.
lookupFieldWith :: [Cardinality] -> Registry -> Name -> Name -> Maybe (Either String Field)
lookupFieldWith rejected reg cls f =
    case [ p | p <- properties reg, propName p == f ] of
        [] -> Nothing
        decls ->
            let types = nub (map rangeType decls)
                owners = cls : getAncestors cls (concepts reg)
                visible = [ p | p <- decls, domain p `elem` owners ]
            in Just $ case (types, visible) of
                (_ : _ : _, _) -> Left ("field " ++ f ++ " is declared with more than one type")
                (_, []) -> Left ("field " ++ f ++ " is not declared on " ++ cls ++ " or its ancestors")
                ([PTCustom _], _) -> Left ("field " ++ f ++ " refers to another instance")
                ([t], p : _)
                    | propCardinality p `elem` rejected ->
                        Left ("field " ++ f ++ " is a collection; the solver treats it as one always-present value")
                    | otherwise -> Right (Field f t (propCardinality p == CardZeroOrOne))
                ([], _) -> Left ("field " ++ f ++ " has no type")

classifyAxiom :: Registry -> FOL -> AxiomStatus
classifyAxiom reg ax = case ax of
    TypedForAll v c body
        | c `elem` conceptNames reg -> local c v body Nothing
    ForAll v (Implies ant body) ->
        let conjuncts = flattenAnd ant
            isMember (Predicate c [Var x]) = x == v && c `elem` conceptNames reg
            isMember _ = False
            members = [ c | Predicate c _ <- filter isMember conjuncts ]
            rest = filter (not . isMember) conjuncts
            premise = if null rest then Nothing else Just (foldr1 And rest)
        in case mostSpecific members of
            Nothing | null members -> Unmapped "the antecedent does not name the class of the quantified instance"
                    | otherwise -> Unmapped "the antecedent names unrelated classes"
            Just c
                | isFieldBoundAxiom c v ant body -> ByFieldBounds
                | otherwise -> local c v body premise
    _ -> Unmapped (shapeReason ax)
  where
    local c v body premise =
        case (,) <$> traverse (toExpr reg c v) premise <*> toExpr reg c v body of
            Left r -> Unmapped r
            Right (Nothing, e) -> InstanceLocal c e
            Right (Just p, e) -> InstanceLocal c (CImplies p e)

    -- (C x) and (P x) with P an ancestor of C mean (C x).
    mostSpecific [] = Nothing
    mostSpecific cs =
        case [ c | c <- cs, all (\d -> d == c || d `elem` getAncestors c (concepts reg)) cs ] of
            (c : _) -> Just c
            [] -> Nothing

    -- Exactly the shape compileRegistry turns into per-field gt/gte/lt/lte bounds.
    isFieldBoundAxiom c v (Predicate c' [Var x]) body
        | c == c' && x == v = all bound (flattenAnd body)
      where
        bound (Predicate op [Var p, Constant val])
            | Just o <- parseCompOp op, o `elem` [OpGt, OpGte, OpLt, OpLte]
            , isNumericValue (parseValue val)
            , Just (Right fld) <- lookupFieldWith [CardZeroOrMore, CardOneOrMore] reg c p
            , fieldType fld `elem` [PTInteger, PTFloat, PTDouble] = True
        bound _ = False
    isFieldBoundAxiom _ _ _ _ = False

shapeReason :: FOL -> String
shapeReason ax
    | hasExists ax = "existential axiom; it asks for other instances to exist"
    | otherwise = "not of the form (forall (x) (implies (C x) ...)); it does not constrain one instance of one class"
  where
    hasExists f = case f of
        Exists _ _ -> True
        TypedExists _ _ _ -> True
        ForAll _ b -> hasExists b
        TypedForAll _ _ b -> hasExists b
        And a b -> hasExists a || hasExists b
        Or a b -> hasExists a || hasExists b
        Implies a b -> hasExists a || hasExists b
        Iff a b -> hasExists a || hasExists b
        Not a -> hasExists a
        _ -> False

-- | Translate a formula about subject v of class c.
toExpr :: Registry -> Name -> Name -> FOL -> Either String CheckExpr
toExpr reg c v = go
  where
    go f = case f of
        Top -> Right CTrue
        Bottom -> Right CFalse
        And a b -> CAnd <$> go a <*> go b
        Or a b -> COr <$> go a <*> go b
        Not a -> CNot <$> go a
        Implies a b -> CImplies <$> go a <*> go b
        Iff a b -> CIff <$> go a <*> go b
        ForAll _ _ -> Left "nested quantifier; it ranges over other instances"
        Exists _ _ -> Left "nested quantifier; it ranges over other instances"
        TypedForAll _ _ _ -> Left "nested quantifier; it ranges over other instances"
        TypedExists _ _ _ -> Left "nested quantifier; it ranges over other instances"
        Eq t1 t2 -> compareTerms OpEq t1 t2
        Predicate name args -> predicate name args

    predicate name args
        | name `elem` conceptNames reg = case args of
            [Var x] | x == v ->
                if name == c || name `elem` getAncestors c (concepts reg)
                    then Right CTrue
                    else Left ("tests membership of the instance in " ++ name ++ ", which its class does not determine")
            _ -> Left ("class test " ++ name ++ " on another instance")
        | Just op <- parseCompOp name = case args of
            [t1, t2] -> compareTerms op t1 t2
            [Var x, Var p, t] | x == v -> compareTerms op (Var p) t
            _ -> Left ("comparison " ++ name ++ " with " ++ show (length args) ++ " arguments")
        | Just (Right fld) <- lookupField reg c name, fieldType fld == PTBoolean = case args of
            [] -> Right (whenPresent OpEq [fld] (CBoolField fld))
            [Var x] | x == v -> Right (whenPresent OpEq [fld] (CBoolField fld))
            _ -> Left ("boolean field " ++ name ++ " applied to another instance")
        | Just (Left r) <- lookupField reg c name = Left r
        | any ((== name) . relName) (relations reg) = Left ("relation " ++ name ++ " links several instances")
        | otherwise = Left ("predicate " ++ name ++ " is not a field, class or comparison")

    compareTerms op t1 t2 = do
        o1 <- operand t1
        o2 <- operand t2
        case (o1, o2) of
            (OLit _, OLit _) -> Left "compares two constants"
            (OField a, OField b) -> do
                fieldsComparable op a b
                Right (whenPresent op [a, b] (CCompare op o1 o2))
            (OField a, OLit l) -> do
                lit <- fitLiteral op a l
                Right (whenPresent op [a] (CCompare op (OField a) (OLit lit)))
            (OLit l, OField b) -> do
                lit <- fitLiteral op b l
                Right (whenPresent op [b] (CCompare op (OLit lit) (OField b)))

    -- Terms: a field (bare name or applied to the subject) or a constant.
    operand t = case t of
        Constant s -> Right (OLit (rawLiteral s))
        Var x
            | map toLower x `elem` ["true", "false"] -> Right (OLit (LitBool (map toLower x == "true")))
            | x == v -> Left "uses the instance itself as a value"
            | otherwise -> field x
        Apply f [Var x] | x == v -> field f
        Apply f _ -> Left ("term " ++ f ++ "(...) is not a field of the instance")

    field x = case lookupField reg c x of
        Just (Right fld) -> Right (OField fld)
        Just (Left r) -> Left r
        Nothing -> Left (x ++ " is not a declared field")

-- | Guard a comparison by the presence of its optional fields. The guard comes first, so
--   targets that short-circuit never read an absent value.
whenPresent :: CompOp -> [Field] -> CheckExpr -> CheckExpr
whenPresent op fs e = foldr guarded e (filter fieldOptional fs)
  where
    guarded f acc
        | op == OpNe = COr (CNot (CPresent f)) acc
        | otherwise  = CAnd (CPresent f) acc

numericTypes :: [PropertyType]
numericTypes = [PTInteger, PTFloat, PTDouble]

-- | A constant as written. String fields keep the text exactly.
rawLiteral :: String -> Literal
rawLiteral s = case parseValue s of
    VInt i -> LitInt i
    VDouble d -> LitDouble d
    VBool b -> LitBool b
    VString str -> LitString str

fitLiteral :: CompOp -> Field -> Literal -> Either String Literal
fitLiteral op fld lit = case (fieldType fld, lit) of
    (t, _) | op `notElem` [OpEq, OpNe], t `notElem` numericTypes ->
        Left ("ordering comparison on non-numeric field " ++ fieldName fld)
    (PTString, l) -> Right (LitString (literalSource l))
    (PTBoolean, LitBool b) -> Right (LitBool b)
    (t, LitInt i) | t `elem` numericTypes -> Right (LitInt i)
    (t, LitDouble d) | t `elem` numericTypes -> Right (LitDouble d)
    (t, l) -> Left ("value " ++ literalSource l ++ " does not fit field " ++ fieldName fld ++ " : " ++ propertyTypeToString t)
  where
    literalSource (LitString s) = s
    literalSource (LitInt i) = show i
    literalSource (LitDouble d) = show d
    literalSource (LitBool b) = if b then "True" else "False"

fieldsComparable :: CompOp -> Field -> Field -> Either String ()
fieldsComparable op a b
    | op `notElem` [OpEq, OpNe], ta `notElem` numericTypes || tb `notElem` numericTypes =
        Left ("ordering comparison between non-numeric fields " ++ fieldName a ++ " and " ++ fieldName b)
    | ta == tb || (ta `elem` numericTypes && tb `elem` numericTypes) = Right ()
    | otherwise = Left ("compares fields of different types: " ++ fieldName a ++ " and " ++ fieldName b)
  where
    ta = fieldType a
    tb = fieldType b

------------------------------------------------------------------------------
-- Rendering support

-- | One function per constructor; each emitter supplies its own syntax.
data CheckAlg r = CheckAlg
    { algTrue    :: r
    , algFalse   :: r
    , algPresent :: Field -> r
    , algBool    :: Field -> r
    , algCompare :: CompOp -> Operand -> Operand -> r
    , algAnd     :: r -> r -> r
    , algOr      :: r -> r -> r
    , algNot     :: r -> r
    , algImplies :: r -> r -> r
    , algIff     :: r -> r -> r
    }

foldCheck :: CheckAlg r -> CheckExpr -> r
foldCheck alg = go
  where
    go e = case e of
        CTrue -> algTrue alg
        CFalse -> algFalse alg
        CPresent f -> algPresent alg f
        CBoolField f -> algBool alg f
        CCompare op a b -> algCompare alg op a b
        CAnd a b -> algAnd alg (go a) (go b)
        COr a b -> algOr alg (go a) (go b)
        CNot a -> algNot alg (go a)
        CImplies a b -> algImplies alg (go a) (go b)
        CIff a b -> algIff alg (go a) (go b)

-- | Numeric literal text valid in Python, TypeScript, Java, Go, Rust and JSON.
--   Strings and booleans are emitter-specific and return Nothing.
literalText :: Literal -> Maybe String
literalText (LitInt i) = Just (show i)
literalText (LitDouble d) = Just (show d)
literalText _ = Nothing

-- | C-family operator for a comparison (Python, TypeScript, Java, Go, Rust share these).
compOpSymbol :: CompOp -> String
compOpSymbol op = case op of
    OpEq  -> "=="
    OpNe  -> "!="
    OpGt  -> ">"
    OpGte -> ">="
    OpLt  -> "<"
    OpLte -> "<="

-- | True when a comparison involves a Float/Double field or a decimal constant,
--   so statically typed targets must compare as reals.
isRealComparison :: Operand -> Operand -> Bool
isRealComparison a b = isReal a || isReal b
  where
    isReal (OField f) = fieldType f `elem` [PTFloat, PTDouble]
    isReal (OLit (LitDouble _)) = True
    isReal _ = False

-- | "ax_N: <axiom>" split into comment-safe lines (an axiom's string constant may
--   hold a newline).
checkCommentLines :: InstanceCheck -> [String]
checkCommentLines c = case lines (filter (/= '\r') (checkSource c)) of
    (l : ls) -> (checkName c ++ ": " ++ l) : map ("  " ++) ls
    []       -> [checkName c]

notEnforcedHeader :: String
notEnforcedHeader = "NOT ENFORCED: the generated code does not check these axioms:"

-- | Comment block naming each axiom the generated code does not check and why.
--   Every line carries the prefix, including lines of a multi-line axiom.
notEnforcedComment :: String -> [NotEnforced] -> String
notEnforcedComment _ [] = ""
notEnforcedComment prefix nes =
    "\n" ++ concatMap (\l -> prefix ++ " " ++ l ++ "\n") (notEnforcedHeader : concatMap entry nes)
  where
    entry ne = ("  " ++ neName ne ++ " (" ++ neReason ne ++ "):")
             : [ "    " ++ l | l <- lines (filter (/= '\r') (neSource ne)) ]
