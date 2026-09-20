module Solver
    ( SolverResult(..)
    , solverExitCode
    , SubsumptionResult(..)
    , Prover(..)
    , RunFailure(..)
    , classifyOutput
    , parseProver
    , resolveProver
    , proverName
    , runProver
    , runZ3
    , runCVC5
    , runVampire
    , checkConsistency
    , checkConsistencyWith
    , proveSubsumption
    , proveSubsumptionWith
    , findUnsatConcepts
    , findUnsatConceptsWith
    , emitSMTForConsistency
    , emitSMTBase
    ) where

import OntoLogic
import IR
import System.Process (readProcessWithExitCode)
import System.Exit (ExitCode(..))
import System.IO.Error (isDoesNotExistError)
import Control.Exception (try, IOException)
import Data.List (isPrefixOf, isInfixOf)
import Data.Char (toLower)

-- | Supported automated theorem prover backends
data Prover
    = Z3
    | CVC5
    | Vampire
    | AutoProver
    deriving (Show, Eq, Read)

-- | Parse prover string name into a Prover type
parseProver :: String -> Maybe Prover
parseProver s = case map toLower s of
    "z3"      -> Just Z3
    "cvc5"    -> Just CVC5
    "vampire" -> Just Vampire
    "auto"    -> Just AutoProver
    _         -> Nothing

-- | Human-readable name for the prover
proverName :: Prover -> String
proverName Z3         = "Z3"
proverName CVC5       = "CVC5"
proverName Vampire    = "Vampire"
proverName AutoProver = "Auto (Z3/CVC5/Vampire)"

data SolverResult
    = Sat String
    | Unsat
    | Unknown String
    | SolverError String
    deriving (Show, Eq)

data SubsumptionResult
    = Subsumed
    | NotSubsumed String
    | ProofError String
    deriving (Show, Eq)

data RunFailure
    = NotInstalled String   -- ^ executable not found; AutoProver may try the next one
    | SolverFailed String   -- ^ solver ran and failed; report as-is
    deriving (Show, Eq)

failureMessage :: RunFailure -> String
failureMessage (NotInstalled m) = m
failureMessage (SolverFailed m) = m

trimStart :: String -> String
trimStart = dropWhile (`elem` (" \t\r\n" :: String))

-- | Decide whether a finished solver run produced a usable answer.
-- A leading sat/unsat/unknown verdict is kept even with a non-zero exit (e.g. get-model after unsat).
classifyOutput :: String -> ExitCode -> String -> String -> Either RunFailure String
classifyOutput label code out err
    | any (`isPrefixOf` trimmed) ["sat", "unsat", "unknown"] = Right out
    | code == ExitSuccess && not ("(error" `isInfixOf` out) = Right out
    | otherwise = Left (SolverFailed (label ++ " failed (" ++ show code ++ "):\n" ++ trimStart (out ++ err)))
  where
    trimmed = trimStart out

runBinary :: String -> FilePath -> [String] -> String -> IO (Either RunFailure String)
runBinary label exe args smtInput = do
    result <- try (readProcessWithExitCode exe args smtInput) :: IO (Either IOException (ExitCode, String, String))
    return $ case result of
        Left ex
            | isDoesNotExistError ex ->
                Left (NotInstalled ("Failed to execute " ++ label ++ " solver: " ++ show ex ++ "\nEnsure '" ++ exe ++ "' is installed and available in PATH."))
            | otherwise -> Left (SolverFailed ("Failed to execute " ++ label ++ " solver: " ++ show ex))
        Right (code, out, err) -> classifyOutput label code out err

runProverRaw :: Prover -> String -> IO (Either RunFailure String)
runProverRaw Z3 = runBinary "Z3" "z3" ["-in"]
runProverRaw CVC5 = runBinary "CVC5" "cvc5" ["--lang=smt2", "--produce-models", "-"]
runProverRaw Vampire = runBinary "Vampire" "vampire" ["--input_syntax", "smtlib2", "--mode", "smtcomp", "-"]
runProverRaw AutoProver = \smtInput -> tryEach smtInput [Z3, CVC5, Vampire]
  where
    -- Fall through only when a solver is not installed; a real failure is reported.
    tryEach _ [] = return (Left (NotInstalled "No compatible SMT solver found in PATH (tried z3, cvc5, vampire). Please install Z3 or CVC5."))
    tryEach smtIn (p:ps) = do
        r <- runProverRaw p smtIn
        case r of
            Left (NotInstalled _) -> tryEach smtIn ps
            other -> return other

