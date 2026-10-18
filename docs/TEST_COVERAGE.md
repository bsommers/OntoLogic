# Test Suite & Coverage Report — OntoLogic

**Date:** 2026-10-18  
**Tooling used:** Haskell Program Coverage (HPC 0.6.1.0 via `stack test --coverage`), JUnit 5 (Gradle 8.5)

---

## 1. Test Suite Inventory

| Dimension | Value |
|---|---|
| Test framework(s) | Hspec 2.10+ (Haskell `ontologic-test`), JUnit 5 (Java `models-java`) |
| Total test files | 55 (54 Hspec specs in `test/`, 1 JUnit test in `models-java/`) |
| Total test cases | 623 (619 Hspec examples, 4 JUnit test cases) |
| CI-enforced? | Yes (`.github/workflows/ci.yml`, jobs `haskell-test` and `java-gradle-test`) |
| Runtime | ~37s wall-clock (`ontologic-test`), ~3s (`gradlew :models-java:test`) |

---

## 2. Coverage Summary

| Metric | Value | Source |
|---|---|---|
| Expression coverage | **71%** (15,040 / 21,160 expressions) | HPC (`ontologic-test.tix`) |
| Top-level declaration coverage | **55%** (756 / 1,373 declarations) | HPC (`ontologic-test.tix`) |
| Local declaration coverage | **91%** (887 / 969 declarations) | HPC (`ontologic-test.tix`) |
| Alternative (branch) coverage | **57%** (1,337 / 2,307 alternatives) | HPC (`ontologic-test.tix`) |
| Boolean condition coverage | **39%** (198 / 504 conditions) | HPC (`ontologic-test.tix`) |
| - Guards | **34%** (108 / 311; 91 always True, 26 always False, 86 unevaluated) | HPC (`ontologic-test.tix`) |
| - `if` conditions | **42%** (58 / 138; 12 always True, 41 always False, 27 unevaluated) | HPC (`ontologic-test.tix`) |
| - Qualifiers | **58%** (32 / 55; 10 always True, 1 always False, 12 unevaluated) | HPC (`ontologic-test.tix`) |

> **Measurement Caveats:**
> - Top-level declarations count includes auto-derived typeclass methods (`Show`, `Eq`, `Read`, `Generic` boilerplate across AST types in `OntoLogic.hs`, `IR.hs`, `IR.CNF.hs`, `Prover.Resolution.hs`, `Prover.Tableau.hs`). In modules without heavy AST record derivations (e.g. `Parser.hs`, `Emitters.SMT.hs`, `Emitters.Owl.hs`, `Emitters.Mermaid.hs`, `Emitters.D2.hs`, `Emitters.Protobuf.hs`), top-level declaration coverage is **100%**.
> - HPC instruments only compiled library modules; standalone CLI entry points (`src/Main.hs`) and external process invocations (`ontologic-exe`, `ontologic-lsp`) are verified via integration process testing in `test/MainSpec.hs`.

---

## 3. Per-Module Coverage Breakdown

