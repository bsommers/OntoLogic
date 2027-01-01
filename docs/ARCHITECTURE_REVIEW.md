# Architecture & Code Review Improvement Plan: OntoLogic

> **Repository:** `bsommers/OntoLogic` (`/Users/billsommers/src/OntoLogic`)
> **Date:** `2026-10-29` (at commit `502f2d2`, v1.8.1)
> **Review Scope:** The full Haskell compiler (`src/`, `app-lsp/`, `test/`). Java/Gradle and editor plugins are covered only where they touch the compiler.
> **Reviewer:** Antigravity, using the `code-architecture-review` skill with native import-graph analysis (the `graphify-cli` on PyPI is an unrelated Kotlin/TS tool, and `gsd-tools graphify` needs a `.planning/` scaffold in the repo)
> **Architecture Health Score:** `B-` (Score: `72/100`)

> [!NOTE]
> **Evidence levels.** Every finding below comes from reading the source at the cited lines. Some findings have runtime effects (crashes, collisions, races) that were **not reproduced**, because `stack` was not on the review shell's PATH and no built binary was present. Those findings are marked _(static)_ and come with a repro recipe. Confirm each one before fixing it.

---

## 1. Code Architecture

### 1.1 Executive Architectural Summary

OntoLogic is a **pipeline-style compiler monolith**: one Haskell library with three front-ends (CLI, REPL, LSP). The data flow is:

`.logic text → Parser → Registry (AST) → Loader (imports, dedupe) → Linter → { IR (ModelIR) → 18 Emitters | FOLTheory/CNF → Solver (Z3/CVC5/Vampire/native provers) }`

