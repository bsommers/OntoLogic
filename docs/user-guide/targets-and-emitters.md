# Targets and emitters

Each `-t <target>` compiles the checked ontology into one or more files in the `-o` directory. All emitters read the same intermediate model, so the same concept becomes a Java class, a Pydantic model, a SQL table, an OWL class, and so on. This page says what each target writes, how it maps concepts, properties, relations, and bounds, and shows a real snippet. All snippets come from `fleet.logic` in the [Quickstart](quickstart.md).

## How the model maps

| Ontology element | Typical output |
|------------------|----------------|
| `def-concept C [P]` | a class, message, table, shape, or node type; `P` becomes inheritance, `allOf`, `extends`, an FK, or a subclass edge |
| `def-property p C T` | a typed field; `:cardinality 0..1` or `:optional True` makes it optional; `0..*` or `1..*` makes it a list |
| `def-relation r A B` | a list-valued field, a junction table, a graph edge, or an object property, depending on the target |
| Axiom `forall x. C(x) implies (gte p 0 ...)` | a field constraint (`>=`, `>`, `<=`, `<`, and for some targets equality) on `p` for `C` and its subclasses |
| Any other axiom | unmapped: reported as a warning, and written as a comment in the output where the format has comments |

Type mapping: `Integer` becomes the target's 64-bit integer (`int`, `i64`, `int64_t`, `Int` or `integer`); `Float`/`Double` become floating point; `Boolean`, `String` map to the native types; a custom type is a reference to a concept.

Conditional axioms of the form `(forall (x) (implies (and (C x) (eq prop value)) (gt other n)))` are enforced as real `if` checks in the Python, Java, Rust, Go and TypeScript output, and carry a real premise in SHACL. Anything a target cannot express is never silently turned into `true`: it becomes an "unmapped" comment in the output and is listed by `--warn-unmapped`. A relation you declare with the name `gt`, `gte`, `lt` or `lte` is treated as a relation, not as arithmetic.

Constraints are only *enforced* by targets that have a validation notion (Java Jakarta Validation, Pydantic, Zod, Rust/Go/C++ `validate()`, SQL `CHECK`, JSON Schema, OpenAPI, SHACL). The `smt`, `tptp`, `owl`, and diagram targets describe the model rather than enforce it. Background: [../dev/design/constraints_and_patterned.md](../dev/design/constraints_and_patterned.md).

## Application code

### `java`

One `<Class>.java` per concept, in the package given by `--java-package` (default `ontologic.generated`). Fields are private with getters and setters; bounds become Jakarta Validation annotations (`@NotNull`, `@Min`, `@Max`); subclasses use `extends`. If any axiom is unmapped, a `package-info.java` carries the warning (so it is not repeated in each class).

```java
public class Vehicle {
    private Integer speed;

    @NotNull
    @Min(0)
    @Max(130)
    public Integer getSpeed() { return this.speed; }
```

Files: `Vehicle.java`, `Truck.java`, `Car.java`, `Driver.java`, `package-info.java`.

### `python`

`models.py`: Pydantic v2 `BaseModel` classes with `Field(ge=..., le=...)`, `Optional[...]`, `List[...]`, and `model_rebuild()` calls at the end.

```python
class Vehicle(BaseModel):
    vin: str
    speed: int = Field(ge=0, le=130)

class Truck(Vehicle):
    max_load: Optional[int] = Field(default=None, ge=0)
```

### `ts` (aliases `typescript`, `zod`)

`models.ts`: Zod schemas plus inferred types; subclasses use `.extend(...)`.

```ts
export const VehicleSchema = z.object({
  vin: z.string(),
  speed: z.number().int().gte(0).lte(130),
});
export type Vehicle = z.infer<typeof VehicleSchema>;
```

### `rust`

`models.rs`: structs with `Option<T>` / `Vec<T>` fields and an `impl` with `validate() -> Result<(), Vec<String>>`. Subclasses embed the parent as `base` and call its `validate`.

### `go` (alias `golang`)

`models.go`: structs with `json` tags (optional fields are pointers), the parent embedded for inheritance, and `Validate() []string` methods.

### `cpp` (alias `c++`)

`models.hpp`: a header-only C++20 file in `namespace ontologic` with `std::optional`, `std::vector`, `std::shared_ptr`, and virtual `validate()` methods that return error strings.