-- | Run raw SMT-LIB2 code through the selected SMT solver backend
runProver :: Prover -> String -> IO (Either String String)
runProver p smtInput = either (Left . failureMessage) Right <$> runProverRaw p smtInput

-- | Parse a --prover value; Nothing means the default (auto).
resolveProver :: Maybe String -> Either String Prover
resolveProver Nothing = Right AutoProver
resolveProver (Just s) =
    maybe (Left ("Unknown prover '" ++ s ++ "'. Valid options: z3, cvc5, vampire, auto")) Right (parseProver s)

-- | CLI exit code for a consistency result: 0 = SAT, 1 = UNSAT or error, 2 = unknown.
solverExitCode :: SolverResult -> ExitCode
solverExitCode (Sat _)         = ExitSuccess
solverExitCode Unsat           = ExitFailure 1
solverExitCode (SolverError _) = ExitFailure 1
solverExitCode (Unknown _)     = ExitFailure 2

-- | Run raw SMT-LIB2 code through the Z3 solver via standard input
runZ3 :: String -> IO (Either String String)
runZ3 = runProver Z3

-- | Run raw SMT-LIB2 code through the CVC5 solver via standard input
runCVC5 :: String -> IO (Either String String)
runCVC5 = runProver CVC5

-- | Run raw SMT-LIB2 code through the Vampire prover via standard input
runVampire :: String -> IO (Either String String)
runVampire = runProver Vampire

-- | Check consistency and satisfiability of the entire ontology registry with specified prover
checkConsistencyWith :: Prover -> Registry -> IO SolverResult
checkConsistencyWith p reg = do
    let smtCode = emitSMTForConsistency reg
    res <- runProver p smtCode
    case res of
        Left err -> return (SolverError err)
        Right out ->
            let trimmed = trimStart out
            in if "sat" `isPrefixOf` trimmed
               then return (Sat out)
               else if "unsat" `isPrefixOf` trimmed
               then return Unsat
               else return (Unknown out)

-- | Check consistency and satisfiability using automatic prover selection
checkConsistency :: Registry -> IO SolverResult
checkConsistency = checkConsistencyWith AutoProver

-- | Prove whether ConceptA is subsumed by ConceptB (A ⊑ B) with specified prover
proveSubsumptionWith :: Prover -> Registry -> String -> String -> IO SubsumptionResult
proveSubsumptionWith p reg child parent = do
    let baseSmt = emitSMTBase reg
        transitivityRules =
            "; Transitivity & Reflexivity Axioms for Subsumption Reasoning\n" ++
            "(assert (forall ((x Entity)) (subClassOf x x)))\n" ++
            "(assert (forall ((x Entity) (y Entity) (z Entity))\n" ++
            "  (=> (and (subClassOf x y) (subClassOf y z))\n" ++
            "      (subClassOf x z))))\n\n"
        childId = sanitizeIdent child
        parentId = sanitizeIdent parent
        negatedGoal =
            "; Negation of Subsumption Goal: NOT (subClassOf " ++ childId ++ " " ++ parentId ++ ")\n" ++
            "(assert (not (subClassOf " ++ childId ++ " " ++ parentId ++ ")))\n" ++
            "(check-sat)\n" ++
            "(get-model)\n"
        fullSmt = baseSmt ++ transitivityRules ++ negatedGoal
    res <- runProver p fullSmt
    case res of
        Left err -> return (ProofError err)
        Right out ->
            let trimmed = trimStart out
            in if "unsat" `isPrefixOf` trimmed
               then return Subsumed
               else if "sat" `isPrefixOf` trimmed
               then return (NotSubsumed out)
               else return (ProofError out)

-- | Prove whether ConceptA is subsumed by ConceptB (A ⊑ B) using AutoProver
proveSubsumption :: Registry -> String -> String -> IO SubsumptionResult
proveSubsumption = proveSubsumptionWith AutoProver

-- | Find all unsatisfiable concepts; Left if the solver could not run.
findUnsatConceptsWith :: Prover -> Registry -> IO (Either String [String])
findUnsatConceptsWith p reg = go (irClasses (compileRegistry reg)) []
  where
    go [] acc = return (Right (reverse acc))
    go (cls:rest) acc = do
        r <- checkSingleClassSatisfiability p cls
        case r of
            Left err    -> return (Left err)
            Right True  -> go rest (compClassName cls : acc)
            Right False -> go rest acc

