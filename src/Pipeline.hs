module Pipeline
    ( Project(..)
    , LoadOptions(..)
    , defaultLoadOptions
    , SolverConfig(..)
    , defaultSolverConfig
    , SolveReport(..)
    , projectFromRegistry
    , loadProject
    , lintProject
    , emitProject
    , solveProject
    ) where

import OntoLogic
import IR (ModelIR, compileRegistry)
import Loader (loadRegistryWithLibPathsAndSource)
import Linter (lintRegistryDiagnosticsWithSource)
import FOLTheory (promoteFreeConstants)
import Targets (Target(..), EmitOptions)
import Solver
    ( Prover(..)
    , SolverOptions(..)
    , defaultSolverOptions
    , Explanation
    , checkConsistencyWithOptions
    , explainUnsatWithOptions
    , findUnsatConceptsWithOptions
    , untranslatedAxioms
    )

-- | Loaded ontology bundle with its source map and compiled IR computed once.
data Project = Project
    { prjRegistry :: Registry
    , prjSources  :: SourceTable
    , prjIR       :: ModelIR
    } deriving (Show, Eq)

-- | Options for loading an ontology project from disk.
data LoadOptions = LoadOptions
    { loLibPaths      :: [FilePath]
    , loFreeConstants :: Bool
    , loFilePath      :: FilePath
    } deriving (Show, Eq)

defaultLoadOptions :: FilePath -> LoadOptions
defaultLoadOptions fp = LoadOptions
    { loLibPaths      = []
    , loFreeConstants = False
    , loFilePath      = fp
    }

-- | Combined prover selection and execution options.
data SolverConfig = SolverConfig
    { scProver  :: Prover
    , scOptions :: SolverOptions
    } deriving (Show, Eq)

defaultSolverConfig :: SolverConfig
defaultSolverConfig = SolverConfig
    { scProver  = AutoProver
    , scOptions = defaultSolverOptions
    }

-- | Structured result of running consistency, optional explanation, and coherence checks.
data SolveReport = SolveReport
    { srSkipped     :: [(FOL, String)]
    , srConsistency :: SolverResult
    , srExplanation :: Maybe (Either String Explanation)
    , srCoherence   :: Either String [Name]
    } deriving (Show, Eq)

-- | Build a Project from an already-parsed Registry and SourceTable, compiling ModelIR once.
projectFromRegistry :: SourceTable -> Registry -> Project
projectFromRegistry tbl reg = Project
    { prjRegistry = reg
    , prjSources  = tbl
    , prjIR       = compileRegistry reg
    }

-- | Parse, resolve imports, optionally promote free constants, and compile ModelIR once.
loadProject :: LoadOptions -> IO (Either String Project)
loadProject opts = do
    loadRes <- loadRegistryWithLibPathsAndSource (loLibPaths opts) (loFilePath opts)
    return $ case loadRes of
        Left err -> Left err
        Right (rawRegistry, sourceTable) ->
            let reg = if loFreeConstants opts
                      then promoteFreeConstants rawRegistry
                      else rawRegistry
            in Right (projectFromRegistry sourceTable reg)

-- | Run semantic linter checks with source coordinates attached.
lintProject :: Project -> [String]
lintProject p = lintRegistryDiagnosticsWithSource (prjSources p) (prjRegistry p)

-- | Emit target artifacts from a loaded Project.
emitProject :: Target -> EmitOptions -> Project -> [(FilePath, String)]
emitProject tgt opts p = targetEmit tgt opts (prjRegistry p)

-- | Run consistency, optional unsat-core explanation, and concept coherence checks.
solveProject :: SolverConfig -> Bool -> Project -> IO SolveReport
solveProject cfg wantExplain p = do
    let reg = prjRegistry p
        prover = scProver cfg
        sOpts = scOptions cfg
        skipped = untranslatedAxioms reg
    consistency <- checkConsistencyWithOptions sOpts prover reg
    explanation <- case (consistency, wantExplain) of
        (Unsat, True) -> Just <$> explainUnsatWithOptions sOpts prover reg
        _             -> return Nothing
    coherence <- findUnsatConceptsWithOptions sOpts prover reg
    return SolveReport
        { srSkipped     = skipped
        , srConsistency = consistency
        , srExplanation = explanation
        , srCoherence   = coherence
        }
