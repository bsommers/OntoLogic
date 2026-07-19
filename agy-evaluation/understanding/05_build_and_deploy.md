# OntoLogic: Build System & Deployment

OntoLogic integrates compiler builds, model validation libraries, Docker deployments, and visualization scripts.

---

## 1. JVM/Gradle Build Orchestration

The project uses Gradle for building, compiling, and packaging JVM components.

- **Root `build.gradle.kts`**:
  - Registers the task `lintOntology`, which invokes `stack exec ontologic-exe -- --input logic/fleet.logic --target lint --output .` to validate the taxonomy.
  - Registers the task `generateJavaModels` (depends on `lintOntology`), which runs the compiler to generate Java files under `models-java/src/generated/java`.
  - Loops over subprojects (`models-java`, `app-java`) and configures Java 17 / Kotlin compatibility. When compiling `models-java`, it forces execution of `:generateJavaModels` first.
- **`models-java/build.gradle.kts`**:
  - Adds dependency `jakarta.validation:jakarta.validation-api:3.0.2` for generated `@NotNull` annotations.
  - Adds runtime implementation dependencies: Hibernate Validator (`hibernate-validator:8.0.1.Final`) and GlassFish EL expression language (`jakarta.el:4.0.2`) to enable dynamic annotation checking.
- **`app-java/build.gradle.kts`**:
  - Sets up a standard JVM executable pointing to main class `com.ontologic.app.Main` and including `models-java` as a project dependency.

---

## 2. Docker & Neo4j Runtime Environment

Defined in [`docker-compose.yml`](file:///home/bill/src/grok/OntoLogic/docker-compose.yml):

- **Neo4j Service**: 
  - Spins up Neo4j v5.12 broker audit database exposing port `7474` (HTTP) and `7687` (Bolt).
  - Enforces username/password as `neo4j/password`.
  - Configures a healthcheck using `cypher-shell RETURN 1`.
- **Validator Service**:
  - Builds from [`Dockerfile.python`](file:///home/bill/src/grok/OntoLogic/Dockerfile.python) using Python 3.11-slim.
  - Installs requirements: `pydantic==2.5.2` and `neo4j==5.15.0`.
  - Mounts `./generated/python:/app/models` to load generated Pydantic code dynamically.
  - Waits until Neo4j reports `healthy` before execution.

---

## 3. Automation & Setup Scripts

- **[`setup.sh`](file:///home/bill/src/grok/OntoLogic/setup.sh)**:
  - Installs system-level dependencies: `haskell-stack`, `docker-compose` via `apt-get`.
  - Installs SDKMAN! and installs Java 17 (`17.0.9-tem`) and Gradle (`8.4`).
- **`examples/generate_visuals.sh`**:
  - Automates documentation building. Iterates over all `.logic` files in the `examples/` directory and compiles/renders them to Mermaid (`.mmd`/`.svg`) and D2 (`.d2`/`.svg`) formats using the compiler's `--render` flag.
