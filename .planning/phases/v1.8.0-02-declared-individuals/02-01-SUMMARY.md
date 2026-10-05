# Phase 2 Summary: Declared Individuals & Free Constants (UP-04 Port)

## Status: COMPLETED
## Milestone: v1.8.0

### Changes Implemented
1. **Registry (`src/OntoLogic.hs`)**:
   - Added `individuals :: [(Name, Maybe Name)]` field to `Registry`.
   - Updated `emptyRegistry`, `mergeRegistries`, and `deduplicateRegistry`.
   - Updated `lookupSourceTable` to recognize `"individual:"` prefix.

2. **Parser (`src/Parser.hs`)**:
   - Added `IIndividual SourcePos Name (Maybe Name)` to `Item`.
   - Added `parseDefIndividual` parser: `(def-individual <name> [<concept>])`.
   - Added `"def-individual"` to reserved words.
   - Wired `IIndividual` to `addItem` and `addItemSource`.

3. **FOL Theory (`src/FOLTheory.hs`)**:
   - Added `envIndividuals :: Map.Map Name (Maybe Name)` to `Env`.
   - Added `individualConst :: Name -> String; individualConst i = "ind_" ++ sanitizeIdent i`.
   - Declared individuals in `commonDecls`: `(declare-const ind_<name> Entity)` and concept assertion if typed.
   - Allowed 0-ary user predicates in `isUserPredShape`: declared as `(declare-fun up_<p> () Bool)` and translated as `up_<p>`.
   - Translated individual terms in `translateTerm (Var v)` as `ind_<v>`.
   - Preserved `Left "unbound variable <v>"` rejection for undeclared free variables.
   - Added `TheoryOptions` and `buildTheoryWithOptions` with `optFreeConstants :: Bool`.

4. **TPTP Emitter (`src/Emitters/TPTP.hs`)**:
   - Added `emitIndividual` emitting concept typing axioms (`fof(ind_type_<name>, axiom, is_<concept>(<name>)).`).

5. **CLI Driver (`src/Main.hs`)**:
   - Added `--free-constants` flag to promote free variables to constants when solving.

6. **Test Suites**:
   - `test/SMTSpec.hs`: SMT declarations and Z3/CVC5 solver verification with individuals and 0-ary predicates.
   - `test/SolverSpec.hs`: UNSAT contradiction verification through declared individuals.
   - `test/ParserSpec.hs`: Parser tests for `def-individual` with and without concept.
   - `test/FOLTheorySpec.hs`: 0-ary user predicate and individual translation tests.
   - Migrated all test specifications to `emptyRegistry { ... }`.

### Verification Gates
- `stack test --ghc-options="-Wall -Werror"`: 603 passed, 0 failures.
- `./gradlew :models-java:compileJava`: BUILD SUCCESSFUL.
- `git diff main -- src/IR/ src/Prover/`: Completely empty (0 diffs).
