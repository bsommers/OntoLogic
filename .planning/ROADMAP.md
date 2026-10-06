# OntoLogic Milestone Roadmap

## Milestone v1.8.0: CLIF Interop: Port `feature/upstream-extensions` onto `main` [COMPLETED]

### Phases

- [x] Phase 1: Parser Sugar (n-ary `and`/`or`, `if`, zero-arity terms `(f)`)
- [x] Phase 2: Registry Migration & Declared Individuals / Free Constants (`def-individual`, `makeEnv`, SMT/TPTP constants, 0-ary predicates)
- [x] Phase 3: Lexical Extensions & Identifier Charset
- [x] Phase 4: CLIF Interop Conformance Suite & Verification

### Phase Details

#### Phase 1: Parser Sugar (n-ary connectives, `if`, zero-arity terms)
**Goal:** `src/Parser.hs` desugars n-ary `(and ...)` and `(or ...)` to right-nested binary `And`/`Or`, accepts `if` as alias for `implies`, and allows zero-arity function terms `(f)`.
**Depends on:** none

#### Phase 2: Registry Migration & Declared Individuals / Free Constants
**Goal:** Migrate `Registry` constructors to `emptyRegistry { ... }`, add `(def-individual <name> [<concept>])`, port free constants and 0-ary predicates to `FOLTheory.hs` and `Emitters/TPTP.hs`.
**Depends on:** Phase 1

#### Phase 3: Lexical Extensions & Identifier Charset
**Goal:** Support extra comment styles (`//`, `/* */`, `#| |#`) and verify identifier character boundaries without breaking keyword semantics.
**Depends on:** Phase 2

#### Phase 4: CLIF Interop Conformance Suite & Verification
**Goal:** Hand-crafted Apache-2.0 test fixtures in `test/fixtures/clif-interop/`, `test/ClifInteropSpec.hs` covering clif2OntoLogic output, verify all existing 583+ tests remain green.
**Depends on:** Phase 3

---

<details>
<summary>Milestone History</summary>

### v1.7.0 — Canonical Clausal Normal Form (CNF) & Native First-Order Prover Engine
- Canonical CNF intermediate representation (`src/IR/CNF.hs`) and 7-stage FOL normalization pipeline (`src/IR/Clausify.hs`).
- Robinson First-Order Unification engine with occurs-check, substitution algebra, and bidirectional clause subsumption (`src/Prover/Unification.hs`).
- Native Ordered Resolution saturation engine with Given-Clause loop, positive factoring, and refutation proof tracing (`src/Prover/Resolution.hs`).
- Analytic Free-Variable Semantic Tableaux with branch closure unification and Herbrand countermodel generation (`src/Prover/Tableau.hs`).
- Zero-dependency solver fallback in `src/Solver.hs`, `--cnf` CLI flag, `:cnf` and `:prover native` REPL commands.
- Standard TPTP FOF challenge problem benchmarks and industrial ontology stress suite (`test/NativeProverSpec.hs`, `test/IndustrialBenchmarkSpec.hs`).

### v1.6.0 — Automated Theorem Prover (ATP) Expansion, Relational DDL & LSP Modernization
- **Vampire Prover Bridge & TPTP Emitter**: Full First-Order Form (FOF) translation, problem generation, and automated refutation theorem proving via Vampire ATP alongside Z3 and CVC5.
- **PostgreSQL / ANSI SQL DDL Target**: Strongly typed relational schema generator with tables, primary keys, foreign key inheritance, column check constraints, and junction tables.
- **LSP Language Features**: Comprehensive Language Server Protocol capabilities including semantic tokens, hover docstrings, symbol rename refactoring, and code formatting.

### v1.5.0 — Tech Debt Remediation & Sort-Aware Quantifiers
- Sort-aware typed quantifiers in `FOLTheory.hs` emitting guarded forms for concept sorts
- User-defined unary and n-ary predicate translation and uninterpreted function declarations
- DPLL dead-code resolution in `Linter/SAT.hs` with involved clause origin tracing
- Replaced $O(n^2)$ `nub` with $O(n \log n)$ `nubOrd` across compiler AST and emitters
- Target-level unmapped axiom comment formatting across all 14 emitters

### v1.4.0 — FOL Language Completeness, Many-Sorted SMT Theory & Compiler Transparency
- Function terms ($f(t)$), typed literals, built-in equality ($t_1 = t_2, t_1 \neq t_2$), and $\top$/$\bot$ truth constants
- Multi-arity relations ($n \ge 3$), native SMT-LIB2 `:named` unsat cores, and sort partitioning
- Unmapped axiom diagnostic warnings (`--warn-unmapped`), Neo4j community/enterprise flag, emitter formatting
- Embedded propositional SAT engine in `Linter.hs`, async LSP SMT execution with cancellation, incremental document sync

### v1.3.0 — LSP SMT Diagnostics, REPL Proof Inspection, Protobuf & C++, and Multi-Emitter Parity
- LSP SMT code actions (`ontologic.solve`, `ontologic.explainUnsat`, `ontologic.inspectModel`)
- Interactive REPL proof inspection (`:explain`, `:model`)
- Protobuf v3 (`Protobuf.hs`) and C++20 (`Cpp.hs`) code generators
- VS Code extension v1.3.0 integration

### v1.2.0 — Software Systems Ontology & SMT Coherence
- Software engineering & systems programming standard library ontology (`software_systems.logic`)
- Cardinality bounds (`1..1`, `0..1`, `0..*`, `1..*`) and property defaults
- SMT proof inspection and unsatisfiable concept isolation

### v1.1.1 — AST SourcePos Diagnostics & Autonomous AI Ontology
- GCC/Rust-style `file:line:col` compiler diagnostics with `SourceTable`
- Autonomous AI and swarm intelligence domain ontology grounded in BFO/CCO realism

### v1.1.0 — CCO/DSF Alignment & Conditional Validation
- Alignment of Common Core Ontologies (CCO) and Dark Software Factory (DSF) domain
- Morphisms plant reference implementation
- Conditional constraint validation parity across target emitters

### v1.0.0 — Foundations & Multi-Target Transpiler
- AST, Parser, and Linter foundations
- Initial multi-target emitters (Java, Python, Rust, Go, TypeScript/Zod, Cypher, OWL, SHACL, SMT-LIB2, D2, Mermaid)
- Basic SMT solver bridge with Z3

</details>
