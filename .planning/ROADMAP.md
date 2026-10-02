# OntoLogic Milestone Roadmap

## Milestone History

### v1.0.0 — Foundations & Multi-Target Transpiler
- AST, Parser, and Linter foundations
- Initial multi-target emitters (Java, Python, Rust, Go, TypeScript/Zod, Cypher, OWL, SHACL, SMT-LIB2, D2, Mermaid)
- Basic SMT solver bridge with Z3

### v1.1.0 — CCO/DSF Alignment & Conditional Validation
- Alignment of Common Core Ontologies (CCO) and Dark Software Factory (DSF) domain
- Morphisms plant reference implementation
- Conditional constraint validation parity across target emitters

### v1.1.1 — AST SourcePos Diagnostics & Autonomous AI Ontology
- GCC/Rust-style `file:line:col` compiler diagnostics with `SourceTable`
- Autonomous AI and swarm intelligence domain ontology grounded in BFO/CCO realism

### v1.2.0 — Software Systems Ontology & SMT Coherence
- Software engineering & systems programming standard library ontology (`software_systems.logic`)
- Cardinality bounds (`1..1`, `0..1`, `0..*`, `1..*`) and property defaults
- SMT proof inspection and unsatisfiable concept isolation

### v1.3.0 — LSP SMT Diagnostics, REPL Proof Inspection, Protobuf & C++, and Multi-Emitter Parity
- LSP SMT code actions (`ontologic.solve`, `ontologic.explainUnsat`, `ontologic.inspectModel`)
- Interactive REPL proof inspection (`:explain`, `:model`)
- Protobuf v3 (`Protobuf.hs`) and C++20 (`Cpp.hs`) code generators
- VS Code extension v1.3.0 integration
- Codebase-wide review remediation (string escaping, Neo4j optionality, GraphQL nullability, Go/Rust constraint types, JSON Schema & OpenAPI 3.1 collections & required arrays, OWL ranges, linter contradiction coverage)

### v1.4.0 — FOL Language Completeness, Many-Sorted SMT Theory & Compiler Transparency
- Function terms ($f(t)$), typed literals, built-in equality ($t_1 = t_2, t_1 \neq t_2$), and $\top$/$\bot$ truth constants
- Multi-arity relations ($n \ge 3$), native SMT-LIB2 `:named` unsat cores, and sort partitioning
- Unmapped axiom diagnostic warnings (`--warn-unmapped`), Neo4j community/enterprise flag, emitter formatting
- Embedded propositional SAT engine in `Linter.hs`, async LSP SMT execution with cancellation, incremental document sync

### v1.5.0 — Tech Debt Remediation & Sort-Aware Quantifiers
- Sort-aware typed quantifiers in `FOLTheory.hs` emitting guarded forms for concept sorts
- User-defined unary and n-ary predicate translation and uninterpreted function declarations
- DPLL dead-code resolution in `Linter/SAT.hs` with involved clause origin tracing
- Replaced $O(n^2)$ `nub` with $O(n \log n)$ `nubOrd` across compiler AST and emitters
- Target-level unmapped axiom comment formatting across all 14 emitters

### v1.5.1 — Review Findings Remediation & Changelog Backfill
- Sound user predicate classification in `makeEnv` with `up_` prefix and clash prevention
- Sound propositional abstraction: single existential checking with universals
- Centralized emitter comment decoration via `Targets.withWarning`
- Java unmapped warnings consolidated into `package-info.java`
- Historical `CHANGELOG.md` created and retroactively linked to all release tags

### v1.5.2 — Review Remediations: FOL Sort Safety & SAT Soundness
- Enforced strict Entity-sort argument validation on user predicate applications during translation
- Fixed multi-variable existential propositional abstraction to avoid false-positive contradictions
- Go emitter full string escaping (`escapeTargetString`) for multiline constraint descriptions
- Shorthand property equality and comparison variable shadow guards (`prop notElem bound`)
- CRLF line comment normalization in `IR.hs`

### v1.6.0 — Automated Theorem Prover (ATP) Expansion, Relational DDL & LSP Modernization
- **Vampire Prover Bridge & TPTP Emitter**: Full First-Order Form (FOF) translation, problem generation, and automated refutation theorem proving via Vampire ATP alongside Z3 and CVC5.
- **PostgreSQL / ANSI SQL DDL Target**: Strongly typed relational schema generator with tables, primary keys, foreign key inheritance, column check constraints, and junction tables.
- **LSP Language Features**: Comprehensive Language Server Protocol capabilities including semantic tokens, hover docstrings, symbol rename refactoring, and code formatting.

---

## Planned Milestones

### v1.7.0 — Canonical Clausal Normal Form (CNF) & Native First-Order Prover Engine
- **Canonical Clausal Normal Form (CNF) IR (`src/IR/CNF.hs`)**: Fourth intermediate representation level for automated first-order deduction.
- **7-Stage FOL Normalization Pipeline (`src/IR/Clausify.hs`)**: Desugaring $\to$ NNF $\to$ Variable Standardization $\to$ PNF $\to$ Outer Skolemization $\to$ Universal Dropping $\to$ Clausal Distribution.
- **Native Saturation Engine (`src/Prover/Resolution.hs`)**: Ordered resolution with positive factoring, superposition for equality, and Given-Clause (DISCOUNT) saturation loop.
- **Analytic Semantic Tableau (`src/Prover/Tableau.hs`)**: Free-variable semantic tableaux for finite model finding and human-readable counterexample generation.
- **Zero-Dependency Fallback Engine**: Register `--prover native` in `Solver.hs` as the ultimate zero-setup fallback when neither Z3, CVC5, nor Vampire are installed.
- **Plan**: Detailed specification in [`docs/superpowers/plans/2026-10-01-canonical-cnf-and-native-prover.md`](../docs/superpowers/plans/2026-10-01-canonical-cnf-and-native-prover.md).

### v1.8.0 — CLIF Interop: Port `feature/upstream-extensions` onto `main`
- **Sequencing**: Starts after v1.7.0 merges. Does not change `FOL`/`Term` constructors or touch `src/IR/` or `src/Prover/`.
- **Parser Sugar (`src/Parser.hs`)**: n-ary `and`/`or` desugared to right-nested binary (`(and)` → `Top`, `(or)` → `Bottom`), `if` as an alias of `implies`, zero-arity function terms `(f)`.
- **Declared Individuals & Free Constants (`src/FOLTheory.hs`)**: `(def-individual <name> [<concept>])` declared as SMT/TPTP constants, so axioms that mention them are no longer skipped as `"unbound variable"`. 0-ary predicates declared as `Bool` constants. Undeclared free names keep their current diagnostic.
- **Optional Lexical Extensions**: `//`, `/* */`, `#| |#` comments and a wider identifier charset (deferred unless needed).
- **CLIF Interop Conformance Suite**: hand-written Apache-2.0 fixtures in `test/fixtures/clif-interop/` covering clif2OntoLogic's `ontologic-next` output. Downstream clif2OntoLogic re-pins to the `v1.8.0` tag.
- **Plan**: Detailed specification in [`docs/superpowers/plans/2026-10-01-clif-interop-fol-port.md`](../docs/superpowers/plans/2026-10-01-clif-interop-fol-port.md).
