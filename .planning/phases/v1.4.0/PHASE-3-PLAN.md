# Phase 3 Plan: Compiler Transparency & Emitter Robustness

- **Milestone**: v1.4.0
- **Phase**: 3
- **Phase Lead**: Antigravity Engine
- **Status**: Complete

---

## 1. Objectives

1. Eliminate silent dropping of non-compilable FOL axioms across 14 code and schema emitters.
2. Emit structured compiler warnings (`-Wall`, `--warn-unmapped`) when formulas cannot be represented in target models (Java, Python, Rust, Go, TypeScript, OpenAPI, JSON Schema).
3. Support Neo4j Community Edition cleanly by adding `--neo4j-edition community|enterprise` to toggle `IS NOT NULL` property constraints.

---

## 2. Work Items

### Task 3.1: Unmapped Axiom Diagnostic Warnings
- **Current Limitation**:
  In [`src/IR.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/IR.hs), complex formulas (existential quantifiers, disjunctions, multi-premise implications) that cannot be mapped into field validations or inheritance hierarchies are stored in `irUnmappedAxioms`.
  Currently, emitters discard `irUnmappedAxioms` silently, giving developers false confidence that all invariants are enforced in generated code.
- **Specification**:
  1. Add warning diagnostic module or pass:
     ```haskell
     warnUnmappedAxioms :: IR -> [CompilerWarning]
     ```
  2. In CLI (`src/CLI.hs`):
     Support `--warn-unmapped` (default on in CLI compiler):
     Format GCC/Rust-style compiler warnings:
     `model.logic:24:5: warning: [WUnmappedAxiom] Axiom cannot be compiled to Java POJO constraints; ignored during code generation.`
  3. In Emitters:
     Insert explicit warning comments in emitted source files:
     `// UNMAPPED ONTOLOGICAL INVARIANT: (forall (x) ...)`
- **Files**:
  - [`src/IR.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/IR.hs)
  - [`src/CLI.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/CLI.hs)
  - [`src/LSP.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/LSP.hs)
  - Target emitters in [`src/Emitters/`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Emitters/)

### Task 3.2: Neo4j Community vs. Enterprise Edition Support
- **Current Limitation**:
  `constraints.cypher` emits `CREATE CONSTRAINT ... REQUIRE (p IS NOT NULL)`.
  This syntax fails on Neo4j Community Edition (property existence constraints require Neo4j Enterprise).
- **Specification**:
  1. Add CLI option: `--neo4j-edition <community|enterprise>` (default: `community`).
  2. In `src/Emitters/Neo4j.hs`:
     If edition is `community`, comment out existence constraints or emit warning header.
     If edition is `enterprise`, emit full existence constraints.
  3. Update `test/Neo4jSpec.hs`.
- **Files**:
  - [`src/Emitters/Neo4j.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Emitters/Neo4j.hs)
  - [`src/CLI.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/CLI.hs)
  - [`test/Neo4jSpec.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/test/Neo4jSpec.hs)

---

## 3. Verification & Acceptance Criteria

1. CLI emits clear warning diagnostics when unmapped axioms are present.
2. Neo4j emitter in community mode generates `constraints.cypher` without unsupported `IS NOT NULL` assertions.
3. All target model compilation tests (`./gradlew :models-java:compileJava`, rustc, go, pydantic) remain green.
