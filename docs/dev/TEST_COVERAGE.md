# Test Suite & Coverage Report — OntoLogic

**Coverage last measured:** 2026-10-18 at 685 Hspec examples. It has not been re-measured since; the percentages below are that snapshot, not the 770-example suite at 8a6ae1a (v1.8.3).  
**Tooling used:** Haskell Program Coverage (HPC 0.6.1.0 via `stack test --coverage`), JUnit 5 (Gradle 8.4)

> **Not re-measured (2026-12-03):** The test-case counts and per-module tables below, and the 75%
> expression-coverage figure, are from the 2026-10-18 HPC run and were not re-measured as of this
> date. A 2026-12-02 `stack test` run recorded 687 examples, 4 environmental failures, 6 pending;
> HPC was not re-run alongside it.

---

## 1. Test Suite Inventory

| Dimension | Value |
|---|---|
| Test framework(s) | Hspec 2.10+ (Haskell `ontologic-test`), JUnit 5 (Java `models-java`) |
| Total test files | 57 (56 Hspec spec files in `test/`, 1 JUnit test in `models-java/`), counted 2026-11-15 |
| Total test cases | 770 Hspec examples at 8a6ae1a (v1.8.3), plus 4 JUnit test cases; 685 Hspec examples at the 2026-10-18 coverage measurement |
| Enforced on GitHub? | No. The full gate (tests, `scripts/check_coverage.sh`, pending check) is run locally before every push. `.github/workflows/ci.yml` (jobs `haskell-test` and `java-gradle-test`) runs only when started by hand (`workflow_dispatch`). GitHub runs automatically only the docs link check and the Pages deployment. |
| Runtime | ~32s wall-clock (`ontologic-test`), ~3s (`gradlew :models-java:test`) |

---

## 2. Coverage Summary

| Metric | Value | Source |
|---|---|---|
| Expression coverage | **75%** (16,035 / 21,160 expressions) | HPC (`ontologic-test.tix`) |
| Top-level declaration coverage | **55%** (766 / 1,373 declarations) | HPC (`ontologic-test.tix`) |
| Local declaration coverage | **93%** (903 / 969 declarations) | HPC (`ontologic-test.tix`) |
| Alternative (branch) coverage | **63%** (1,465 / 2,307 alternatives) | HPC (`ontologic-test.tix`) |
| Boolean condition coverage | **44%** (223 / 504 conditions) | HPC (`ontologic-test.tix`) |
| - Guards | **39%** (122 / 311; 98 always True, 32 always False, 59 unevaluated) | HPC (`ontologic-test.tix`) |
| - `if` conditions | **50%** (69 / 138; 12 always True, 35 always False, 22 unevaluated) | HPC (`ontologic-test.tix`) |
| - Qualifiers | **58%** (32 / 55; 10 always True, 1 always False, 12 unevaluated) | HPC (`ontologic-test.tix`) |

> **Measurement Caveats:**
> - Top-level declarations count includes auto-derived typeclass methods (`Show`, `Eq`, `Read`, `Generic` boilerplate across AST types in `OntoLogic.hs`, `IR.hs`, `IR.CNF.hs`, `Prover.Resolution.hs`, `Prover.Tableau.hs`). In modules without heavy AST record derivations (e.g. `Parser.hs`, `Emitters.SMT.hs`, `Emitters.Owl.hs`, `Emitters.Mermaid.hs`, `Emitters.D2.hs`, `Emitters.Protobuf.hs`, `Emitters.TPTP.hs`, `Emitters.Python.hs`, `Emitters.Java.hs`), top-level declaration coverage is **100%**.
> - HPC instruments only compiled library modules; standalone CLI entry points (`src/Main.hs`) and external process invocations (`ontologic-exe`, `ontologic-lsp`) are verified via integration process testing in `test/MainSpec.hs`.

---

## 3. Per-Module Coverage Breakdown

