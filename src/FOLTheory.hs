-- | Instance-level SMT-LIB2 encoding of an ontology's first-order axioms.
--
--   concept C       -> (declare-fun is_C (Entity) Bool)
--   def-concept C P -> (assert (forall ((x Entity)) (=> (is_C x) (is_P x))))
--   relation r      -> (declare-fun rel_r (Entity Entity) Bool)
--   property p : T  -> (declare-fun prop_p (Entity) T)
--   user pred P/n   -> (declare-fun up_P (Entity ... Entity) Bool)
--   (op p v) inside a quantifier compares (prop_p <innermost variable>) with v.
--
-- The caller must emit (declare-sort Entity 0) first.
module FOLTheory
    ( Theory(..)
    , buildTheory
    , buildNamedTheory
    , theoryText
    , conceptPred
    , relPred
    , propFun
    , userPred
    , Env(..)
    , makeEnv
    , translate
    , extractFuns
    , extractUserPreds
    ) where

import Data.Char (toLower)
import Data.List (intercalate)
import qualified Data.List as L
import qualified Data.Map as Map
import Data.Containers.ListUtils (nubOrd)
import OntoLogic
import Emitters.SMT (smtNumeral, mapSmtType)

data Theory = Theory
    { theoryDecls   :: String            -- ^ declarations and hierarchy assertions
    , theoryAxioms  :: [String]          -- ^ one (assert ...) line per translated axiom
    , theorySkipped :: [(FOL, String)]   -- ^ axioms not sent to the solver, with the reason
    } deriving (Show, Eq)

data Env = Env
    { envConcepts  :: [Name]
    , envRelations :: [Name]
    , envProps     :: Map.Map Name PropertyType   -- ^ properties with a single consistent type
    , envRelSigs   :: Map.Map Name [Name]         -- ^ relation signatures
    , envUserPreds :: Map.Map Name [Int]          -- ^ undeclared predicate symbols and the arities they are used with
    }

theoryText :: Theory -> String
theoryText t = theoryDecls t ++ concat (theoryAxioms t)

conceptPred :: Name -> String
conceptPred c = "is_" ++ sanitizeIdent c

relPred :: Name -> String
relPred r = "rel_" ++ sanitizeIdent r

propFun :: Name -> String
propFun p = "prop_" ++ sanitizeIdent p

userPred :: Name -> String
userPred p = "up_" ++ sanitizeIdent p

varName :: Name -> String
varName v = "v_" ++ sanitizeIdent v

makeEnv :: Registry -> Env
makeEnv reg =
    let conceptNames = nubOrd (map fst (concepts reg))
        isEntityProperty p = case rangeType p of
            PTCustom _ -> True
            _          -> False
        relProps = [ propName p | p <- properties reg, isEntityProperty p ]
        relNames = nubOrd (map relName (relations reg) ++ relProps)
        declaredSigs = [ (relName r, if null (relSignature r) then [relDomain r, relRange r] else relSignature r) | r <- relations reg ]
        propSigs = [ (propName p, [domain p, "Entity"]) | p <- properties reg, isEntityProperty p ]
        sigMap = Map.fromList (declaredSigs ++ propSigs)
        dataProps = [ p | p <- properties reg, not (isEntityProperty p) ]
        typed = Map.fromListWith (\a b -> if a == b then a else Nothing)
                    [ (propName p, Just (rangeType p)) | p <- dataProps ]
        propNames = map propName (properties reg)
        userPreds = Map.fromListWith (\a b -> nubOrd (a ++ b))
                        [ (n, [k]) | ax <- axioms reg, (n, k) <- extractUserPredsWith conceptNames relNames propNames ax ]
    in Env conceptNames relNames (Map.mapMaybe id typed) sigMap userPreds

-- | User predicates used with exactly one arity; the only ones that get declared.
declaredUserPreds :: Env -> [(Name, Int)]
declaredUserPreds env = [ (p, k) | (p, [k]) <- Map.toList (envUserPreds env) ]

userPredDecls :: Env -> String
userPredDecls env = concatMap (\(p, arity) ->
    "(declare-fun " ++ userPred p ++ " (" ++ unwords (replicate arity "Entity") ++ ") Bool)\n"
    ) (declaredUserPreds env)

