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

---

## Planned Milestones

### v1.4.0 — FOL Language Completeness & SMT Theory Expansion
- *Plan*: [`docs/plans/2026-09-26-fol-completeness-and-tech-debt-plan.md`](../docs/plans/2026-09-26-fol-completeness-and-tech-debt-plan.md)
- **Phase 1: Formal Logic Foundations**: Function terms ($f(t)$), typed literals, built-in equality ($t_1 = t_2$), and $\top$/$\bot$ truth constants.
- **Phase 2: Many-Sorted SMT Theory**: Many-sorted sort partitioning, $n$-ary relations ($n \ge 3$), and native `:named` SMT unsat cores.
- **Phase 3: Compiler Transparency & Emitter Robustness**: Unmapped axiom diagnostic warnings, pretty-printer migration, Neo4j community/enterprise flag.
- **Phase 4: IDE Experience & Linter Hardening**: Async LSP SMT execution with cancellation, incremental document sync, embedded propositional SAT engine.
