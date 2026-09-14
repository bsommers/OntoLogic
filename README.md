# OntoLogic

```text
  ______           __           __                      __            
 /      \         /  |         /  |                    /  |           
/$$$$$$  |_______ $$ |_ ______ $$ |  ______   ______  $$/   _______   
$$ |  $$ |/      \$$   /      \$$ | /      \ /      \ /  | /       |  
$$ |  $$ |$$$$$$  |$$ |$$$$$$  |$$ |/$$$$$$  /$$$$$$  |$$ |/$$$$$$/   
$$ |  $$ |$$ |  $$ |$$ |$$ |  $$ |$$ |$$ |  $$ |$$ |  $$ |$$ |$$ |    
$$ \__$$ |$$ |  $$ |$$ |$$ \__$$ |$$ |$$ \__$$ |$$ \__$$ |$$ |$$ \_____ 
$$    $$/ $$ |  $$ |$$ |$$    $$/ $$ |$$    $$/ $$    $$ |$$ |$$       |
 $$$$$$/  $$/   $$/ $$/  $$$$$$/  $$/  $$$$$$/   $$$$$$$ |$$/  $$$$$$$/ 
                                                /  \__$$ |            
                                                $$    $$/             
                                                 $$$$$$/              
```

## Logic-as-Code Compiler & Ontology Transpiler

OntoLogic is a formal First-Order Logic (FOL) domain-specific language (DSL) and multi-target compiler implemented in Haskell. It compiles high-integrity formal ontological specifications into production software artifacts, graph database schemas, knowledge graphs, and visual architecture diagrams.

---

## 🚀 Key Features

* **Formal FOL DSL & Type System**: First-order logic predicates, quantifiers (`forall`, `exists`), implications (`implies`), boolean operators (`and`, `or`, `not`), typed property constraints (`Integer`, `Float`, `Double`, `String`, `Boolean`), and binary relations (`def-relation`).
* **Modular Multi-File Namespaces**: Support for `(import "path/file.logic")` and `(namespace "prefix")` with cycle detection, diamond import deduplication, and automatic standard library lookup.
* **Semantic Static Linter**: Compile-time symbol table resolution, circular inheritance detection, duplicate definitions, intra-axiom propositional contradictions ($P \land \neg P$), and cross-axiom numeric interval contradiction analysis.
* **Intermediate Representation (IR)**: Decoupled compilation pipeline (`ModelIR`) separating frontend logic ASTs from backend target renderers.
* **Rich Multi-Target Emitters**:
  * **Java POJOs**: Jakarta Bean Validation (`@NotNull`, `@Min`, `@Max`, `@DecimalMin`, `@DecimalMax`), typed association fields, and customizable packages (`--java-package`).
  * **Python Pydantic v2**: Pydantic `BaseModel` classes, `Field(ge=..., le=...)` constraints, topological sort for clean runtime resolution, and typed association fields.
  * **Rust Structs**: Idiomatic Rust structs with derives (`Debug, Clone, PartialEq`), field composition, and `validate(&self) -> Result<(), Vec<String>>` methods.
  * **Go Structs**: Go structs with JSON tags, struct embedding for inheritance, and `Validate() []string` methods.
  * **Neo4j Cypher**: ABox/TBox decoupled schema creation (`:OntologyClass`), typed relationship edges (`-[:REL]->`), and modern audit queries (`elementId(n)`).
  * **W3C OWL/RDF XML**: Standards-compliant OWL ontologies (`owl:Class`, `owl:DatatypeProperty`, `owl:ObjectProperty`, `rdfs:subClassOf`, `rdfs:domain`, `rdfs:range`).
  * **JSON Schema**: Draft 2020-12 / Draft 7 schemas with `$defs`, `allOf` inheritance chains, and numerical bound constraints.
  * **W3C SHACL Shapes**: Shapes Constraint Language rules in Turtle syntax (`sh:NodeShape`, `sh:PropertyShape`, `sh:datatype`, `sh:class`, `sh:min/maxInclusive`).
  * **Mermaid & D2 Visualizers**: Class diagrams and relation arrows with optional headless CLI rendering (`--render`).

---

## 🏛️ Standard Library (`ontologic-lib/`)