-- | Find all unsatisfiable (logically empty/contradictory) concepts using AutoProver
findUnsatConcepts :: Registry -> IO (Either String [String])
findUnsatConcepts = findUnsatConceptsWith AutoProver

-- | Right True when the class is unsatisfiable.
checkSingleClassSatisfiability :: Prover -> CompiledClass -> IO (Either String Bool)
checkSingleClassSatisfiability p cls = do
    let cName = sanitizeIdent (compClassName cls)
        smtCode =
            "; SMT check for concept " ++ cName ++ "\n" ++
            "(set-logic ALL)\n" ++
            "(declare-sort Entity 0)\n" ++
            "(declare-const " ++ cName ++ " Entity)\n" ++
            concatMap (emitPropertyFunction cName) (compProperties cls) ++
            "(check-sat)\n"
    res <- runProver p smtCode
    return (fmap (\out -> "unsat" `isPrefixOf` trimStart out) res)

-- | Emit SMT-LIB2 for consistency checking
emitSMTForConsistency :: Registry -> String
emitSMTForConsistency reg =
    emitSMTBase reg ++ "(check-sat)\n(get-model)\n"

-- | Emit base SMT declarations without check-sat
emitSMTBase :: Registry -> String
emitSMTBase reg =
    let modelIR = compileRegistry reg
        classes = irClasses modelIR
        rels = irRelations modelIR
    in "; SMT-LIB2 Base Declarations generated by OntoLogic Solver\n" ++
       "(set-logic ALL)\n\n" ++
       "(declare-sort Entity 0)\n\n" ++
       concatMap emitConceptConst classes ++ "\n" ++
       "(declare-fun subClassOf (Entity Entity) Bool)\n" ++
       concatMap emitHierarchy classes ++ "\n" ++
       concatMap emitClassProperties classes ++ "\n" ++
       concatMap emitRelationDeclaration rels ++ "\n"

emitConceptConst :: CompiledClass -> String
emitConceptConst cls =
    "(declare-const " ++ sanitizeIdent (compClassName cls) ++ " Entity)\n"

emitHierarchy :: CompiledClass -> String
emitHierarchy cls =
    case compParentClass cls of
        Just p  -> "(assert (subClassOf " ++ sanitizeIdent (compClassName cls) ++ " " ++ sanitizeIdent p ++ "))\n"
        Nothing -> ""

emitClassProperties :: CompiledClass -> String
emitClassProperties cls =
    let cName = sanitizeIdent (compClassName cls)
        props = compProperties cls
    in concatMap (emitPropertyFunction cName) props

emitPropertyFunction :: String -> CompiledProperty -> String
emitPropertyFunction cName p =
    let fName = cName ++ "_" ++ sanitizeIdent (compPropName p)
        pType = compPropType p
        smtType = mapSmtType pType
        decl = "(declare-fun " ++ fName ++ " (Entity) " ++ smtType ++ ")\n"
        constraints = compConstraints p
        assertions = concatMap (emitPropertyAssertion cName fName pType) constraints
    in decl ++ assertions

emitPropertyAssertion :: String -> String -> PropertyType -> BoundConstraint -> String
emitPropertyAssertion cName fName pType (BoundConstraint op val) =
    let valStr = if pType `elem` [PTFloat, PTDouble] && not ('.' `elem` valueToString val)
                 then valueToString val ++ ".0"
                 else valueToString val
        app = "(" ++ fName ++ " " ++ cName ++ ")"
        opStr = case op of
            OpGt  -> ">"
            OpGte -> ">="
            OpLt  -> "<"
            OpLte -> "<="
            OpEq  -> "="
            OpNe  -> "distinct"
    in "(assert (" ++ opStr ++ " " ++ app ++ " " ++ valStr ++ "))\n"

emitRelationDeclaration :: CompiledRelation -> String
emitRelationDeclaration rel =
    let rName = sanitizeIdent (compRelName rel)
        dName = sanitizeIdent (compRelDomain rel)
        rngName = sanitizeIdent (compRelRange rel)
    in "(declare-fun " ++ rName ++ " (Entity Entity) Bool)\n" ++
       "(assert (" ++ rName ++ " " ++ dName ++ " " ++ rngName ++ "))\n"

mapSmtType :: PropertyType -> String
mapSmtType PTInteger    = "Int"
mapSmtType PTFloat      = "Real"
mapSmtType PTDouble     = "Real"
mapSmtType PTBoolean    = "Bool"
mapSmtType PTString     = "String"
mapSmtType (PTCustom _) = "Entity"
