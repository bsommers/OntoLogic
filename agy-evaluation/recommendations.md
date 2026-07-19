# OntoLogic: Project Evaluation & Recommendations

After reviewing the codebase (Haskell parser/linter, compilation emitters, Gradle build configuration, and docker-compose settings), this document provides a comprehensive evaluation of the project's gaps, design issues, and critical bugs, along with actionable recommendations.

---

## 🟥 1. Critical Bugs (Immediate Action Required)

### A. Java Class Compilation Failure
- **Issue**: The Java emitter ([`Java.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Java.hs)) generates all Java classes into a single file named `Model.java`. In Java, each public class must reside in its own source file matching the class name. This output causes a Java compilation error:
  ```
  class Asset is public, should be declared in a file named Asset.java
  class Device is public, should be declared in a file named Device.java
  ...
  ```
- **Recommendation**: 
  - **Option 1**: Modify `Main.hs` and `Java.hs` to write each concept class to its own file (e.g. `Asset.java`, `Device.java`) inside the target directory.
  - **Option 2**: Generate them as static nested classes inside a single wrapper class (e.g., `public class Model { public static class Asset ... }`).

### B. Axioms Silently Discarded by Emitters
- **Issue**: The Megaparsec parser properly parses axioms (`axioms :: [FOL]`), but all emitters (`Java.hs`, `Python.hs`, `Neo4j.hs`, `Owl.hs`, `Mermaid.hs`, `D2.hs`) completely ignore them. Therefore, logical rules defined in `.logic` files are lost and never enforced at runtime.
- **Recommendation**:
  - **Python**: Translate axioms (such as value range limits like `lt temperature 5`) into Pydantic `@model_validator(mode='after')` functions.
  - **Java**: Translate axioms into Jakarta custom validation constraints or methods annotated with `@AssertTrue`.
  - **Neo4j**: Compile axioms into Cypher `MATCH ... WHERE NOT ...` assertions or constraints that can run as post-ingest data audits.

---

## 🟨 2. Logic & Parser Semantics Limitations

### A. Non-Standard FOL Syntax for Properties
- **Issue**: Real-world logic examples (e.g. `examples/dough_factory.logic`) write axioms like:
  ```lisp
  (forall (r) (implies (Refrigerator r) (lt temperature 5)))
  ```
  Here, `temperature` is parsed as a generic term (specifically, `Var "temperature"`). In standard First-Order Logic, a property is a function/relation applied to an instance, e.g., `(lt (temperature r) 5)`. The current syntax treats `temperature` as a free unbound variable, which breaks standard FOL semantics.
- **Recommendation**: Upgrade the parser to support functional terms like `(propertyName variableName)`. E.g., `(lt (temperature r) 5)` which translates to a property lookup on the bound instance `r`.

### B. Extremely Weak Contradiction Check in Linter
- **Issue**: The static contradiction linter ([`Linter.hs`](file:///home/bill/src/grok/OntoLogic/src/Linter.hs)) only performs a basic pattern match check:
  ```haskell
  case ax of
      (And p (Not q)) | p == q -> ["Axiom contradiction: P and Not P."]
  ```
  This only detects `P and Not P` when written literally at the top level. Since actual rules are wrapped inside quantifiers (e.g. `(forall ...)`), this check fails to detect contradictions inside quantifier scopes, implications, or basic logical equivalences.
- **Recommendation**: Integrate a lightweight logical solver or SAT-solver logic in Haskell, or construct a simplified normal form converter (e.g., Conjunctive Normal Form / CNF) to audit terms recursively.

---

## 🟦 3. Build, Quality, & Architecture Gaps

### A. Missing Java Application Code
- **Issue**: The `app-java` directory exists as a Gradle module, but it contains no Java code. The `application` plugin points to `com.ontologic.app.Main`, which does not exist in the codebase.
- **Recommendation**: Create a simple main class inside `app-java/src/main/java/com/ontologic/app/Main.java` that demonstrates loading validation schemas, parsing test payload JSONs, and executing the validator to show end-to-end integration.

### B. Gaps in Test Coverage
- **Issue**: Haskell tests (`test/ParserSpec.hs`) only cover parser rules. There are no compiler tests verifying:
  - Linter cycle detection.
  - Linter contradiction checks.
  - Code generation correctness for Python, Java, or Cypher.
- **Recommendation**: Write Hspec assertions for `lintRegistry` verifying it identifies cycles and mock contradictions, and test-compile emitted Python/Java strings dynamically or compare them against expected schema fixtures.

### C. Megaparsec Source Span Diagnostics
- **Issue**: Parse errors print Megaparsec's standard error strings, but logical validation errors (e.g., circular inheritance) do not contain source locations (file, line number).
- **Recommendation**: Introduce sourcemap tracking in the Megaparsec parser using position utilities (`getSourcePos`) and store line/column info in the AST to provide detailed feedback for linter warnings.