OntoLogic includes a rigorous, multi-tier standard library covering foundational ontologies, cyber threat intelligence, AI governance, compliance-as-code, and security telemetry:

### 1. 3-Tier Foundation
* **Top-Level**: `bfo_2020.logic` — Basic Formal Ontology 2020 (ISO/IEC 21838-2).
* **Middle-Tier**: `cco_core.logic` — Common Core Ontologies (Agents, Artifacts, Information Entities).
* **Cyber Observables**: `uco_observables.logic` — Unified Cybersecurity Ontology (Processes, Network Traffic, Sockets, Files).

### 2. Cyber Threat Intelligence & Adversarial Defense
* **Vulnerability & Exploit**: `stix_cve.logic` — STIX 2.1, CVE, CWE, CVSS score bounds, EPSS probability.
* **Attack Matrix**: `mitre_attack.logic` — MITRE ATT&CK Enterprise Matrix (all 12 tactics & techniques).
* **Defensive Matrix**: `mitre_d3fend.logic` — MITRE D3FEND Countermeasures and defensive relations.

### 3. AI Safety, Risk Management & Governance
* **AI Threats**: `mitre_atlas.logic` — MITRE ATLAS Adversarial Threat Matrix for Artificial Intelligence.
* **Risk Management**: `nist_ai_rmf.logic` — NIST AI RMF 1.0 (Govern, Map, Measure, Manage functions).
* **Compliance**: `iso_42001_eu_ai_act.logic` — ISO/IEC 42001 & EU AI Act Risk Categories.

### 4. Cyber GRC & Automated Compliance
* **Cybersecurity Framework**: `nist_csf.logic` — NIST CSF 2.0 (Govern, Identify, Protect, Detect, Respond, Recover).
* **Control Baselines**: `nist_sp800_53.logic` — NIST SP 800-53 Rev 5 & OSCAL Security Baselines.

### 5. Security Telemetry & Detection
* **Telemetry Taxonomy**: `ocsf_schema.logic` — OCSF v1.1.0 Security Telemetry Schema.
* **SIEM Detection Rules**: `sigma_rules.logic` — SIGMA Detection Rules with OCSF and ATT&CK correlation.

---

## 💻 CLI Usage

```bash
# Lint ontology model
stack exec ontologic-exe -- -i ontologic-lib/ocsf_schema.logic -t lint

# Generate Java models with Jakarta Bean Validation
stack exec ontologic-exe -- -i ontologic-lib/ocsf_schema.logic -t java -o ./generated/java --java-package com.soc.telemetry

# Generate Python Pydantic v2 models
stack exec ontologic-exe -- -i ontologic-lib/sigma_rules.logic -t python -o ./generated/python

# Generate Rust models with built-in validation methods
stack exec ontologic-exe -- -i ontologic-lib/ocsf_schema.logic -t rust -o ./generated/rust

# Generate Go models with validation methods
stack exec ontologic-exe -- -i ontologic-lib/ocsf_schema.logic -t go -o ./generated/go

# Generate JSON Schema (Draft 2020-12)
stack exec ontologic-exe -- -i ontologic-lib/stix_cve.logic -t jsonschema -o ./generated/jsonschema

# Generate W3C SHACL Shapes (Turtle format)
stack exec ontologic-exe -- -i ontologic-lib/bfo_2020.logic -t shacl -o ./generated/shacl

# Generate Neo4j Cypher schema & audit scripts
stack exec ontologic-exe -- -i ontologic-lib/mitre_attack.logic -t neo4j -o ./generated/cypher

# Generate W3C OWL XML ontology
stack exec ontologic-exe -- -i ontologic-lib/bfo_2020.logic -t owl -o ./generated/owl

# Generate Mermaid / D2 architecture diagrams
stack exec ontologic-exe -- -i examples/smart_grid_relational.logic -t mermaid -o ./generated/diagrams
stack exec ontologic-exe -- -i examples/smart_grid_relational.logic -t d2 -o ./generated/diagrams --render
```

---

## 🛠️ Building & Testing

```bash
# Compile with all warnings as errors
stack build --ghc-options="-Wall -Werror"

# Run full Hspec test suite (149+ test cases)
stack test

# Package standalone distribution release
./scripts/package_release.sh
```

---

## 📄 License

Apache License 2.0. See [LICENSE](LICENSE) for details.
