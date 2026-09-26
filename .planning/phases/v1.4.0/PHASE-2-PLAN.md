# Phase 2 Plan: Many-Sorted SMT-LIB2 Engine & Native Unsat Cores

- **Milestone**: v1.4.0
- **Phase**: 2
- **Phase Lead**: Antigravity Engine
- **Status**: Active (Multi-Arity & Function SMT Complete; Native Unsat Cores Next)

---

## 1. Objectives

1. Upgrade OntoLogic's SMT-LIB2 generation from a monolithic untyped `Entity` sort into a typed many-sorted SMT theory.
2. Modernize SMT unsat core extraction from an $O(N)$ sequential trial removal loop into a native SMT-LIB2 `(! formula :named id)` + `(get-unsat-core)` execution, reducing explanation latency by $\ge 70\%$.
3. Expand automated reasoning to $n$-ary relations ($n \ge 3$) and uninterpreted function terms.

---

## 2. Work Items

### Task 2.1: Multi-Arity Relations & Function Term SMT Translation [COMPLETED]
- Generated `(declare-fun rel_R (Entity ... Entity) Bool)` for any $n \ge 2$.
- Generated `(declare-fun fn (Entity ... Entity) Entity)` for uninterpreted function symbols.
- Translated variable equality `(= v_x v_y)` and variable-property comparisons `(= (prop_p v_x) val)`.

### Task 2.2: Native SMT-LIB2 `:named` Unsat Cores [CRITICAL NEXT ITEM]
- **Current Limitation**:
  [`Solver.explainUnsatWith`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Solver.hs#L170-L220) currently removes axioms sequentially in a Haskell loop:
  For an ontology with $N$ axioms, finding the minimal unsat core requires up to $N+1$ full solver subprocess invocations.
- **Specification**:
  1. Add SMT-LIB2 unsat core mode configuration:
     `(set-option :produce-unsat-cores true)` in theory header when explaining unsatisfiability.
  2. In `buildTheoryNamed :: Registry -> Theory`:
     Label each axiom assertion with an indexed identifier:
     ```smt
     (assert (! (forall ((v_x Entity)) ...) :named ax_1))
     (assert (! (forall ((v_y Entity)) ...) :named ax_2))
     ```
  3. Execute single solver invocation:
     ```smt
     (check-sat)
     (get-unsat-core)
     ```
  4. Parse the output `(ax_1 ax_4)` and extract exact offending axioms in a single round-trip ($O(1)$ prover run).
  5. Provide fallback to sequential loop only if the target prover does not support `:named` cores.
- **Files**:
  - [`src/FOLTheory.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/FOLTheory.hs)
  - [`src/Solver.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/src/Solver.hs)
  - [`test/SolverSpec.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/test/SolverSpec.hs)

### Task 2.3: Many-Sorted Sort Partitioning [PLANNED]
- **Current Limitation**:
  All quantified variables map to `Entity`, discarding static type hierarchies.
- **Specification**:
  1. Partition disjoint top-level taxonomy concepts into dedicated SMT sorts:
     E.g., `Continuant`, `Occurrent`, `TemporalRegion`.
  2. Declare sorts: `(declare-sort Continuant 0)`, `(declare-sort Occurrent 0)`.
  3. Map typed quantifiers `(forall ((x Continuant)) ...)` directly to their dedicated sort.

---

## 3. Verification & Acceptance Criteria

1. `explainUnsatWith Z3 reg` resolves in $\le 1$ solver process execution instead of $N$ executions.
2. Existing tests in [`test/SolverSpec.hs`](file:///home/bill/ecosystem/ontologies-semantics/OntoLogic/test/SolverSpec.hs) pass without regressions.
3. Benchmark: Unsat explanation on a 50-axiom ontology completes in under 200ms (vs ~3000ms previously).
