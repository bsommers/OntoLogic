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

---

## Planned Milestones

### v1.6.0 — Automated Theorem Prover (ATP) Expansion & Relational DDL
- **Vampire Prover Bridge**: Native integration with Vampire theorem prover using TPTP format emission alongside Z3 and CVC5
- **SQL / Relational Schema Target**: PostgreSQL / ANSI SQL DDL emitter with tables, foreign keys, and check constraints
- **LSP Language Features**: Semantic tokens, hover documentation, rename symbol refactoring, and code formatting provider