buildTheory :: Registry -> Theory
buildTheory reg =
    let env = makeEnv reg
        conceptNames = envConcepts env
        relNames = envRelations env
        funs = nubOrd (concatMap extractFuns (axioms reg))
        decls =
            concatMap (\c -> "(declare-fun " ++ conceptPred c ++ " (Entity) Bool)\n") conceptNames ++
            concatMap (\r ->
                let sig = Map.findWithDefault ["Entity", "Entity"] r (envRelSigs env)
                    sorts = map (const "Entity") sig
                in "(declare-fun " ++ relPred r ++ " (" ++ unwords sorts ++ ") Bool)\n"
            ) relNames ++
            concatMap (\(p, t) -> "(declare-fun " ++ propFun p ++ " (Entity) " ++ mapSmtType t ++ ")\n") (Map.toList (envProps env)) ++
            concatMap (\(f, arity) ->
                if f `elem` arithmeticFuns
                then ""
                else "(declare-fun " ++ sanitizeIdent f ++ " (" ++ unwords (replicate arity "Entity") ++ ") Entity)\n"
            ) funs ++
            userPredDecls env ++
            concat [ "(assert (forall ((x Entity)) (=> (" ++ conceptPred c ++ " x) (" ++ conceptPred p ++ " x))))\n"
                   | (c, Just p) <- nubOrd (concepts reg), p `elem` conceptNames ]
        results = [ (ax, translate env [] ax) | ax <- axioms reg ]
    in Theory
        { theoryDecls = decls
        , theoryAxioms = [ "(assert " ++ s ++ ")\n" | (_, Right s) <- results ]
        , theorySkipped = [ (ax, e) | (ax, Left e) <- results ]
        }

buildNamedTheory :: Registry -> (String, Map.Map String String)
buildNamedTheory reg =
    let env = makeEnv reg
        conceptNames = envConcepts env
        relNames = envRelations env
        funs = nubOrd (concatMap extractFuns (axioms reg))
        decls =
            "(set-option :produce-unsat-cores true)\n" ++
            "(set-logic ALL)\n" ++
            "(declare-sort Entity 0)\n" ++
            concatMap (\c -> "(declare-fun " ++ conceptPred c ++ " (Entity) Bool)\n") conceptNames ++
            concatMap (\r ->
                let sig = Map.findWithDefault ["Entity", "Entity"] r (envRelSigs env)
                    sorts = map (const "Entity") sig
                in "(declare-fun " ++ relPred r ++ " (" ++ unwords sorts ++ ") Bool)\n"
            ) relNames ++
            concatMap (\(p, t) -> "(declare-fun " ++ propFun p ++ " (Entity) " ++ mapSmtType t ++ ")\n") (Map.toList (envProps env)) ++
            concatMap (\(f, arity) ->
                if f `elem` arithmeticFuns
                then ""
                else "(declare-fun " ++ sanitizeIdent f ++ " (" ++ unwords (replicate arity "Entity") ++ ") Entity)\n"
            ) funs ++
            userPredDecls env
        hierPairs = [ (c, p) | (c, Just p) <- nubOrd (concepts reg), p `elem` conceptNames ]
        hierEntries = [ ( "hier_" ++ sanitizeIdent c ++ "_" ++ sanitizeIdent p
                        , "(assert (! (forall ((x Entity)) (=> (" ++ conceptPred c ++ " x) (" ++ conceptPred p ++ " x))) :named hier_" ++ sanitizeIdent c ++ "_" ++ sanitizeIdent p ++ "))\n"
                        , "Subclass hierarchy: " ++ c ++ " ⊑ " ++ p
                        )
                      | (c, p) <- hierPairs
                      ]
        axResults = [ (ax, translate env [] ax) | ax <- axioms reg ]
        axEntries = [ ( "ax_" ++ show idx
                      , "(assert (! " ++ s ++ " :named ax_" ++ show idx ++ "))\n"
                      , "Axiom #" ++ show idx ++ ": " ++ formatFOL ax
                      )
                    | (idx, (ax, Right s)) <- zip ([1..] :: [Int]) axResults
                    ]
        namedAsserts = concat [ stmt | (_, stmt, _) <- hierEntries ++ axEntries ]
        nameMap = Map.fromList [ (name, desc) | (name, _, desc) <- hierEntries ++ axEntries ]
        smt = decls ++ namedAsserts ++ "(check-sat)\n(get-unsat-core)\n"
    in (smt, nameMap)

extractFuns :: FOL -> [(Name, Int)]
extractFuns f = case f of
    ForAll _ b -> extractFuns b
    Exists _ b -> extractFuns b
    TypedForAll _ _ b -> extractFuns b
    TypedExists _ _ b -> extractFuns b
    And a b -> extractFuns a ++ extractFuns b
    Or a b -> extractFuns a ++ extractFuns b
    Not a -> extractFuns a
    Implies a b -> extractFuns a ++ extractFuns b
    Iff a b -> extractFuns a ++ extractFuns b
    Eq t1 t2 -> extractTermFuns t1 ++ extractTermFuns t2
    Predicate _ args -> concatMap extractTermFuns args
    _ -> []

extractTermFuns :: Term -> [(Name, Int)]
extractTermFuns (Apply f args) = (f, length args) : concatMap extractTermFuns args
extractTermFuns _ = []