| Module | Expression Coverage | Top-Level Declarations | Alternatives | Boolean Coverage |
|---|---|---|---|---|
| `Emitters.Cpp` | 74% (275/371) | 100% (9/9) | 63% (26/41) | 33% (1/3) |
| `Emitters.D2` | 98% (75/76) | 100% (6/6) | 75% (3/4) | 0% (0/1) |
| `Emitters.Go` | 71% (398/556) | 85% (12/14) | 51% (36/70) | 11% (1/9) |
| `Emitters.GraphQL` | 90% (173/192) | 100% (7/7) | 72% (18/25) | 33% (2/6) |
| `Emitters.Java` | 60% (345/567) | 84% (11/13) | 49% (29/59) | 29% (5/17) |
| `Emitters.JsonSchema` | 86% (261/301) | 87% (7/8) | 62% (22/35) | 60% (3/5) |
| `Emitters.Mermaid` | 100% (81/81) | 100% (5/5) | 100% (2/2) | 100% (0/0) |
| `Emitters.Neo4j` | 91% (236/257) | 65% (15/23) | 64% (22/34) | 40% (2/5) |
| `Emitters.OpenApi` | 78% (221/281) | 85% (6/7) | 54% (18/33) | 60% (3/5) |
| `Emitters.Owl` | 96% (168/175) | 100% (9/9) | 61% (8/13) | 100% (0/0) |
| `Emitters.Protobuf` | 97% (137/140) | 100% (4/4) | 90% (20/22) | 50% (1/2) |
| `Emitters.Python` | 53% (285/534) | 76% (10/13) | 45% (35/77) | 33% (6/18) |
| `Emitters.Rust` | 70% (444/632) | 94% (16/17) | 42% (38/89) | 20% (3/15) |
| `Emitters.SMT` | 90% (218/240) | 100% (10/10) | 85% (18/21) | 100% (2/2) |
| `Emitters.Shacl` | 68% (309/451) | 85% (12/14) | 44% (25/56) | 27% (3/11) |
| `Emitters.Sql` | 67% (391/581) | 93% (15/16) | 40% (41/102) | 8% (1/12) |
| `Emitters.TPTP` | 41% (367/877) | 91% (11/12) | 28% (20/71) | 8% (2/23) |
| `Emitters.TypeScript` | 72% (273/377) | 84% (11/13) | 47% (28/59) | 28% (2/7) |
| `FOLTheory` | 69% (1160/1664) | 74% (35/47) | 58% (86/147) | 31% (20/64) |
| `IR` | 74% (276/369) | 51% (32/62) | 48% (15/31) | 71% (5/7) |
| `IR.CNF` | 66% (162/245) | 31% (30/96) | 61% (29/47) | 16% (1/6) |
| `IR.Clausify` | 86% (439/507) | 66% (26/39) | 80% (44/55) | 100% (0/0) |
| `LSP` | 62% (2096/3358) | 86% (68/79) | 48% (173/358) | 36% (35/95) |
| `Linter` | 89% (543/605) | 84% (32/38) | 69% (27/39) | 72% (13/18) |
| `Linter.SAT` | 75% (775/1030) | 37% (28/74) | 72% (90/124) | 51% (14/27) |
| `Loader` | 77% (219/281) | 90% (10/11) | 76% (20/26) | 42% (3/7) |
| `OntoLogic` | 78% (480/615) | 32% (97/299) | 70% (83/117) | 85% (6/7) |
| `Parser` | 87% (724/824) | 100% (43/43) | 74% (29/39) | 100% (0/0) |
| `Paths_ontologic` | 10% (8/74) | 16% (3/18) | 0% (0/5) | 0% (0/2) |
| `Prover.Resolution` | 83% (648/772) | 38% (37/96) | 75% (43/57) | 52% (11/21) |
| `Prover.Tableau` | 68% (879/1285) | 44% (69/154) | 60% (80/133) | 43% (7/16) |
| `Prover.Unification` | 79% (400/501) | 94% (16/17) | 78% (68/87) | 55% (15/27) |
| `REPL` | 52% (378/725) | 46% (6/13) | 52% (36/68) | 70% (17/24) |
| `Solver` | 73% (944/1290) | 52% (35/67) | 65% (101/155) | 33% (14/42) |
| `Targets` | 77% (252/326) | 65% (13/20) | 66% (4/6) | 100% (0/0) |

---

## 4. Coverage Gaps (Prioritized)

### P0 — Untested code on the critical/security path

| Function / Module | File | Why it matters |
|---|---|---|
| `handleLSPRequest` (malformed JSON / unhandled methods) | `src/LSP.hs` | Language server is exposed to untrusted external editor clients; unhandled JSON-RPC parse exceptions can crash or hang the LSP stdio daemon. |
| `escapeTargetString` / sanitizer escaping edge cases | `src/Emitters/Neo4j.hs`, `src/Emitters/Sql.hs` | Neo4j Cypher and SQL query generation could be susceptible to injection or malformed syntax if identifiers contain unescaped quotes, backslashes, or control characters. |
| Subprocess crash / error diagnostics handling in `classifyOutput` | `src/Solver.hs` | Non-zero exit codes from external solvers (Z3, CVC5, Vampire) that print error banners or get killed by OS memory manager (OOM) must be captured and parsed reliably without crashing the reasoning pipeline. |

### P1 — Untested core execution paths