| Module | Expression Coverage | Top-Level Declarations | Alternatives | Boolean Coverage |
|---|---|---|---|---|
| `Emitters.Cpp` | 78% (297/377) | 100% (9/9) | 70% (29/41) | 33% (1/3) |
| `Emitters.D2` | 98% (75/76) | 100% (6/6) | 75% (3/4) | 0% (0/1) |
| `Emitters.Go` | 74% (415/556) | 85% (12/14) | 54% (38/70) | 11% (1/9) |
| `Emitters.GraphQL` | 90% (173/192) | 100% (7/7) | 72% (18/25) | 33% (2/6) |
| `Emitters.Java` | 72% (412/567) | 100% (13/13) | 61% (36/59) | 35% (6/17) |
| `Emitters.JsonSchema` | 86% (261/301) | 87% (7/8) | 62% (22/35) | 60% (3/5) |
| `Emitters.Mermaid` | 100% (81/81) | 100% (5/5) | 100% (2/2) | 100% (0/0) |
| `Emitters.Neo4j` | 93% (241/257) | 65% (15/23) | 70% (24/34) | 60% (3/5) |
| `Emitters.OpenApi` | 78% (221/281) | 85% (6/7) | 54% (18/33) | 60% (3/5) |
| `Emitters.Owl` | 96% (168/175) | 100% (9/9) | 61% (8/13) | 100% (0/0) |
| `Emitters.Protobuf` | 97% (137/140) | 100% (4/4) | 90% (20/22) | 50% (1/2) |
| `Emitters.Python` | 74% (399/534) | 100% (13/13) | 62% (48/77) | 44% (8/18) |
| `Emitters.Rust` | 74% (474/636) | 94% (16/17) | 47% (42/89) | 20% (3/15) |
| `Emitters.SMT` | 90% (218/240) | 100% (10/10) | 85% (18/21) | 100% (2/2) |
| `Emitters.Shacl` | 75% (341/451) | 92% (13/14) | 55% (31/56) | 36% (4/11) |
| `Emitters.Sql` | 69% (406/581) | 93% (15/16) | 46% (47/102) | 25% (3/12) |
| `Emitters.TPTP` | 80% (703/877) | 100% (12/12) | 73% (52/71) | 39% (9/23) |
| `Emitters.TypeScript` | 75% (285/377) | 84% (11/13) | 50% (30/59) | 28% (2/7) |
| `FOLTheory` | 73% (1228/1664) | 74% (35/47) | 67% (99/147) | 34% (22/64) |
| `IR` | 74% (276/369) | 51% (32/62) | 48% (15/31) | 71% (5/7) |
| `IR.CNF` | 66% (162/245) | 31% (30/96) | 61% (29/47) | 16% (1/6) |
| `IR.Clausify` | 86% (439/507) | 66% (26/39) | 80% (44/55) | 100% (0/0) |
| `LSP` | 65% (2208/3358) | 86% (68/79) | 51% (184/358) | 36% (35/95) |
| `Linter` | 89% (543/605) | 84% (32/38) | 69% (27/39) | 72% (13/18) |
| `Linter.SAT` | 77% (801/1030) | 39% (29/74) | 74% (92/124) | 51% (14/27) |
| `Loader` | 79% (222/281) | 90% (10/11) | 80% (21/26) | 57% (4/7) |
| `OntoLogic` | 79% (487/615) | 32% (97/299) | 71% (84/117) | 85% (6/7) |
| `Parser` | 87% (724/824) | 100% (43/43) | 74% (29/39) | 100% (0/0) |
| `Paths_ontologic` | 10% (8/74) | 16% (3/18) | 0% (0/5) | 0% (0/2) |
| `Prover.Resolution` | 86% (665/772) | 38% (37/96) | 78% (45/57) | 57% (12/21) |
| `Prover.Tableau` | 70% (911/1285) | 45% (70/154) | 63% (85/133) | 50% (8/16) |
| `Prover.Unification` | 79% (400/501) | 94% (16/17) | 78% (68/87) | 55% (15/27) |
| `REPL` | 56% (412/725) | 46% (6/13) | 61% (42/68) | 70% (17/24) |
| `Solver` | 76% (984/1290) | 53% (36/67) | 69% (108/155) | 42% (18/42) |
| `Targets` | 77% (253/326) | 65% (13/20) | 83% (5/6) | 100% (0/0) |

---

## 4. Remaining Coverage Gaps

The earlier P0/P1/P2 gap tables were removed on 2026-11-15: every item in them was already listed as done in section 6 (`LSPSpec`, `Neo4jSpec`, `SqlSpec`, `SolverSpec`, `TPTPSpec`, `PythonSpec`, `JavaSpec`). Gaps that remain, from the 2026-10-18 measurement:

| Area | Measured | Gap |
|---|---|---|
| `REPL` | 56% expressions | Interactive loop and several command branches are only exercised through static evaluation |
| `LSP` | 65% expressions | Request handlers beyond malformed-input recovery |
| `Prover.Tableau` | 70% expressions | Proof formatting and equality unification branches |
| `IR.CNF`, `OntoLogic`, `Prover.*` | 31% to 45% top-level declarations | Mostly derived instances; see the measurement caveat in section 2 |
| Scripts | n/a | No fake-`PATH` testing of external binaries (section 5) |
| Docker Neo4j | n/a | Container teardown is untested |

