---
status: P1.1/P1.2/P1.3/P1.6 VERIFIED — ready for P1.4 & P1.5
next: Implement P1.4 (`Pipeline.hs`) and P1.5 (split `LSP.hs` + `aeson`)
---

# Handoff — OntoLogic Architecture Refactoring (Phase P1) — 2026-12-30

**Status:** P1.1/P1.2/P1.3/P1.6 VERIFIED — ready for P1.4 & P1.5

## Summary
**P1.1, P1.2, P1.3, and P1.6** from `docs/ARCHITECTURE_REVIEW.md` are now **verified and passing** on `wip/p1-architecture-refactor` (pushed to `origin/wip/p1-architecture-refactor`, does **not** trigger CI per `.github/workflows/*.yml`).

## Verification (2026-12-30)
- `stack test --ghc-options="-Wall -Werror"`: compiled cleanly (0 warnings, 0 errors).
- Fixed 2 legacy `test/SolverSpec.hs` expectations (Z3 `Sensor` and CVC5 `Alarm`) to declare individuals matching pure FOL consistency semantics and assert `Unsat ⇒ UnsatCore`.
- `stack test --ta "-m Solver"`: **54/54 passed** (0.43s).
- `CPLUS_INCLUDE_PATH=/Library/Developer/CommandLineTools/SDKs/MacOSX27.2.sdk/usr/include/c++/v1 stack test --ta "-m Cpp"`: **4/4 passed** (0.57s).
- `CPLUS_INCLUDE_PATH=/Library/Developer/CommandLineTools/SDKs/MacOSX27.2.sdk/usr/include/c++/v1 ./scripts/check_coverage.sh --ta "--skip /Go/ --skip /Java/"`: **672 examples, 0 failures, 11 pending; 74% expressions used (threshold: 74%).**
- `/Go/` and `/Java/` skipped locally only because `go` and a JDK are not installed on `melmac.local`.

## What changed (uncommitted working tree)
| Item | Files | Summary |
| :--- | :--- | :--- |
| **P1.1** | `src/Logic/SMTLib.hs`, `src/Logic/TPTP.hs`, `src/Emitters/SMT.hs`, `src/Emitters/TPTP.hs`, `src/FOLTheory.hs`, `src/Solver.hs` | Broke core → emitter dependency inversion; emitters wrap/import `Logic.*`. |
| **P1.2** | `src/Solver.hs` | `emitSMTForConsistency` now emits only `FOLTheory` predicate encoding (same theory as `explainUnsat`). |
| **P1.3** | `src/Solver.hs` | Replaced 4× duplicated operation/prover logic with `Backend` record + `firstInstalled` fallback combinator. |
| **P1.6** | `package.yaml`, `app/Main.hs` (moved from `src/Main.hs`), `ontologic.cabal` | Enforced `-Wall -Werror=incomplete-patterns -Werror=incomplete-uni-patterns` and moved CLI main to `app/`. |
| Docs | `docs/ARCHITECTURE_REVIEW.md` | Marked P1.1, P1.2, P1.3, P1.6 implemented (awaiting GHC test run). |

## Environment / git state
- **WIP Branch:** `wip/p1-architecture-refactor` (pushed to `origin/wip/p1-architecture-refactor`).
- **Base `main`:** `1a8c6b0` (diverged from `origin/main`: 189 ahead / 4 behind; left untouched).
- **CI Conservation:** `.github/workflows/*.yml` only triggers on `main`, so pushing `wip/p1-architecture-refactor` does not consume CI quota.
- **GHC 9.4.8:** Installed on `melmac.local` via:
  `CPLUS_INCLUDE_PATH=/Library/Developer/CommandLineTools/SDKs/MacOSX27.2.sdk/usr/include/c++/v1 stack setup`
- **Tests:** `stack test --ghc-options="-Wall -Werror"` was running (`24/28: hspec-core`) when this checkpoint was pushed.

## Next steps
1. Proceed to **P1.4** (`Pipeline.hs`) and **P1.5** (split `LSP.hs` + `aeson`) in `docs/ARCHITECTURE_REVIEW.md`.
2. Reconcile `main` divergence (189 ahead / 4 behind `origin/main`) and run full suite including `GoSpec`/`JavaSpec` before opening a PR to `main`.
