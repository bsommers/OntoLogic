# Milestone v1.4.0: FOL Language Completeness, Many-Sorted SMT Theory & Compiler Transparency

- **Target Version**: v1.4.0
- **Milestone Lead**: Antigravity Engine
- **Status**: In Progress (Phases 1 & 2 Core Complete, 400 Tests Passing)
- **Reference Plan**: [`docs/plans/2026-09-26-fol-completeness-and-tech-debt-plan.md`](../../../docs/plans/2026-09-26-fol-completeness-and-tech-debt-plan.md)
- **Baseline Verification**: `stack test --ghc-options="-Wall -Werror"` (400 examples, 0 failures)

---

## 1. Executive Summary & Architectural Scope

Milestone v1.4.0 resolves the semantic and theoretical gap between OntoLogic's S-expression syntax and formal First-Order Logic with Equality ($\mathcal{L}_{\text{FOL}}^{=}$), upgrades external SMT theorem proving to native many-sorted theories and SMT-LIB2 unsat cores, establishes compiler transparency for unmapped formulas in downstream code generators, and hardens the LSP/REPL developer loop.

```mermaid
flowchart TD
    subgraph P1["Phase 1: Formal Logic Foundations"]
        P1A["AST: Top, Bottom, Eq, Apply, TypedQuant [DONE]"]
        P1B["Parser: (= t1 t2), (!= t1 t2), multi-arity def-relation [DONE]"]
        P1C["AST Sub-Node SourcePos Annotations [PLANNED]"]
    end

    subgraph P2["Phase 2: Many-Sorted SMT & Unsat Cores"]
        P2A["Multi-Arity Relations & Function Term SMT Translation [DONE]"]
        P2B["Native SMT-LIB2 :named Unsat Cores (:named ax_N) [PLANNED]"]
        P2C["Many-Sorted Domain Sort Partitioning [PLANNED]"]
    end

    subgraph P3["Phase 3: Compiler Transparency & Emitter Parity"]
        P3A["CLI Unmapped Axiom Diagnostic Warnings (--warn-unmapped) [PLANNED]"]
        P3B["Neo4j --neo4j-edition community|enterprise Flag [PLANNED]"]
        P3C["Emitter Pretty-Printing Modernization [PLANNED]"]
    end

    subgraph P4["Phase 4: IDE Experience & Embedded SAT Linter"]
        P4A["Embedded Propositional SAT Engine in Linter.hs [PLANNED]"]
        P4B["Async LSP SMT Prover Worker with Cancellation [PLANNED]"]
        P4C["Incremental LSP Text Document Synchronization [PLANNED]"]
    end

    P1 --> P2
    P2 --> P3
    P3 --> P4
```

---

## 2. Phase-by-Phase Execution Plan

### Phase 1: Formal Logic Foundations & AST Modernization
**Status**: 85% Complete (Core AST, Parser, Linter, and SMT integration complete in commit `68ab7b8`).

- [x] **Task 1.1: Core AST Expansion** ([`src/OntoLogic.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/OntoLogic.hs)):
  - Added `Top`, `Bottom`, `Eq Term Term`, `TypedForAll Name Name FOL`, `TypedExists Name Name FOL` to `FOL`.
  - Added `Apply Name [Term]` to `Term`.
  - Added `relSignature :: [Name]` to `RelationDef` with backward-compatible pattern synonym `pattern Relation`.
- [x] **Task 1.2: Parser S-Expression Grammars** ([`src/Parser.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Parser.hs)):
  - Parsed `(= t1 t2)`, `(!= t1 t2)`, `(eq t1 t2)`, `(ne t1 t2)`.
  - Parsed truth constants `top`, `true`, `bottom`, `false`.
  - Parsed typed quantifiers `(forall ((x Sort)) ...)` and `(exists ((x Sort)) ...)`.
  - Parsed function terms `(fn t1 t2 ...)`.
  - Parsed multi-arity `def-relation` requiring $\ge 2$ sorts.