-- | Extract user-defined predicate symbols (with arity) from an axiom, given the
--   registry's concept, relation and property names.
extractUserPreds :: Env -> FOL -> [(Name, Int)]
extractUserPreds env = extractUserPredsWith (envConcepts env) (envRelations env) (Map.keys (envProps env))

extractUserPredsWith :: [Name] -> [Name] -> [Name] -> FOL -> [(Name, Int)]
extractUserPredsWith cs rs ps = go
  where
    go f = case f of
        ForAll _ b -> go b
        Exists _ b -> go b
        TypedForAll _ _ b -> go b
        TypedExists _ _ b -> go b
        And a b -> go a ++ go b
        Or a b -> go a ++ go b
        Not a -> go a
        Implies a b -> go a ++ go b
        Iff a b -> go a ++ go b
        Predicate name args
            | isUserPredShape cs rs ps name args -> [(name, length args)]
        _ -> []

-- | A predicate application is a user predicate when its name is not otherwise
--   interpreted and every argument is an Entity-sorted term.
isUserPredShape :: [Name] -> [Name] -> [Name] -> Name -> [Term] -> Bool
isUserPredShape cs rs ps name args =
    not (null args)
    && name `notElem` cs
    && name `notElem` rs
    && name `notElem` ps
    && isNothingOp name
    && name `notElem` ["eq", "ne"]
    && all entityTerm args
  where
    isNothingOp n = case parseCompOp n of
        Nothing -> True
        Just _  -> False
    entityTerm (Var _) = True
    entityTerm (Constant _) = False
    entityTerm (Apply fn subArgs) =
        fn `notElem` ps && fn `notElem` arithmeticFuns && all entityTerm subArgs

arithmeticFuns :: [Name]
arithmeticFuns = ["+", "-", "*", "/", "abs"]