Strengths:
- **The internal import graph has no cycles.** `OntoLogic.hs` is a dependency-free root.
- **The emitters sit behind a clean registry** ([`Targets.hs`](file:///Users/billsommers/src/OntoLogic/src/Targets.hs#L75-L102)). The CLI and the REPL share it, and adding a target touches one list entry.
- **There is a typed IR layer** ([`IR.hs`](file:///Users/billsommers/src/OntoLogic/src/IR.hs)) with topological class ordering and inherited-bound resolution.
- **Solver failures are classified well** (`NotInstalled` vs. `SolverFailed`). This makes zero-dependency fallback to the native prover safe.
- **The LSP core is a pure handler** (`handleLSPRequest`), which made 565 lines of LSP specs possible. Framing is UTF-8 byte-correct.
- **Expression coverage is 75%** across 685 Hspec examples ([TEST_COVERAGE.md](file:///Users/billsommers/src/OntoLogic/docs/TEST_COVERAGE.md)).

The main architectural debts:
1. **Logic depends on emitters.** The reasoning core depends on code-generation modules (`FOLTheory → Emitters.SMT`, `Solver → Emitters.SMT/TPTP`).
2. **There is no application-service layer.** CLI, REPL and LSP each re-implement load → lint → compile → solve.
3. **There are two parallel SMT encodings** of the same ontology. The consistency check concatenates both; the unsat-core run uses only one.
4. **`LSP.hs` (1,106 LOC) and `Solver.hs` (538 LOC) are god modules.** The LSP has a hand-rolled JSON layer and an unsynchronised concurrent state and stdout.
5. **Identifier sanitisation is not injective** and does not cover all the characters the parser accepts.

### 1.2 Current System Topology Diagram

```mermaid
flowchart TD
    subgraph FrontEnds ["Front-ends (Presentation)"]
        CLI["Main.hs - CLI (233)"]
        REPL["REPL.hs (235)"]
        LSP["LSP.hs (1106)"]
        LSPExe["app-lsp/Main.hs"]
    end

    subgraph Frontend ["Front-end of compiler"]
        Parser["Parser.hs (370)"]
        Loader["Loader.hs (159)"]
        Linter["Linter.hs + Linter/SAT.hs (708)"]
    end

    subgraph Core ["Domain core"]
        AST["OntoLogic.hs - AST + misc helpers (462)"]
        IR["IR.hs - ModelIR (207)"]
        FOL["FOLTheory.hs - SMT FOL encoding (476)"]
        CNF["IR/CNF + IR/Clausify (390)"]
    end

    subgraph Reasoning ["Reasoning"]
        Solver["Solver.hs (538)"]
        Provers["Prover/Resolution, Tableau, Unification (1374)"]
        Ext[("z3 / cvc5 / vampire")]
    end

    subgraph Codegen ["Code generation"]
        Targets["Targets.hs - registry"]
        Emitters["Emitters/* (18 targets)"]
    end

    LSPExe --> LSP
    CLI --> Loader & Linter & Solver & Targets & REPL & LSP & FOL & CNF
    REPL --> Loader & Parser & Linter & Solver & Targets
    LSP --> Parser & Loader & Linter & IR & Solver
    Loader --> Parser --> AST
    Linter --> AST
    IR --> AST
    Targets --> Emitters --> IR
    FOL -. "inverted dependency" .-> Emitters
    Solver -. "inverted dependency" .-> Emitters
    Solver --> FOL & CNF & Provers & IR
    Solver --> Ext
```

### 1.3 Target Architecture Blueprint

```mermaid
flowchart TD
    subgraph FrontEnds ["Front-ends (thin adapters)"]
        CLI["app/Main.hs - optparse subcommands"]
        REPL["REPL - command table"]
        LSPT["LSP.Transport + LSP.Json (aeson)"]
        LSPH["LSP.Handlers.* (hover, rename, tokens, format)"]
    end

    subgraph App ["Application services (new)"]
        Pipeline["Pipeline: loadProject / lintProject / compileProject"]
        Diag["Diagnostics: one Diagnostic type for CLI, LSP, REPL"]
    end

    subgraph Core ["Domain core (pure, no codegen imports)"]
        AST["OntoLogic.AST (types only)"]
        Index["Registry index (Maps) + ModelIR, built once"]
        Naming["Naming: injective per-target mangling"]
    end

    subgraph Encoding ["Logic encodings"]
        SMTLib["SMTLib: SExpr ADT + printer"]
        FOL["FOLTheory: single SMT encoding"]
        TPTP["TPTP encoding"]
        CNF["CNF / Clausify"]
    end

    subgraph Reasoning ["Reasoning"]
        Backend["ProverBackend record (strategy)"]
        Native["Native provers"]
        Ext[("z3 / cvc5 / vampire")]
    end

    subgraph Codegen ["Code generation"]
        Targets["Targets registry: emit :: CompiledProject -> files"]
        Emitters["Emitters/* incl. SMT export"]
    end

    CLI & REPL & LSPH --> Pipeline
    LSPT --> LSPH
    Pipeline --> Diag & Index
    Pipeline --> Backend
    Pipeline --> Targets
    Index --> AST
    FOL & TPTP --> SMTLib
    FOL & TPTP & CNF --> Index
    Backend --> FOL & TPTP & CNF & Native & Ext
    Targets --> Emitters --> Index & Naming
    Emitters --> SMTLib
```

### 1.4 Architectural Debt & Trade-off Analysis

- **Intentional trade-offs**
  - The LSP avoids an `aeson` dependency ("minimal JSON parsing without heavy dependencies", [LSP.hs#L641](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L641)). This keeps the dependency list small at the cost of protocol robustness (see P1.5).
  - SMT and TPTP are built by string concatenation. It is fast to write, but it rules out structural checks such as duplicate declarations and symbol validity.
  - The `Registry` uses association lists. They are simple and order-preserving, which matters for deterministic output, but they are O(n) per lookup.
- **Accidental complexity**
  - Inverted layer dependencies (`FOLTheory`/`Solver` → `Emitters.*`).
  - A 4×5 matrix of operations × provers in `Solver.hs`, with the Auto-fallback and config construction copy-pasted four times.
  - Three front-ends orchestrating the pipeline independently.
  - `OntoLogic.hs` mixes AST types with solver result types (`SolverResult`, `SubsumptionResult`), RDF IRI policy, and target-language escaping.
- **Scalability bottlenecks**
  - `compileRegistry` is recomputed many times per command: once per emitter, again in `withWarning`, again in `Solver` for the concept-name list, and on each LSP hover.
  - `getAncestors` uses `lookup` over a list, and `getInheritedConstraints` rescans every axiom per ancestor. Per class that is roughly O(depth·(C + A)), so O(C·depth·(C + A)) in total.
  - Native coherence checks run one full resolution per concept, sequentially.
  - Measure on `ontologic-lib/mitre_attack.logic` before optimising.

---

## 2. Code Module & Component Review (Intra-Module)

### 2.1 Component Scorecard

Coverage figures are HPC expression coverage from `docs/TEST_COVERAGE.md`.

| Component / Module | Responsibility / Role | Cohesion | Complexity | Test Coverage | Health Grade |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `Parser` | s-expression → `Registry` + `SourceTable` | High | Low | 87% | **A-** |
| `Loader` | import resolution, cycle detection, stdlib paths | High | Low | 79% | **B+** (6 overlapping load variants) |
| `Linter` / `Linter.SAT` | structural + Horn/DPLL contradiction checks | High | Medium | 89% / 77% | **B+** |
| `OntoLogic` (AST) | core types… plus IRI policy, escaping, solver results | **Low** | Low | 79% | **C+** |
| `IR` | Registry → `ModelIR` (classes, bounds, relations) | High | Medium | 74% | **B** |
| `FOLTheory` | instance-level SMT encoding | Medium | Medium | 73% | **B-** (imports emitter; stringly typed) |
| `IR.CNF` / `IR.Clausify` | clausal normal form | High | Medium | 66% / 86% | **B** |
| `Prover.*` | native resolution, tableau, unification | High | High | 70–86% | **B** |
| `Solver` | prover dispatch, fallback, output parsing | **Low** | **High** | 76% | **C** |
| `Targets` + `Emitters/*` | 18 code-generation targets | High | Low–Medium | 69–100% | **B+** |
| `Main` (CLI) | arg parsing + orchestration | Medium | Medium | 77% via MainSpec | **C+** |
| `REPL` | interactive session | Medium | High (163-line fn) | **56%** | **C** |
| `LSP` | transport, JSON, docs, hover, rename, tokens, formatter | **Very low** | **High** | 65% | **D+** |

### 2.2 Component Deep Dive & Findings

#### Component: `LSP.hs` (1,106 LOC)
- **SRP:** One module holds nine concerns: framing, JSON parsing and printing, the document store, import loading, hover, completion, definition, rename, semantic tokens, and a code formatter (`formatLogicDocument`, L990–1106).
- **Concurrency (P0.1):** The async `workspace/executeCommand` path reads a state snapshot ([L122](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L122)) and later overwrites the whole state with it (`modifyMVar_ stateVar (\_ -> return newState)`, [L125](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L125)). Any `didChange` processed while the solver runs is **silently lost**. Separately, `send` is called from forked threads and from the main loop with no lock ([L94-L96](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L94-L96)), so two `Content-Length` frames can interleave on stdout.
- **Error handling:** The main `loop` has no `try`/`catch`. An `IOException` in a handler kills the whole server, for example `readFile` on an import file deleted since it was indexed ([L474](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L474)).
- **Contracts:** JSON fields are found by first substring match of `"key"` ([`afterKey`, L649](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L649-L659)). `extractJsonId` returns the first `"id"` anywhere in the message, so a client that serialises `params` (with a nested `id`) before the top-level `id` gets replies with the wrong id. `extractJsonInt` silently defaults to `0`.
- **Hotspots:** `handleLSPRequest` (147 lines), `handleLSPRequestIO` (81), `tokenizeLine` (80).
- **Result labelling:** For `ontologic.explainUnsat`, any `Right` is reported as `"status":"unsat"` ([L454](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L454)). But the solver returns `Right (UnsatExplanation [] [])` when the theory is **SAT** ([Solver.hs#L525-L526](file:///Users/billsommers/src/OntoLogic/src/Solver.hs#L525-L526)), so a consistent ontology is shown as "unsat" with an empty core.

#### Component: `Solver.hs` (538 LOC)
- **SRP / OCP:** Every public operation (`checkConsistency`, `proveSubsumption`, `findUnsatConcepts`, `explainUnsat`) pattern-matches on all five `Prover` constructors. Adding a prover means editing four functions.
  - The `AutoProver → NotInstalled → NativeProver` fallback is duplicated 4× (L238, L326, L384, L507).
  - The native `ProverConfig` timeout mapping is duplicated 4× (L223, L288, L359, L487).
  - The subsumption SMT text is duplicated verbatim (L316–319 vs. L331–334).
- **API surface:** Each operation is exported as `x`, `xWith` and `xWithOptions` (12 functions), plus 4 legacy `runZ3`/`runCVC5`/… wrappers.
- **Output parsing:** Verdicts are classified with `"sat" isPrefixOf` and `any (== "sat") lines` across several functions with subtly different precedence. CVC5/Z3 warnings printed before the verdict, or a model value literally named `sat`, can shift the result.
- **Native countermodel:** When resolution saturates during subsumption, the tableau countermodel is built from `negGoalClauses` **only**, without the ontology's theory ([L298](file:///Users/billsommers/src/OntoLogic/src/Solver.hs#L298)). The "countermodel" shown to the user need not satisfy the ontology. The verdict itself (`NotSubsumed`) comes from saturation and is unaffected.
- **Good:** The `RunFailure` taxonomy, `worst` exit-code folding, and solver timeouts and memory limits passed per backend.

#### Component: `OntoLogic.hs` (core AST)
- **SRP:** Besides the AST it holds `SolverResult`/`SubsumptionResult` (reasoning outputs), `resolveIri`/`defaultBaseIri` (RDF output policy), `sanitizeIdent`/`escapeTargetString` (code-gen concerns), and constraint-extraction logic (`getLocalConstraints`, `getLocalConditionalConstraints`). That logic belongs in `IR`.
- **Identifier contract (P0.2) _(static)_:**
  - The parser accepts `_ : - . / + * '` in identifiers ([Parser.hs#L28](file:///Users/billsommers/src/OntoLogic/src/Parser.hs#L28)).
  - `sanitizeIdent` maps only `: - .` to `_` ([OntoLogic.hs#L396-L397](file:///Users/billsommers/src/OntoLogic/src/OntoLogic.hs#L396-L397)).
  - The mapping is **not injective**: `ns:Pump`, `ns-Pump`, `ns.Pump` and `ns_Pump` all become `ns_Pump`.
  - `/`, `+`, `*` and `'` pass through untouched into Java/Rust/Go identifiers, SMT symbols (`'` is not a legal SMT-LIB simple-symbol character), and **file names**: `Emitters.Java` names files `sanitizeIdent className ++ ".java"`, which Main writes with `out </> name` ([Main.hs#L191](file:///Users/billsommers/src/OntoLogic/src/Main.hs#L191)).
  - The linter checks neither collisions nor target validity.
- **Representation:** `concepts :: [(Name, Maybe Name)]` and `individuals` as association lists; `getAncestors` calls `lookup` per step.

#### Component: `FOLTheory.hs` / SMT encoding
- **Dual encodings (P1.2):** `emitSMTForConsistency` ([Solver.hs#L431-L435](file:///Users/billsommers/src/OntoLogic/src/Solver.hs#L431-L435)) concatenates two encodings:
  - `Emitters.SMT.emitSMTDeclarations`: concepts as **constants** of sort `Entity`, `subClassOf` facts, and property bounds asserted on the class constant, e.g. `(assert (> (Pump_temp Pump) 10))`;
  - `FOLTheory.buildTheory`: concepts as **predicates** `is_C`, with properties as `prop_p`.
  
  `buildNamedTheory`, used by `--explain-unsat`, contains **only** the predicate encoding. So the consistency check and its explanation run on **different problems**: a contradiction that only the constant encoding can see yields UNSAT followed by an empty or irrelevant core. The constant encoding also puns classes as individuals.
- **Typing:** `Theory` stores raw SMT strings, so declarations cannot be deduplicated or validated structurally.
- **Good:** Clear header documentation of the encoding (L1–10), explicit `theorySkipped` reporting, and free-constant promotion behind a flag.

#### Component: `IR.hs`
- **Good:** Topological sort, clear separation of local and merged bounds, and `CommentStyle` for unmapped-axiom warnings.
- **Smells:** `compileClass` takes 5 positional list arguments. Concept lookups are linear. `topologicalSortConcepts` uses `graphFromEdges` and silently drops parent edges to undeclared concepts (the linter catches those first, but the IR does not assert it).

#### Component: `Main.hs` (CLI)
- **SRP:** `main` is a nested `if/else` cascade over 19 flags. `processTarget` takes **8 positional arguments**. `lint`, `solve`, `repl` and `lsp` are magic strings mixed in with emitter targets.
- **Error handling:** All errors go to **stdout** (`putStrLn err >> exitFailure`), which breaks `ontologic … > out.txt` pipelines. An invalid `--neo4j-edition` silently falls back to Enterprise ([L182-L184](file:///Users/billsommers/src/OntoLogic/src/Main.hs#L182-L184)). `writeFile` failures are uncaught.
- **Build:** The executable uses `source-dirs: src` ([package.yaml#L28-L36](file:///Users/billsommers/src/OntoLogic/package.yaml#L28-L36)), so every library module is compiled a second time into the executable instead of linking `ontologic`.

#### Component: `REPL.hs`
- `evalREPLCommand` is a single 163-line function, and REPL coverage is the lowest in the codebase (56%). A command table (`[(String, Command)]`) would make it testable per command.

#### Component: Build / repo hygiene
- **Instruction drift:** `AGENTS.md` says _"`package.yaml` enforces `-Wall -Werror=incomplete-uni-patterns`"_, but `package.yaml` has no `-Wall` at all. Warnings are enforced only by the CI command line (`--ghc-options="-Wall -Werror"`), so local `stack build` stays silent until CI fails. This is exactly what the CI-conservation directive is meant to prevent.
- **Partial function:** `error "selectNextFormula called on empty list"` ([Prover/Tableau.hs#L553](file:///Users/billsommers/src/OntoLogic/src/Prover/Tableau.hs#L553)) should return `Maybe`.

---

## 3. Code Inter-Module Review (Cross-Component)

### 3.1 Inter-Module Dependency Matrix

Extracted from `import` statements (internal modules only):

```mermaid
flowchart LR
    Main --> Loader & Linter & Solver & Targets & REPL & LSP & FOLTheory & IRC["IR.CNF / Clausify"] & IR
    REPL --> Loader & Parser & Linter & Solver & Targets & IR & IRC
    LSP --> Loader & Parser & Linter & Solver & IR
    Loader --> Parser
    Solver --> FOLTheory & IR & IRC & Provers["Prover.*"]
    Solver -. "layer violation" .-> ESMT["Emitters.SMT"]
    Solver -. "layer violation" .-> ETPTP["Emitters.TPTP"]
    FOLTheory -. "layer violation" .-> ESMT
    ETPTP --> FOLTheory
    Targets --> ESMT & ETPTP & Others["15 other Emitters"]
    Others --> IR
    ESMT --> IR
```

### 3.2 Coupling & Cohesion Assessment
- **Afferent (incoming) coupling:** `OntoLogic` (every module), `IR` (16 modules), `Solver` (Main, REPL, LSP). The `Solver` export list (35 symbols) is the widest public surface.
- **Efferent (outgoing) coupling:** `Main` (11 internal imports, including `LSP` just to dispatch `--lsp`), `REPL` (9), `Solver` (9), and `Targets` (20, which is expected for a registry).
- **Circular dependencies:** **No module-level cycles.** There is a near-cycle by layer: `Emitters.TPTP → FOLTheory → Emitters.SMT`, and `Solver → Emitters.TPTP`. Emitters and the reasoning core are tangled even though the module graph is acyclic.

### 3.3 Interface & Boundary Integrity
- **Contract strictness:**
  - Emitters receive the raw `Registry` and each calls `compileRegistry` internally, so `ModelIR` is not the actual code-gen contract.
  - Diagnostics cross boundaries as `String` for the CLI and REPL but as `LintFinding` for the LSP.
  - Solver results cross as `String` blobs (`Sat String`, `Unknown String`).
- **Leaky abstractions:**
  - Solver output text, such as raw Z3 models, leaks to every front-end.
  - SMT naming conventions (`is_`, `rel_`, `prop_`) are spread between FOLTheory, Emitters.TPTP (hard-coded `"is_" ++`) and Solver (`conceptPred`).
- **Cross-cutting concerns:**
  - No logging layer: output is `putStrLn` with emoji, to stdout.
  - Each front-end handles errors differently.
  - Timeouts are threaded through `SolverOptions` in the CLI, but the LSP always uses `AutoProver` with `defaultSolverOptions` (no timeout), so a hard ontology can pin the LSP's CPU until the client cancels.

---

## 4. Recommended Improvements (Prioritized Roadmap)

### Phase P0: Critical Stability & Correctness Fixes

- [x] **P0.1: Serialise LSP output and stop async jobs overwriting state**
  - **Location:** [LSP.hs#L94-L138](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L94-L138)
  - **Problem:** A lost-update race on `stateVar`, plus unsynchronised writes to stdout from several threads.
  - **Proposed solution:** Async commands (`solve`, `explainUnsat`, `inspectModel`) never change state; they return `state` unchanged, so drop `newState` entirely. Guard `send` with an `MVar ()` lock. Wrap each handler in `try` and convert exceptions into JSON-RPC `-32603` errors.
  - **Estimated effort:** Small

```haskell
-- ❌ BEFORE
curState <- readMVar stateVar
tid <- forkIO $ do
    (newState, respOpt, notifs) <- handleLSPRequestIO curState body
    modifyMVar_ stateVar (\_ -> return newState)   -- clobbers concurrent didChange
    mapM_ send notifs                              -- races main-loop writes

-- ✅ AFTER
sendLock <- newMVar ()
let send body = withMVar sendLock $ \_ -> BS.hPut stdout (encodeMessage body) >> hFlush stdout
curState <- readMVar stateVar
tid <- forkIO $ do
    r <- try (handleLSPRequestIO curState body)
    case r of
        Left (e :: SomeException) -> send (internalError reqId (show e))
        Right (_ignoredState, respOpt, notifs) -> mapM_ send notifs >> mapM_ send respOpt
```

- [x] **P0.2: Injective, target-safe identifier mangling, plus a collision lint** _(static)_
  - **Location:** [OntoLogic.hs#L396](file:///Users/billsommers/src/OntoLogic/src/OntoLogic.hs#L396-L397), [Parser.hs#L28](file:///Users/billsommers/src/OntoLogic/src/Parser.hs#L28), [Main.hs#L191](file:///Users/billsommers/src/OntoLogic/src/Main.hs#L191), all emitters.
  - **Problem:** Distinct ontology names map to the same generated symbol or file, and `/ + * '` reach file paths, identifiers and SMT symbols.
  - **Repro to confirm:**
    ```lisp
    (def-concept Thing)
    (def-concept ns:Pump Thing)
    (def-concept ns_Pump Thing)
    (def-concept Valve/Gate Thing)
    ```
    Run `stack exec ontologic-exe -- -i collide.logic -t java -o out/`. Expect one `ns_Pump.java` to overwrite the other, and the `Valve/Gate.java` write to fail with an uncaught exception. `-t smt` should declare `ns_Pump` twice, which Z3 rejects.
  - **Proposed solution:**
    1. Add `Naming.hs` with one injective escape, e.g. `_` → `__`, `:` → `_c`, `/` → `_s`, `'` → `_q`. Keep it reversible so diagnostics can map back.
    2. Add a linter rule `ESymbolCollision` that groups names by their mangled form.
    3. In `processTarget`, assert `takeFileName name == name` before writing.
  - **Estimated effort:** Medium (touches every emitter; golden examples will churn, so run `./scripts/regenerate_examples.sh`)

- [x] **P0.3: Report explanation results honestly**
  - **Location:** [Solver.hs#L500, L525-L531](file:///Users/billsommers/src/OntoLogic/src/Solver.hs#L522-L534), [LSP.hs#L452-L455](file:///Users/billsommers/src/OntoLogic/src/LSP.hs#L450-L456)
  - **Problem:** `Right (UnsatExplanation [] [])` means both "theory is SAT" and "UNSAT but no core". The LSP prints `status: unsat` for both.
  - **Proposed solution:** Return a sum type, `data Explanation = Consistent | Core UnsatExplanation | NoCore String`, and map it explicitly in the CLI and LSP.
  - **Estimated effort:** Small

### Phase P1: High-Impact Modular Refactoring

- [x] **P1.1: Remove the core → emitter dependency inversion** *(verified: `-Wall -Werror`, 672/672 passing, 74% coverage)*
  - **Location:** `FOLTheory.hs#L41`, `Solver.hs#L48-L49`
  - **Proposed solution:** Move `smtNumeral` and `mapSmtType` into a new `Logic/SMTLib.hs` (and later an `SExpr` ADT). Move `emitTPTPSubsumption` and `emitTPTPCoherence` into `Logic/TPTP.hs`. `Emitters.SMT` and `Emitters.TPTP` then become thin export wrappers over the logic encodings, never the other way round.
  - **Estimated effort:** Small–Medium

- [x] **P1.2: Use one SMT encoding for solving** *(verified: `-Wall -Werror`, `SolverSpec` 54/54 with `Unsat ⇒ UnsatCore` checks)*
  - **Location:** `Solver.emitSMTForConsistency`, `Emitters.SMT.emitSMTDeclarations`, `FOLTheory.buildNamedTheory`
  - **Proposed solution:** Solve with `FOLTheory` only, and add `:named` assertions as a flag on the same builder so consistency and explanation use an identical problem. Keep `emitSMTDeclarations` purely as the `-t smt` export, or regenerate it from `FOLTheory`. Add a property test: `checkConsistency r == Unsat ⇒ explainUnsat r` returns a non-empty `Core`.
  - **Estimated effort:** Medium

- [x] **P1.3: Replace the Solver operation × prover matrix with a backend record** *(verified: `-Wall -Werror`, `SolverSpec` 54/54)*
  - **Location:** `Solver.hs` (whole module)

```haskell
-- ❌ BEFORE: 4 operations × 5 provers, fallback copy-pasted 4×
checkConsistencyWithOptions opts AutoProver reg = do
    res <- runProverRawWithOptions opts AutoProver (emitSMTForConsistency reg)
    case res of
        Right out -> return (classifyConsistencyOutput out)
        Left (NotInstalled _) -> checkConsistencyWithOptions opts NativeProver reg
        Left (SolverFailed err) -> return (SolverError err)
-- ...repeated for proveSubsumption, findUnsatConcepts, explainUnsat

-- ✅ AFTER: strategy record + one generic fallback combinator
data Backend = Backend
    { beName        :: String
    , beConsistency :: SolverOptions -> Registry -> IO (Either RunFailure SolverResult)
    , beSubsumption :: SolverOptions -> Registry -> Name -> Name -> IO (Either RunFailure SubsumptionResult)
    , beCoherence   :: SolverOptions -> Registry -> IO (Either RunFailure [Name])
    , beExplain     :: SolverOptions -> Registry -> IO (Either RunFailure Explanation)
    }

backends :: Prover -> [Backend]          -- AutoProver = [z3, cvc5, vampire, native]
backends AutoProver = [z3Backend, cvc5Backend, vampireBackend, nativeBackend]
backends p          = [backendFor p]

firstInstalled :: [a -> IO (Either RunFailure b)] -> a -> IO (Either RunFailure b)
firstInstalled [] _ = pure (Left (NotInstalled "no backend available"))
firstInstalled (f:fs) x = f x >>= \r -> case r of
    Left (NotInstalled _) -> firstInstalled fs x
    other                 -> pure other
```
  - **Also:** Collapse the `x`/`xWith`/`xWithOptions` triples into one function taking a `SolverConfig { prover, options }`. Keep the old names as deprecated aliases for a release.
  - **Estimated effort:** Medium

- [x] **P1.4: Add an application-service layer (`Pipeline.hs`)** *(implemented: `Pipeline.hs`, `app/Main.hs`, `src/REPL.hs`, `test/PipelineSpec.hs`; build/test in progress)*
  - **Problem:** CLI (`Loader` → `lintRegistryDiagnosticsWithSource`), REPL, and LSP (`parse parseRegistry` + `loadDocumentImports` + `lintRegistryFindings`) each build the pipeline differently, so behaviour drifts. For example, the LSP collects import errors as notifications while the CLI aborts on them.
  - **Proposed solution:**

```haskell
data Project = Project { prjRegistry :: Registry, prjSources :: SourceTable, prjIR :: ModelIR }
data LoadOptions = LoadOptions { loLibPaths :: [FilePath], loFreeConstants :: Bool, loInMemory :: Maybe (FilePath, Text) }

loadProject    :: LoadOptions -> IO (Either [Diagnostic] Project)   -- parse + imports + dedupe + compile once
lintProject    :: Project -> [Diagnostic]
emitProject    :: Target -> EmitOptions -> Project -> [(FilePath, String)]
solveProject   :: SolverConfig -> Project -> IO SolveReport
```
  Change `Target.targetEmit` to take `Project`, so `ModelIR` is computed once rather than once per emitter plus once per warning.
  - **Estimated effort:** Medium–Large (mechanical but wide)

- [ ] **P1.5: Split `LSP.hs` and use a real JSON parser**
  - **Proposed solution:** Split into `LSP/Transport.hs` (framing, send lock), `LSP/Protocol.hs` (aeson `FromJSON` request types), `LSP/Documents.hs` (store and incremental sync), `LSP/Features/{Hover,Completion,Definition,Rename,SemanticTokens}.hs`, and `Format.hs` (the formatter is not LSP-specific and could back a `ontologic fmt` subcommand). Adopting `aeson` costs one Stackage dependency and removes about 120 lines of hand-written JSON helpers plus the key-order bug class. Pass `SolverOptions` (with a default timeout) to async commands.
  - **Estimated effort:** Large (the existing LSPSpec gives a good safety net)

- [x] **P1.6: Enforce warnings in `package.yaml`** *(verified: `-Wall -Werror`, clean build with `app/Main.hs`)*
  - **Location:** `package.yaml`. AGENTS.md already claims this.
  - **Proposed solution:** Add the block below, and move `src/Main.hs` to `app/Main.hs` so the executable links the library instead of recompiling it:
    ```yaml
    ghc-options:
      - -Wall
      - -Werror=incomplete-patterns
      - -Werror=incomplete-uni-patterns
    ```
  - **Estimated effort:** Small

### Phase P2: Maintainability, Type Tightening & Testability

- [ ] **P2.1: One `Diagnostic` type** (`severity`, `code`, `SourcePos`, `message`) produced by Parser, Loader and Linter, and rendered by CLI (GCC format), LSP (JSON) and REPL. This replaces `lintRegistryDiagnostics*` versus `lintRegistryFindings*`.
- [ ] **P2.2: CLI as optparse subcommands**: `ontologic lint|emit <target>|solve|cnf|repl|lsp`, with a `Command` ADT instead of the 19-field `Args` and 8-argument `processTarget`. Send errors to `stderr`, reject an invalid `--neo4j-edition` instead of defaulting silently, and catch `writeFile` failures. Keep the old flags as aliases.
- [ ] **P2.3: Table-driven REPL**: split the 163-line `evalREPLCommand` into `[(String, Args -> REPLState -> IO (REPLState, String))]`. This should raise REPL coverage from 56%.
- [ ] **P2.4: Move non-AST code out of `OntoLogic.hs`**: `SolverResult`/`SubsumptionResult` → `Solver/Types.hs`; `resolveIri`/`resolveBaseIri` → `Emitters/Rdf.hs` (shared by OWL and SHACL); `sanitizeIdent`/`escapeTargetString` → `Naming.hs`; constraint extraction → `IR.hs`.
- [ ] **P2.5: Indexed registry**: build `Map Name (Maybe Name)` for parents, and an axiom index by head concept, once in `Pipeline`. Keep the list fields for deterministic output order. Measure `compileRegistry` on the largest stdlib ontology before and after.
- [ ] **P2.6: Remove partial functions**: Tableau `selectNextFormula` → `Maybe`; `NE.head` and `head` usages in LSP and REPL become pattern matches.
- [ ] **P2.7: Robust solver-output parsing**: one `parseVerdicts :: String -> [Verdict]` that tokenises s-expression output, used by every classifier. Fixture-test it against real Z3, CVC5 and Vampire transcripts kept in `test/fixtures/`.
- [ ] **P2.8: Native subsumption countermodel**: run the tableau on `theory ∪ negGoal`, or label the output "goal-only witness" so it is not presented as a model of the ontology.

### Phase P3: Future-Proofing & Extensibility

- [ ] **P3.1: `SExpr` ADT for SMT-LIB2** (`data SExpr = Atom Symbol | List [SExpr]`, with a validated `Symbol`). FOLTheory builds terms rather than strings, which makes duplicate-declaration checks and symbol validation structural.
- [ ] **P3.2: Emitter contract tests**: every target runs the same corpus and checks that output loads downstream (`javac`, `rustc --emit=metadata`, `z3 -in`, `rapper`/`pyshacl`, `cypher-shell --dry-run` where available). This extends the existing Java smoke test.
- [ ] **P3.3: Incremental and parallel reasoning**: run native per-concept coherence with `mapConcurrently`, bounded by `-N`. Cache `Project` per document version in the LSP so hover and tokens stop re-running `compileRegistry`.
- [ ] **P3.4: Structured telemetry**: put a `--log-format=json` option in front of `putStrLn`, for CI consumers of `solve` output.

---

## 5. Security & Robustness Recommendations

### 5.1 Attack Surface & Input Validation Audit
- **Boundary validation:**
  - `.logic` files are the primary untrusted input. The Megaparsec grammar is strict, but identifier sanitisation is incomplete (P0.2): generated file names come from ontology names, and `/` in a name currently creates nested paths. Path traversal via `..` is neutralised only incidentally, because `.` → `_`. Add an explicit `takeFileName` guard.
  - **Imports** accept absolute paths and arbitrary relative paths ([Loader.hs#L82-L93](file:///Users/billsommers/src/OntoLogic/src/Loader.hs#L82-L93)), and parse errors echo file content (`errorBundlePretty`). That is fine for a local CLI. If OntoLogic is ever run as a service on uploaded ontologies, add a `--sandbox-imports` mode that restricts resolution to the lib paths.
  - The **search path includes `.`** (last), so the CWD can supply imports. It cannot shadow the stdlib (good ordering), but document it.
  - **Process execution** uses `readProcessWithExitCode` / `callProcess` with argument lists and no shell, and solver input goes over stdin. ✅ No injection vector found. Solver runs have no default timeout in the LSP (§3.3), which leaves a local DoS vector.
- **Authentication & authorization:** Not applicable (local CLI and stdio LSP). The LSP trusts its client for file URIs, which is standard.
- **State & data protection:** No secrets, network services or persistence in the Haskell code. Generated-code string escaping exists (`escapeTargetString`), but `--java-package` is interpolated without validation. It is user-controlled, so low risk, but validate it against `[a-z_][a-z0-9_]*(\.[a-z_][a-z0-9_]*)*`.

### 5.2 Dependency & Supply Chain Integrity
- **Vulnerabilities:** The Haskell dependencies are minimal and pinned via `stack.yaml.lock`. There is also a Gradle build (`models-java`, `app-java`) and a `requirements.txt` (Python, `Dockerfile.python`). None were audited in this review.

### 5.3 Next Action: Recommended Security Auditing
> [!IMPORTANT]
> To run a dedicated security evaluation on this codebase:
> - **In Claude Code / Antigravity**: Run `/security-scan` or `/security-evaluate` (covers the Python and Java surfaces), and the `dependency-audit` skill for Gradle and pip.
> - **In Terminal / CLI**: `pip-audit -r requirements.txt`, `./gradlew dependencyCheckAnalyze` (OWASP plugin), or `trivy fs .`.
> - **Automated Remediation**: Run `/security-remediate` to patch identified CVEs and insecure patterns.

---

### Appendix A: Method
- **Module inventory:** `wc -l` over `src/`, `app-lsp/` and `test/` (17,474 LOC total, including tests).
- **Import graph:** internal `import` lines extracted per module (§3.1); cycles checked by inspection.
- **Function sizes:** distance between consecutive top-level signatures (approximate).
- **Coverage:** taken from `docs/TEST_COVERAGE.md` (HPC, commit `d73b791`); not re-run.
- **Not done:** no build or test run (`stack` unavailable in the review shell), and no graph tooling (see header).