## API and data contracts

### `openapi`

`openapi.yaml`: OpenAPI 3.1 `components/schemas`, one schema per concept (`required`, `minimum`, `maximum`, `allOf` with a `$ref` for subclasses).

```yaml
    Vehicle:
      type: object
      required:
      - vin
      - speed
      properties:
        vin:
          type: string
        speed:
          type: integer
          minimum: 0
          maximum: 130
```

### `graphql` (alias `gql`)

`schema.graphql`: object types (subclass types repeat the inherited fields), non-null `!` for required fields, and a `Query` type with one list field per concept.

### `jsonschema` (alias `json`)

`schema.json`: JSON Schema draft 2020-12 with one entry per concept in `$defs`, `allOf` + `$ref` for subclasses, `minimum`/`maximum`, and `required`. Instance checks become `allOf` entries. JSON has no comments, so axioms that are not enforced are listed in the root `$comment` and on the console.

### `protobuf` (aliases `proto`, `proto3`)

`schema.proto`: `proto3` messages in a package named after the first namespace prefix, lower-cased (`package fleet;`; `ontologic` if none is declared), with `optional` and `repeated` fields and native scalar types. Inheritance is shown as a comment, and bounds are not expressed.

```proto
message Driver {
    optional string nickname = 1;
    repeated Vehicle drives = 2;
}
```

### `sql` (aliases `postgres`, `postgresql`, `ddl`)

`schema.sql`: PostgreSQL DDL. One table per concept with a `TEXT` primary key `id`; subclass tables reference the parent with `ON DELETE CASCADE`; bounds become named `CHECK` constraints; relations become junction tables `rel_<name>`. Today a relation is also written as a `TEXT[]` column on its domain table (for example `"drives" TEXT[]` on `Driver`), so the same relation is represented twice. Treat the junction table as the one to use; cleaning this up is planned for v1.10.0.

```sql
CREATE TABLE IF NOT EXISTS "Truck" (
    "id" TEXT PRIMARY KEY REFERENCES "Vehicle"("id") ON DELETE CASCADE,
    "max_load" INTEGER,
    CONSTRAINT "chk_Truck_max_load" CHECK ("max_load" >= 0)
);
```

## Knowledge graphs

### `owl`

`ontology.owl`: RDF/XML with `owl:Class`, `rdfs:subClassOf`, `owl:DatatypeProperty` (with domain and XSD range), and `owl:ObjectProperty`. The base IRI is the first namespace's IRI, or `--base-iri`.

```xml
<owl:Class rdf:about="http://example.org/fleet#Truck"><rdfs:subClassOf rdf:resource="http://example.org/fleet#Vehicle"/></owl:Class>
```

### `shacl`

`shapes.ttl`: Turtle with a `sh:NodeShape` per concept (`sh:targetClass`), `sh:datatype`, `sh:minCount`/`sh:maxCount` from cardinality, and `sh:minInclusive`/`sh:maxInclusive` from bounds. Same `--base-iri` rules as OWL.

```turtle
ont:VehicleShape
    a sh:NodeShape ;
    sh:targetClass ont:Vehicle ;
    sh:property [ sh:path ont:speed ; sh:datatype xsd:integer ;
                  sh:minInclusive 0 ; sh:maxInclusive 130 ] .
```

### `neo4j`

Two files. `graph.cypher` creates `OntologyClass` nodes, `SUBCLASS_OF` and `RELATION` edges, and one audit query per bound that returns the ids of violating nodes. `constraints.cypher` holds property-existence constraints, which need Neo4j Enterprise; `--neo4j-edition community` writes them commented out.

```cypher
// Axiom validation: Vehicle speed gte 0
MATCH (n:`Vehicle`) WHERE NOT (n.`speed` >= 0) RETURN elementId(n) AS invalid_node_id;
```

## Prover input

### `smt`

`spec.smt2`: SMT-LIB2 with an `Entity` sort, one constant per concept, `subClassOf` facts, per-property functions with bound assertions, and a trailing `(check-sat)` and `(get-model)`. Feed it to any SMT solver (`z3 spec.smt2`). This is a declarative export; the in-process `--solve` uses a richer first-order encoding (see [Axioms and reasoning](axioms-and-reasoning.md)), so verdicts can differ.

### `tptp`