- [ ] **Task 1.3: Recursive `SourcePos` Retention on Sub-Nodes**:
  - *Problem*: `SourceTable` only indexes top-level forms (`concept:C`, `property:P`, `axiom:A`). Sub-formulas lose line/col metadata.
  - *Implementation*: Introduce `data Loc a = Loc SourcePos a` or `AnnFOL SourcePos FOL` to preserve precise token coordinates for fine-grained LSP diagnostics and compiler errors.
  - *Files*: [`src/OntoLogic.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/OntoLogic.hs), [`src/Parser.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Parser.hs), [`src/LSP.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/LSP.hs).

---

### Phase 2: Many-Sorted SMT-LIB2 Engine & Native Unsat Cores
**Status**: 60% Complete (Multi-arity relations and function term declarations complete).

- [x] **Task 2.1: Multi-Arity Predicates & Function Terms in SMT** ([`src/FOLTheory.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/FOLTheory.hs)):
  - Generated `(declare-fun rel_R (Entity ... Entity) Bool)` for any $n \ge 2$.
  - Generated `(declare-fun fn (Entity ... Entity) Entity)` for uninterpreted function symbols.
  - Translated variable-variable equality `(= v_x v_y)` and variable-property comparisons `(= (prop_p v_x) val)`.
- [ ] **Task 2.2: Native SMT-LIB2 Named Unsat Cores**:
  - *Problem*: [`Solver.explainUnsatWith`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Solver.hs#L170-L220) currently removes axioms sequentially in an $O(N)$ Haskell loop, executing $N$ full solver runs.
  - *Implementation*:
    1. Set `(set-option :produce-unsat-cores true)` in SMT preamble.
    2. Tag every axiom assertion with SMT-LIB2 named annotations: `(assert (! <formula> :named ax_<index>))`.
    3. On `unsat`, invoke `(get-unsat-core)` in the same solver session to receive the minimal conflicting axiom identifiers directly from Z3/CVC5 in a single step ($O(1)$ prover invocations).
    4. Map returned `ax_<index>` names back to ontology source axioms and line numbers.
  - *Files*: [`src/FOLTheory.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/FOLTheory.hs), [`src/Solver.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Solver.hs), [`test/SolverSpec.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/test/SolverSpec.hs).
- [ ] **Task 2.3: Many-Sorted Sort Partitioning**:
  - *Problem*: All variables currently map to `Entity`, discarding type hierarchies during SMT solving.
  - *Implementation*: Partition declared concepts into distinct SMT sorts where concepts belong to mutually exclusive BFO branches (e.g. `Continuant` vs `Occurrent`), emitting sort subtyping assertions or dedicated sorts for high-cardinality disjoint branches.
  - *Files*: [`src/FOLTheory.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/FOLTheory.hs).

---

### Phase 3: Compiler Transparency & Emitter Robustness
**Status**: Planned.

- [ ] **Task 3.1: Unmapped Axiom Diagnostic Warnings**:
  - *Problem*: When an ontology contains non-trivial FOL axioms (existentials, disjunctions, multi-variable relations), target emitters (Java, Python, Rust, Go, TypeScript) place them into `irUnmappedAxioms` and emit code without notifying the developer.
  - *Implementation*:
    1. Add compiler warning emission pass in CLI and LSP when `not (null (irUnmappedAxioms ir))`.
    2. CLI flag `--warn-unmapped` (default on in strict mode) printing GCC-style diagnostics:
       `example.logic:14:1: warning: [WUnmappedAxiom] Axiom (forall (x) (or ...)) cannot be compiled to Java annotations; skipped in target code generation.`
    3. Generate comments in emitted target code (e.g. `// UNMAPPED INVARIANT: <formatFOL ax>`).
  - *Files*: [`src/IR.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/IR.hs), [`src/CLI.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/CLI.hs), [`src/LSP.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/LSP.hs), [`src/Emitters/Java.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Emitters/Java.hs), [`src/Emitters/Python.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Emitters/Python.hs).
- [ ] **Task 3.2: Neo4j Community vs. Enterprise Edition Mode**:
  - *Problem*: Neo4j Community Edition does not support property existence constraints (`IS NOT NULL`).
  - *Implementation*:
    1. Add CLI flag `--neo4j-edition <community|enterprise>` (default: `community`).
    2. In `community` mode, wrap property existence constraints in comments or skip them in `constraints.cypher`.
    3. In `enterprise` mode, emit full `IS NOT NULL` constraints.
  - *Files*: [`src/Emitters/Neo4j.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Emitters/Neo4j.hs), [`src/CLI.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/CLI.hs), [`test/Neo4jSpec.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/test/Neo4jSpec.hs).
- [ ] **Task 3.3: Target Emitter Indentation & Formatting Hardening**:
  - *Problem*: String concatenation (`++`) in emitters risks indentation drift across complex nested structures.
  - *Implementation*: Standardize emitter output blocks with structured combinators, validating syntax across all 16 emitters.
  - *Files*: [`src/Emitters/*.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Emitters/).

---

### Phase 4: IDE Experience & Embedded SAT Linter
**Status**: Planned.

- [ ] **Task 4.1: Embedded Propositional SAT Engine in Linter**:
  - *Problem*: [`Linter.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Linter.hs) only detects syntactic contradictions ($P$ and $\neg P$). Transitive contradictions ($A \to B, B \to C, A \land \neg C$) are missed without running an external SMT solver process.
  - *Implementation*:
    1. Implement lightweight DPLL / Horn resolution engine directly in Haskell in [`src/Linter/SAT.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Linter/SAT.hs).
    2. Convert ground propositional clauses from axioms and concept taxonomies into CNF.
    3. Run in-memory SAT solve during AST linting phase in under 1 millisecond, reporting contradiction chains directly in editor squigglies without spawning Z3.
  - *Files*: [`src/Linter.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Linter.hs), new `src/Linter/SAT.hs`, [`test/LinterSpec.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/test/LinterSpec.hs).
- [ ] **Task 4.2: Asynchronous LSP SMT Worker Thread**:
  - *Problem*: `ontologic.solve` blocks the LSP JSON-RPC event loop during expensive quantifier reasoning.
  - *Implementation*:
    1. Spawn async worker thread (`forkIO`) for solver execution.
    2. Handle `$/cancelRequest` from LSP client, killing external Z3/CVC5 sub-processes immediately if user edits buffer or cancels.
    3. Stream progress notifications via `window/workDoneProgress`.
  - *Files*: [`src/LSP.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/LSP.hs).
- [ ] **Task 4.3: Incremental Document Synchronization in LSP**:
  - *Problem*: `TextDocumentSyncKind.Full` forces full file reserialization and reparsing on every keystroke.
  - *Implementation*: Support `TextDocumentSyncKind.Incremental`, updating character ranges using text rope structures for snappy editing on $10\text{k}+$ line enterprise ontologies.
  - *Files*: [`src/LSP.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/LSP.hs).

---

## 3. Work Breakdown Structure & Sprint Tracking

| Task ID | Phase | Component | Description | Priority | Est. Effort | Dependencies | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **T1.1** | Phase 1 | AST | `Top`, `Bottom`, `Eq`, `Apply`, `TypedQuant` | High | 4h | None | **DONE** |
| **T1.2** | Phase 1 | Parser | S-expression grammar & backward compatibility | High | 4h | T1.1 | **DONE** |
| **T1.3** | Phase 1 | AST | Sub-node `SourcePos` preservation | Medium | 6h | T1.1 | **Ready** |
| **T2.1** | Phase 2 | SMT | Multi-arity relations & function terms | High | 6h | T1.2 | **DONE** |
| **T2.2** | Phase 2 | Solver | Native SMT-LIB2 `:named` unsat cores | Critical | 6h | T2.1 | **Ready** |
| **T2.3** | Phase 2 | SMT | Disjoint branch sort partitioning | Medium | 8h | T2.1 | **Ready** |
| **T3.1** | Phase 3 | CLI/Emitters| Unmapped axiom diagnostic warnings | High | 6h | T1.1 | **Ready** |
| **T3.2** | Phase 3 | Emitters | Neo4j community/enterprise CLI flag | Medium | 3h | None | **Ready** |
| **T3.3** | Phase 3 | Emitters | Emitter code formatting review | Low | 4h | T3.1 | **Ready** |
| **T4.1** | Phase 4 | Linter | Embedded DPLL/Horn SAT engine | High | 10h | T1.1 | **Ready** |
| **T4.2** | Phase 4 | LSP | Async SMT worker with cancellation | High | 8h | T2.2 | **Ready** |
| **T4.3** | Phase 4 | LSP | Incremental document sync | Medium | 6h | None | **Ready** |

---

## 4. Verification Gate & Quality Control

### Local Pre-Commit Verification Gate
Every step and PR must strictly satisfy:
```bash
# 1. GHC Build & Test with Zero Warnings
stack test --ghc-options="-Wall -Werror"

# 2. Jakarta Bean Validation Smoke Test
./gradlew :models-java:compileJava

# 3. Reference Example Artifact Sync
./scripts/regenerate_examples.sh
git diff --exit-code examples/
```

### CI Quota Conservation
- Zero intermediate commits pushed to remote.
- All testing and linter runs performed in local container/shell before push.
- Milestone release tagged as `v1.4.0` only when all 4 phases pass full verification gates.
