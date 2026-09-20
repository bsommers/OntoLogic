# OntoLogic: Targets & Compilation Backends

Each backend in the transpiler (located in `src/Emitters/`) processes the `Registry`'s concepts and properties into specific code, query, or schema representations.

---

## 1. Code Generators

### Java Emitter ([`Java.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Java.hs))
Generates standard Java class definitions. The package defaults to `ontologic.generated` and is set with `--java-package` (CLI) or `:set java-package` (REPL).
- **Inheritance**: Maps `(def-concept Child Parent)` to `public class Child extends Parent`. If parent is missing, it defaults to `Object`.
- **Properties**: Filters properties belonging to the concept's domain and emits them as private fields with the `@NotNull` Jakarta validation annotation.
- **Type Mapping**:
  - `Integer` ──> `Integer`
  - `Boolean` ──> `boolean` (primitive type, unlike Integer)
  - Anything else (e.g., `String`) ──> `String`

### Python Emitter ([`Python.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Python.hs))
Generates Pydantic data validation models.
- **Inheritance**: Maps concepts to Python classes inheriting from their parents. If the parent is missing, it inherits from Pydantic's `BaseModel`.
- **Properties**: Emits typed attributes on classes.
- **Type Mapping**:
  - `Integer` ──> `int`
  - `Boolean` ──> `bool`
  - Anything else ──> `str`

---

## 2. Graph & Ontological Targets

### Neo4j/Cypher Emitter ([`Neo4j.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Neo4j.hs))
Generates Cypher scripts to set up the graph ontology.
- **Hierarchy Mapping**: Emits `MERGE` statements for each concept as a node, and a `SUBCLASS_OF` relationship to represent inheritance:
  ```cypher
  MERGE (n:Sensor {name: 'Sensor'})
  MERGE (n)-[:SUBCLASS_OF]->(:Device {name: 'Device'})
  ```
- **Constraint Mapping**: Emits schema constraints enforcing that properties cannot be null for node labels of that concept:
  ```cypher
  CREATE CONSTRAINT IF NOT EXISTS FOR (n:Sensor) REQUIRE n.temperature IS NOT NULL;
  ```

### OWL Emitter ([`Owl.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Owl.hs))
Generates an RDF/XML OWL schema.
- Maps concepts to `<owl:Class rdf:about="#Name">` and references inheritance with `<rdfs:subClassOf rdf:resource="#Parent"/>`.
- Maps properties to `<owl:DatatypeProperty>` declarations detailing their domains.

---

## 3. Visualization Diagrams

### Mermaid Emitter ([`Mermaid.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/Mermaid.hs))
Generates a standard UML Class Diagram (`.mmd`):
- Lists concepts using class definitions: `class Sensor`
- Represents hierarchy using inheritance syntax: `Device <|-- Sensor`
- Represents properties with types: `Sensor : +Integer temperature`

### D2 Emitter ([`D2.hs`](file:///home/bill/src/grok/OntoLogic/src/Emitters/D2.hs))
Generates a structural nesting-friendly D2 script (`.d2`):
- Represents concepts as class shapes: `Sensor: { shape: class }`
- Represents inheritance: `Sensor -> Device`
- Represents properties outside the blocks using dot notation: `Sensor.temperature: Integer`

---

## ⚠️ Crucial Architectural Finding

> [!WARNING]
> **Axioms Are Completely Ignored!**
> None of the emitters (`Java.hs`, `Python.hs`, `Neo4j.hs`, `Owl.hs`, `Mermaid.hs`, `D2.hs`) output code, validation annotations, validators, constraints, logic rules, or diagram elements representing the parsed `axioms` list. Currently, axioms are parsed and linted but discarded during code emission.
