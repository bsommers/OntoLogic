milestone: v1.7.0
milestone_name: Canonical Clausal Normal Form (CNF) & Native First-Order Prover Engine

# Project State

- **Current Release**: v1.6.0 (v1.7.0 complete, awaiting release)
- **Status**: Stable / All Gates Green
- **Last Verified Commit**: `8306a4e` on `main`
- **Test Suite Status**: 583 examples, 0 failures (All Green)
- **Completed v1.7.0 Features**:
  1. Canonical Clausal Normal Form (CNF) IR & 7-Stage Clausification Pipeline (`src/IR/CNF.hs`, `src/IR/Clausify.hs`, PR #73)
  2. First-Order Unification Engine with Robinson MGU, Occurs-Check & Subsumption (`src/Prover/Unification.hs`, PR #74)
  3. Native Ordered Resolution Prover Engine with Given-Clause Loop & Proof Tracing (`src/Prover/Resolution.hs`, PR #75)
  4. Analytic Semantic Tableaux & Countermodel Generation Engine (`src/Prover/Tableau.hs`, PR #76)
  5. Zero-Dependency Solver Fallback & CLI Integration (`src/Solver.hs`, `src/REPL.hs`, `src/Main.hs`, PR #77)
  6. Verification & Benchmarking (`test/NativeProverSpec.hs`, `test/IndustrialBenchmarkSpec.hs`, `docs/benchmarks/v1.7.0-native-prover-benchmarks.md`)
- **Next Task**: Milestone v1.7.0 Release or Milestone v1.8.0 (CLIF Interop FOL Port)
- **Active Plan**: [`docs/superpowers/plans/2026-10-01-canonical-cnf-and-native-prover.md`](../docs/superpowers/plans/2026-10-01-canonical-cnf-and-native-prover.md)
- **Resume File**: `.planning/ROADMAP.md`