`theory.p`: TPTP first-order form (`fof(...)` axioms with `is_<Concept>`, `rel_<name>`, `prop_<name>`, and `cmp_<op>` symbols) for Vampire, E, and other ATPs.

```text
fof(subclass_Truck_Vehicle, axiom, (! [X] : (is_Truck(X) => is_Vehicle(X)))).
```

## Diagrams

`mermaid` writes `class_diagram.mmd`; `d2` writes `diagram.d2`. Both accept `--render`. See [Visualization](visualization.md).

## What generated code needs at runtime

| Target | Needs |
|--------|-------|
| `python` | Python 3 and Pydantic v2 (`pip install pydantic`) |
| `ts` | Zod (`npm install zod`) |
| `java` | Jakarta Validation API (`jakarta.validation`) and a validator implementation such as Hibernate Validator. Annotations do nothing until you call a `Validator` |
| `rust` | Nothing beyond the standard library. Call `validate()` on a value to run the checks |
| `go` | Nothing beyond the standard library. Call `Validate()` |
| `cpp` | A C++20 compiler. Call `validate()` |
| `sql` | PostgreSQL (uses `TEXT[]`, named `CHECK` constraints) |
| `openapi`, `jsonschema`, `graphql`, `protobuf` | A tool from your own stack that reads the schema |
| `neo4j` | A Neo4j server. Constraints need Enterprise Edition |

Generated models check field values only when you call the validator; construction alone does not run every check in every language.

## What is and is not enforced or exported

| Axiom kind | Solver (`--solve`) | Generated code |
|------------|--------------------|----------------|
| Bounds on a property (`gte`, `lte`, ...) for a concept | checked | enforced where the target has validation |
| Conditional bounds (`eq prop value` premise) | checked | enforced in Python, Java, Rust, Go, TypeScript, JSON Schema, SHACL |
| Other rules over one instance's own fields | checked | enforced in Python, Java, Rust, Go, TypeScript, JSON Schema (see [Instance checks](#instance-checks)) |
| Disjointness | checked | not enforced; no `owl:disjointWith` in OWL output; listed as unmapped |
| Existential ("every Truck has a Site") | checked | not enforced; listed as unmapped |
| Cardinality, `:optional`, `:default` | not sent to the solver | shapes fields and schemas |
| `def-individual` | used by the solver | no target emits it |

## Instance checks

`java`, `python`, `ts`, `go`, `rust`, and `jsonschema` also enforce axioms that constrain one instance through its own fields:

```lisp
(forall (o) (implies (and (Order o) (shipped)) (not (eq status "draft"))))
(forall (o) (implies (Order o) (lte start finish)))
(forall (o) (implies (RushOrder o) (or (gt qty 10) (eq status "vip"))))
```

The condition may combine `and`, `or`, `not`, `implies`, `iff`, comparisons of a field with a constant or with another field of the same instance, and Boolean fields. The fields must be declared on the class or an ancestor, have one type, and not be a list. An optional field (`0..1`) is compared only when it is present: on an absent field `ne` holds, and every other comparison is false. JSON Schema cannot compare two fields, so it lists those axioms as not enforced.

Each axiom is named `ax_<N>` (its position in the file, as in `--explain-unsat`) and becomes a Pydantic `model_validator`, a Zod `.refine` on `<Class>Schema` (the plain object is `<Class>ObjectSchema`), a Jakarta `@AssertTrue` method, a check in Go/Rust `Validate()`, or a JSON Schema `allOf` entry. Subclasses inherit their ancestors' checks. The shared translator is `src/IR/InstanceCheck.hs`.

## Unmapped axioms

An axiom that is not of the "concept implies property comparisons" shape (disjointness, existentials, relational rules) cannot become a field constraint. Targets with `Unmapped by default = yes` in the [CLI reference](cli-reference.md#targets) print

```text
⚠️  Warning: 1 axiom(s) are not enforced by the generated Python code:
fleet.logic:17:2: warning: [WUnmappedAxiom] ax_1 (tests membership of the instance in Car, which its class does not determine): forall v (Truck(v) implies not Car(v))
```

and append the same list as a comment to the first (or, for Java, a `package-info.java`) output file. Use `--warn-unmapped` to get the warning for the remaining targets. Such axioms are still verified by `--solve`; they are just not enforced by the generated artifact, so enforce them in application code or with SHACL/OWL tooling.

Next: [Visualization](visualization.md)
