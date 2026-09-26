# Phase 4 Plan: IDE Experience & Embedded SAT Linter

- **Milestone**: v1.4.0
- **Phase**: 4
- **Phase Lead**: Antigravity Engine
- **Status**: Complete

---

## 1. Objectives

1. Embed an in-memory propositional SAT / Horn resolution solver into `Linter.hs` for sub-millisecond contradiction detection during editing without requiring external SMT processes.
2. Prevent LSP thread freezing during long SMT reasoning queries by moving solver execution into an asynchronous background worker with client cancellation token support.
3. Upgrade `ontologic-lsp` from `Full` to `Incremental` document synchronization.

---

## 2. Work Items

### Task 4.1: Embedded Propositional SAT Engine in Linter
- **Current Limitation**:
  [`Linter.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Linter.hs) currently only performs simple pairwise pattern matching for identical predicates and their negation ($P$ and $\neg P$).
  Transitive contradictions (e.g., $A \to B$, $B \to C$, $A$, $\neg C$) go undetected until an external solver (Z3/CVC5) is explicitly triggered.
- **Specification**:
  1. Create [`src/Linter/SAT.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Linter/SAT.hs):
     - Propositional variable encoding for ground concepts and properties.
     - Clausal CNF conversion for ground Horn implications and disjointness axioms.
     - Lightweight DPLL or forward-chaining Horn resolution solver written in pure Haskell.
  2. Integrate into `lintRegistry`:
     - Run propositional check immediately on AST parse.
     - If unsatisfiable, report exact derivation chain:
       `"Semantic contradiction: Concept A implies C, but C is disjoint with A via B."`
  3. Performance target: $< 5\text{ms}$ on 10,000 axioms.

### Task 4.2: Asynchronous LSP SMT Worker with Cancellation
- **Current Limitation**:
  In [`src/LSP.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/LSP.hs), executing `ontologic.solve` runs synchronously inside the JSON-RPC message pump. If Z3 encounters an expensive quantifier loop or complex proof search, the language server hangs and stops responding to editor typing.
- **Specification**:
  1. Decouple solver commands into worker threads:
     Use `Control.Concurrent (forkIO)` with an `MVar (Maybe ProcessHandle)`.
  2. Implement LSP `$/cancelRequest`:
     When the editor sends cancellation, terminate the active Z3/CVC5 process handle immediately.
  3. Stream progress to the client using `window/workDoneProgress`.

### Task 4.3: Incremental Document Synchronization in LSP
- **Current Limitation**:
  LSP server configures `TextDocumentSyncKind.Full`, transmitting the entire source file buffer on every edit.
- **Specification**:
  1. Update capability declaration to `TextDocumentSyncKind.Incremental`.
  2. Maintain document buffer state via rope or chunked text structure.
  3. Apply range edits incrementally before invoking Megaparsec parser.

---

## 3. Verification & Acceptance Criteria

1. Embedded SAT linter detects multi-hop transitive contradictions instantly in unit tests.
2. LSP server responds to document changes while a background SMT solve is executing.
3. Cancelling a solve in the client terminates the background solver subprocess cleanly without dangling zombie processes.
