-- | Instance-level SMT-LIB2 encoding of an ontology's first-order axioms.
--
--   concept C       -> (declare-fun is_C (Entity) Bool)
--   def-concept C P -> (assert (forall ((x Entity)) (=> (is_C x) (is_P x))))
--   relation r      -> (declare-fun rel_r (Entity Entity) Bool)
--   property p : T  -> (declare-fun prop_p (Entity) T)
--   (op p v) inside a quantifier compares (prop_p <innermost variable>) with v.
--
-- The caller must emit (declare-sort Entity 0) first.
module FOLTheory
    ( Theory(..)
    , buildTheory
    , theoryText
    , conceptPred
    , relPred
    , propFun
    , Env(..)
    , makeEnv
    , translate
    ) where

import Data.List (nub)
import Data.Char (toLower)
import qualified Data.Map as Map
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
    }

theoryText :: Theory -> String
theoryText t = theoryDecls t ++ concat (theoryAxioms t)

conceptPred :: Name -> String
conceptPred c = "is_" ++ sanitizeIdent c

relPred :: Name -> String
relPred r = "rel_" ++ sanitizeIdent r

propFun :: Name -> String
propFun p = "prop_" ++ sanitizeIdent p

varName :: Name -> String
varName v = "v_" ++ sanitizeIdent v

makeEnv :: Registry -> Env
makeEnv reg =
    let conceptNames = nub (map fst (concepts reg))
        isEntityProperty p = case rangeType p of
            PTCustom _ -> True
            _          -> False
        relProps = [ propName p | p <- properties reg, isEntityProperty p ]
        relNames = nub (map relName (relations reg) ++ relProps)
        dataProps = [ p | p <- properties reg, not (isEntityProperty p) ]
        typed = Map.fromListWith (\a b -> if a == b then a else Nothing)
                    [ (propName p, Just (rangeType p)) | p <- dataProps ]
    in Env conceptNames relNames (Map.mapMaybe id typed)

buildTheory :: Registry -> Theory
buildTheory reg =
    let env = makeEnv reg
        conceptNames = envConcepts env
        relNames = envRelations env
        decls =
            concatMap (\c -> "(declare-fun " ++ conceptPred c ++ " (Entity) Bool)\n") conceptNames ++
            concatMap (\r -> "(declare-fun " ++ relPred r ++ " (Entity Entity) Bool)\n") relNames ++
            concatMap (\(p, t) -> "(declare-fun " ++ propFun p ++ " (Entity) " ++ mapSmtType t ++ ")\n") (Map.toList (envProps env)) ++
            concat [ "(assert (forall ((x Entity)) (=> (" ++ conceptPred c ++ " x) (" ++ conceptPred p ++ " x))))\n"
                   | (c, Just p) <- nub (concepts reg), p `elem` conceptNames ]
        results = [ (ax, translate env [] ax) | ax <- axioms reg ]
    in Theory
        { theoryDecls = decls
        , theoryAxioms = [ "(assert " ++ s ++ ")\n" | (_, Right s) <- results ]
        , theorySkipped = [ (ax, e) | (ax, Left e) <- results ]
        }

translate :: Env -> [Name] -> FOL -> Either String String
translate env bound f = case f of
    ForAll v b  -> quant "forall" v b
    Exists v b  -> quant "exists" v b
    And a b     -> bin "and" a b
    Or a b      -> bin "or" a b
    Implies a b -> bin "=>" a b
    Iff a b     -> bin "=" a b
    Not a       -> (\s -> "(not " ++ s ++ ")") <$> translate env bound a
    Predicate name args -> predicate name args
  where
    quant q v b = (\s -> "(" ++ q ++ " ((" ++ varName v ++ " Entity)) " ++ s ++ ")") <$> translate env (v : bound) b
    bin op a b = (\x y -> "(" ++ op ++ " " ++ x ++ " " ++ y ++ ")") <$> translate env bound a <*> translate env bound b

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

    predicate name [Var a, Var b]
        | name `elem` envRelations env && a `elem` bound && b `elem` bound =
            Right ("(" ++ relPred name ++ " " ++ varName a ++ " " ++ varName b ++ ")")

    predicate opStr [Var prop, term]
        | Just op <- parseCompOp opStr, Just val <- termVal term = case bound of
            [] -> Left ("comparison on " ++ prop ++ " outside any quantifier")
            (subject : _) -> comparison op subject prop val

    predicate opStr [Var subj, Var prop, term]
        | Just op <- parseCompOp opStr, Just val <- termVal term, subj `elem` bound =
            comparison op subj prop val

    predicate name args = Left ("unsupported predicate " ++ name ++ "/" ++ show (length args))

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