| Function / Module | File | Why it matters |
|---|---|---|
| `folToTPTP` (quantified / typed / arithmetic branches) | `src/Emitters/TPTP.hs` (41% expr) | TPTP emitter covers only 41% of expressions; `TypedForAll`, `TypedExists`, comparison predicate branches (`lt`, `lte`, `gt`, `gte`), and custom property types (`PTCustom`) lack direct FOF translation unit tests. |
| `emitPythonExpr` / `emitFieldWithConstraints` | `src/Emitters/Python.hs` (53% expr) | Python Pydantic emitter only covers 53% of expressions; compound conditional validators (`And`, `Or`, `Not`, `ne`), regex pattern constraints, and optional/list field wrappers lack full assertion coverage. |
| `emitJava` (complex validation & array/set properties) | `src/Emitters/Java.hs` (60% expr) | Java model emitter lacks tests for multi-dimensional range bounds, inverse comparison operators (`invertCompOp`), and non-numeric value bounds. |
| `runREPL.loop` / interactive commands | `src/REPL.hs` (52% expr) | The interactive REPL loop and several command branches (`:tree`, `:trace`, `:save`, error message rendering) are only tested via static evaluation rather than interactive streams. |
| `Tableau.formatTableauProof` / countermodel branches | `src/Prover/Tableau.hs` (68% expr) | Tableau refutation engine proof trace serialization and certain equality unification branches are not fully exercised by tests. |

### P2 — Untested edge cases / error handling

| Function / Module | File | Missing scenario |
|---|---|---|
| `extractModel` (Vampire definitions block) | `src/Solver.hs` | Parsing model valuations from Vampire when output starts with `% SZS output start Definitions and Model Updates.`. |
| `buildDerivationChain` / SAT conflict tracing | `src/Linter/SAT.hs` (75% expr) | Complex circular or multi-step contradiction chains formatting in `chainConflict` / `chainDerived`. |
| `resolveImportsWithSource` cycle handling | `src/Loader.hs` (77% expr) | Multi-hop circular import error chain diagnostics (`cycleChain`). |
| `defaultSolverOptions` resource exhaustion | `src/Solver.hs` | Explicit memory exhaustion (`-memory:<MB>`) triggering solver failure. |

---

## 5. Shell Test-Quality Checklist

Evaluated for `scripts/regenerate_examples.sh` and `scripts/package_release.sh`:

- [x] **`set -euo pipefail` enforcement:** Both scripts set `set -euo pipefail` at the very beginning (`scripts/regenerate_examples.sh:7`, `scripts/package_release.sh:2`).
- [x] **Safe tempdir handling:** `regenerate_examples.sh` uses `mktemp -d` and registers `trap 'rm -rf "$tmp"' EXIT`.
- [x] **Safe variable interpolation:** All variables are properly quoted in shell expansions (`"$f"`, `"$dest"`, `"${TARGET_DIR}"`).
- [ ] **External binary mocking:** Scripts invoke `stack`, `mktemp`, `cp`, `tar`, `sha256sum`, and `npx @vscode/vsce` directly without fake/mock PATH testing.
- [ ] **Automated shell test runner:** No Bats-core or shell test harness is currently wired for scripts in `scripts/`.

---

## 6. Recommended Additions (Action Plan)

1. **Add `TPTPSpec.hs` Quantified & Relational Axiom Tests (`test/TPTPSpec.hs`)**:
   - Exercise `TypedForAll`, `TypedExists`, property signatures, and comparison predicates in TPTP FOF to raise `Emitters.TPTP` expression coverage from 41% to >80%.
2. **Add `PythonSpec.hs` Compound Validator & Constraint Tests (`test/PythonSpec.hs`)**:
   - Exercise `emitPythonBinary` across string equality, numeric bounds, negative comparisons (`ne`), and boolean flags to raise `Emitters.Python` coverage from 53% to >80%.
3. **Add `JavaSpec.hs` Boundary & Property Constraint Tests (`test/JavaSpec.hs`)**:
   - Verify `invertCompOp`, `isNumber`, and custom constraint error messages in generated Jakarta Bean Validation code.
4. **Add LSP Malformed JSON & Error Recovery Tests (`test/LSPSpec.hs`)**:
   - Send malformed JSON payloads and invalid RPC methods to `handleLSPRequest` to verify graceful error responses without exceptions.
5. **Add Solver Model Extraction Tests for Vampire (`test/SolverSpec.hs`)**:
   - Test `extractModel` on synthetic Vampire SZS model updates output.
6. **Add Script Smoke Test to Hspec (`test/ScriptSpec.hs`)**:
   - Add a test that verifies `scripts/regenerate_examples.sh --dry-run` or tests its execution in a temporary sandboxed directory.

---

## 7. What's Already Solid

- **Semantic Parser (`src/Parser.hs`)**: **87% expressions, 100% top-level declarations, 0 boolean errors**. Thoroughly tested across 10 CLIF fixtures and all 54 spec suites.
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
