# OntoLogic: Project Overview

OntoLogic is a formal logic transpiler designed specifically for Internet of Things (IoT) edge environments (such as HiveMQ brokers, edge gateways, and cloud endpoints). It enables **Logic-as-Code**, where business logic and physical taxonomies are defined in a unified format and compiled into multiple target platforms.

---

## 🎯 Project Goals

1. **Cross-Platform Consistency**: Ensure logical rules are functionally identical across Java, Python, and Neo4j.
2. **Formal Verification**: Use Haskell's type system and a static linter to catch circular dependencies and logical contradictions at compile-time.
3. **Edge Efficiency**: Generate lightweight, performant code/models (e.g., Java POJOs with Jakarta validation, Pydantic models) suitable for deployment on low-power edge gateways.
4. **Living Documentation**: Provide visual and structural representations (Mermaid class diagrams, D2 diagrams, OWL ontologies) for human and machine consumption.

---

## 🧩 Architectural Components

The codebase follows a classic compiler architecture:

```
  ┌─────────────────┐      ┌───────────────┐      ┌─────────────┐      ┌──────────────┐
  │   .logic File   │ ───> │ Megaparsec    │ ───> │ Linter (DFS │ ───> │ Emitters     │
  │ (S-expressions) │      │ parser        │      │ / Contrad.) │      │ (Java, Py,   │
  └─────────────────┘      └───────────────┘      └─────────────┘      │ Neo4j, etc.) │
                                                                       └──────────────┘
```

1. **Frontend (Megaparsec Parser)**: Parses Lisp-style S-expressions into a First-Order Logic (FOL) AST and registry.
2. **Core Intermediate Representation (Registry)**: Holds the parsed taxonomy hierarchy (concepts), property relations, and axioms.
3. **Linter**: Validates the registry. Checks for circular inheritance (via DFS on the DAG) and simple logical contradictions.
4. **Backend (Emitters)**:
   - **Java**: Generates POJOs with validation annotations.
   - **Python**: Generates Pydantic data models.
   - **Neo4j**: Generates Cypher queries for schema enforcement and node instantiation.
   - **OWL**: Generates standard RDF/XML representations.
   - **Mermaid/D2**: Generates diagrams for visualization.

---

## 📂 Codebase File Structure

- **`src/`**: Haskell compiler source code
  - [`Main.hs`](file:///home/bill/src/grok/OntoLogic/src/Main.hs): CLI entrypoint, orchestrates parsing, linting, and emissions.
  - [`OntoLogic.hs`](file:///home/bill/src/grok/OntoLogic/src/OntoLogic.hs): Defines the FOL AST, Registry structure, and Property types.
  - [`Parser.hs`](file:///home/bill/src/grok/OntoLogic/src/Parser.hs): S-expression parser built with Megaparsec.
  - [`Linter.hs`](file:///home/bill/src/grok/OntoLogic/src/Linter.hs): Linter for cycles and simple contradictions.
  - **`src/Emitters/`**:
    - [`Java.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Java.hs), [`Python.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Python.hs), [`Neo4j.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Neo4j.hs), [`Owl.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Owl.hs), [`Mermaid.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Mermaid.hs), [`D2.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/D2.hs)
- **`test/`**: Unit test suite for the compiler
  - [`Spec.hs`](file:///home/bill/src/grok/OntoLogic/test/Spec.hs) and [`ParserSpec.hs`](file:///home/bill/src/grok/OntoLogic/test/ParserSpec.hs) (Hspec test suite).
- **`logic/` & `examples/`**: S-expression logical rule files (`.logic`) along with generated cypher, d2, and mmd scripts.
- **`models-java/` & `app-java/`**: JVM-based modules for deploying generated validation POJOs.
- **`Dockerfile.python` & `docker-compose.yml`**: Docker runtime setup for Neo4j and Python validator integration.
- **Build Configurations**: `build.gradle.kts` (Gradle), `ontologic.cabal` / `package.yaml` / `stack.yaml` (Haskell).