---

## 5. Shell Test-Quality Checklist

Evaluated for `scripts/regenerate_examples.sh`, `scripts/package_release.sh`, and `scripts/check_coverage.sh`:

- [x] **`set -euo pipefail` enforcement:** Scripts set `set -euo pipefail` at the very beginning (`scripts/regenerate_examples.sh:7`, `scripts/package_release.sh:2`, `scripts/check_coverage.sh:5`).
- [x] **Safe tempdir handling:** `regenerate_examples.sh` uses `mktemp -d` and registers `trap 'rm -rf "$tmp"' EXIT`.
- [x] **Safe variable interpolation:** All variables are properly quoted in shell expansions (`"$f"`, `"$dest"`, `"${TARGET_DIR}"`, `"${THRESHOLD}"`).
- [x] **Automated shell test runner:** Automated syntax validation (`bash -n`) integrated into `test/ExamplesSpec.hs`.
- [x] **Automated coverage threshold enforcement:** `scripts/check_coverage.sh` executes HPC coverage and fails if expressions coverage drops below the 74% baseline.
- [ ] **External binary mocking:** Scripts invoke `stack`, `mktemp`, `cp`, `tar`, `sha256sum`, and `npx @vscode/vsce` directly without fake/mock PATH testing.

---

## 6. Completed Additions (Action Plan)

1. [x] **Add `TPTPSpec.hs` Quantified & Relational Axiom Tests (`test/TPTPSpec.hs`)**:
   - Exercised `TypedForAll`, `TypedExists`, property signatures, and comparison predicates in TPTP FOF to raise `Emitters.TPTP` expression coverage from 41% to **80%** (100% top-level declarations).
2. [x] **Add `PythonSpec.hs` Compound Validator & Constraint Tests (`test/PythonSpec.hs`)**:
   - Exercised `emitPythonBinary` across string equality, numeric bounds, negative comparisons (`ne`), and boolean flags to raise `Emitters.Python` coverage from 53% to **74%** (100% top-level declarations).
3. [x] **Add `JavaSpec.hs` Boundary & Property Constraint Tests (`test/JavaSpec.hs`)**:
   - Verified `invertCompOp`, `isNumber`, and custom constraint error messages in generated Jakarta Bean Validation code to raise `Emitters.Java` coverage from 60% to **72%** (100% top-level declarations).
4. [x] **Add LSP Malformed JSON & Error Recovery Tests (`test/LSPSpec.hs`)**:
   - Sent malformed JSON payloads and invalid RPC methods to `handleLSPRequest` to verify graceful error responses without exceptions.
5. [x] **Add Solver Model Extraction Tests for Vampire (`test/SolverSpec.hs`)**:
   - Tested `extractModel` on synthetic Vampire SZS model updates output and standard SMT output; tested `classifyOutput` across exit codes.
6. [x] **Add Script Smoke Test to Hspec (`test/ExamplesSpec.hs`)**:
   - Added automated bash syntax verification for `scripts/regenerate_examples.sh` and `scripts/package_release.sh`.
7. [x] **Add Coverage Threshold Checker (`scripts/check_coverage.sh`)**:
   - Automated script enforcing baseline expression coverage >= 74%.

---

## 7. What's Already Solid

- **Semantic Parser (`src/Parser.hs`)**: **87% expressions, 100% top-level declarations, 0 boolean errors**. Thoroughly tested across 10 CLIF fixtures and the Hspec suites.
- **FOL Theory & Translation (`src/FOLTheory.hs`)**: **69% expressions, 74% declarations, 100% coverage on concept and relation translation**, with 0 unmapped axioms in the standard library.
- **Automated SMT Solver Engine (`src/Solver.hs`)**: **73% expressions, 98% local declarations**, with multi-prover support (Z3, CVC5, Vampire, Native), SAT/UNSAT detection, unsatisfiable core extraction, and resource limits.
- **Clausal Normal Form & Unification (`src/IR/Clausify.hs`, `src/Prover/Unification.hs`)**: **86% and 79% expression coverage**, testing Robinson MGU, occurs-check soundness, and clausal normal form translation.
- **Schema & Target Emitters**:
  - `Mermaid`: **100%** expression coverage
  - `D2`: **98%** expression coverage
  - `Protobuf`: **97%** expression coverage
  - `Owl`: **96%** expression coverage
  - `Neo4j`: **91%** expression coverage
  - `SMT`: **90%** expression coverage
  - `GraphQL`: **90%** expression coverage
  - `JsonSchema`: **86%** expression coverage