translate :: Env -> [Name] -> FOL -> Either String String
translate env bound f = case f of
    ForAll v b  -> quant "forall" v "Entity" b
    Exists v b  -> quant "exists" v "Entity" b
    TypedForAll v sort b
        | sort `elem` envConcepts env ->
            (\s -> "(forall ((" ++ varName v ++ " Entity)) (=> (" ++ conceptPred sort ++ " " ++ varName v ++ ") " ++ s ++ "))") <$> translate env (v : bound) b
        | otherwise -> quant "forall" v (resolveSort sort) b
    TypedExists v sort b
        | sort `elem` envConcepts env ->
            (\s -> "(exists ((" ++ varName v ++ " Entity)) (and (" ++ conceptPred sort ++ " " ++ varName v ++ ") " ++ s ++ "))") <$> translate env (v : bound) b
        | otherwise -> quant "exists" v (resolveSort sort) b
    Top         -> Right "true"
    Bottom      -> Right "false"
    Eq (Var prop) term
        | Map.member prop (envProps env), Just val <- termVal term -> case bound of
            [] -> Left ("comparison on " ++ prop ++ " outside any quantifier")
            (subject : _) -> comparison OpEq subject prop val
    Eq term (Var prop)
        | Map.member prop (envProps env), Just val <- termVal term -> case bound of
            [] -> Left ("comparison on " ++ prop ++ " outside any quantifier")
            (subject : _) -> comparison OpEq subject prop val
    Eq t1 t2    -> do
        s1 <- translateTerm t1
        s2 <- translateTerm t2
        Right ("(= " ++ s1 ++ " " ++ s2 ++ ")")
    And a b     -> bin "and" a b
    Or a b      -> bin "or" a b
    Implies a b -> bin "=>" a b
    Iff a b     -> bin "=" a b
    Not a       -> (\s -> "(not " ++ s ++ ")") <$> translate env bound a
    Predicate name args -> predicate name args
  where
    resolveSort s
        | s `elem` ["Entity", "Int", "Real", "Bool", "String"] = s
        | s `elem` ["Integer"] = "Int"
        | s `elem` ["Float", "Double"] = "Real"
        | otherwise = "Entity"

    quant q v sort b = (\s -> "(" ++ q ++ " ((" ++ varName v ++ " " ++ sort ++ ")) " ++ s ++ ")") <$> translate env (v : bound) b
    bin op a b = (\x y -> "(" ++ op ++ " " ++ x ++ " " ++ y ++ ")") <$> translate env bound a <*> translate env bound b

    translateTerm (Var v)
        | v `elem` bound = Right (varName v)
        | otherwise      = Left ("unbound variable " ++ v)
    translateTerm (Constant c) =
        case parseValue c of
            VInt i    -> Right (show i)
            VDouble d -> Right (show d)
            VBool b   -> Right (if b then "true" else "false")
            VString s -> Right (show s)
    translateTerm (Apply fn args)
        | Map.member fn (envProps env) = do
            argStrs <- mapM translateTerm args
            Right ("(" ++ propFun fn ++ " " ++ unwords argStrs ++ ")")
        | otherwise = do
            argStrs <- mapM translateTerm args
            Right ("(" ++ sanitizeIdent fn ++ " " ++ unwords argStrs ++ ")")

    predicate name []
        | Just PTBoolean <- Map.lookup name (envProps env) = case bound of
            [] -> Left ("boolean property " ++ name ++ " outside any quantifier")
            (subject : _) -> Right ("(" ++ propFun name ++ " " ++ varName subject ++ ")")
        | otherwise = Left ("unsupported 0-ary predicate " ++ name)

    predicate name [Var v]
        | name `elem` envConcepts env && v `elem` bound =
            Right ("(" ++ conceptPred name ++ " " ++ varName v ++ ")")
        | Just PTBoolean <- Map.lookup name (envProps env), v `elem` bound =
            Right ("(" ++ propFun name ++ " " ++ varName v ++ ")")

    predicate "eq" [t1, t2]
        | not (isPropTerm t1) = do
            s1 <- translateTerm t1
            s2 <- translateTerm t2
            Right ("(= " ++ s1 ++ " " ++ s2 ++ ")")
    predicate "ne" [t1, t2]
        | not (isPropTerm t1) = do
            s1 <- translateTerm t1
            s2 <- translateTerm t2
            Right ("(not (= " ++ s1 ++ " " ++ s2 ++ "))")

    predicate name args
        | name `elem` envRelations env, length args >= 2, all isTermBoundOrConstant args = do
            argStrs <- mapM translateTerm args
            Right ("(" ++ relPred name ++ " " ++ unwords argStrs ++ ")")

    predicate opStr [Var prop, term]
        | Just op <- parseCompOp opStr, Just val <- termVal term = case bound of
            [] -> Left ("comparison on " ++ prop ++ " outside any quantifier")
            (subject : _) -> comparison op subject prop val

    predicate opStr [Var subj, Var prop, term]
        | Just op <- parseCompOp opStr, Just val <- termVal term, subj `elem` bound =
            comparison op subj prop val

    -- User-defined predicate fallback (declared by userPredDecls)
    predicate name args
        | Just arities <- Map.lookup name (envUserPreds env), length args `elem` arities =
            case arities of
                [_] | all isTermBoundVar args -> do
                    argStrs <- mapM translateTerm args
                    Right ("(" ++ userPred name ++ " " ++ unwords argStrs ++ ")")
                [_] -> Left ("unbound variable in predicate " ++ name)
                _ -> Left ("predicate " ++ name ++ " used with inconsistent arities " ++ intercalate ", " (map show (L.sort arities)))

    predicate name args = Left ("unsupported predicate " ++ name ++ "/" ++ show (length args))

    isPropTerm (Var p) = Map.member p (envProps env)
    isPropTerm _ = False

    isTermBoundOrConstant (Var v) = v `elem` bound
    isTermBoundOrConstant (Constant _) = True
    isTermBoundOrConstant (Apply _ subArgs) = all isTermBoundOrConstant subArgs

    isTermBoundVar (Var v) = v `elem` bound
    isTermBoundVar (Apply _ subArgs) = all isTermBoundVar subArgs
    isTermBoundVar (Constant _) = False

    termVal (Constant v) = Just v
    termVal (Var v) | map toLower v `elem` ["true", "false"] = Just v
    termVal _ = Nothing

    comparison op subject prop val = case Map.lookup prop (envProps env) of
        Nothing -> Left ("unknown or ambiguously typed property " ++ prop)
        Just pType
            | op `notElem` [OpEq, OpNe] && pType `notElem` numeric ->
                Left ("ordering comparison on non-numeric property " ++ prop)
            | otherwise -> do
                lit <- literal pType (parseValue val)
                let app = "(" ++ propFun prop ++ " " ++ varName subject ++ ")"
                Right $ case op of
                    OpEq  -> "(= " ++ app ++ " " ++ lit ++ ")"
                    OpNe  -> "(not (= " ++ app ++ " " ++ lit ++ "))"
                    OpGt  -> "(> " ++ app ++ " " ++ lit ++ ")"
                    OpGte -> "(>= " ++ app ++ " " ++ lit ++ ")"
                    OpLt  -> "(< " ++ app ++ " " ++ lit ++ ")"
                    OpLte -> "(<= " ++ app ++ " " ++ lit ++ ")"

    numeric = [PTInteger, PTFloat, PTDouble]

    literal pType v = case (pType, v) of
        (PTBoolean, VBool b) -> Right (if b then "true" else "false")
        (PTString, _)        -> Right (show (valueToString v))
        _ | pType `elem` numeric && isNumericValue v -> Right (smtNumeral pType v)
          | otherwise -> Left ("value " ++ valueToString v ++ " does not fit " ++ propertyTypeToString pType)
