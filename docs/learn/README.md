# Learning OntoLogic

[← Full CLI reference](../user-guide/README.md)

## Who this is for

You can read an s-expression (`(f a b)` means "apply `f` to `a` and `b`")
and you have never used OntoLogic before. This pack walks through the
`.logic` language one idea at a time using the files in
[`examples/learn/`](../../examples/learn/). It does not re-explain the
CLI, the emitters, or the solver — see the
[user guide](../user-guide/README.md) for that.

## The picture, in 15 lines

```
concept     a category of things            (def-concept Sensor Asset)
property    a scalar attached to a concept  (def-property reading Sensor Integer)
relation    a link between two concepts     (def-relation monitors Sensor Pump)
individual  one named instance of a concept (def-individual tankBot1 Robot)
axiom       a rule that must always hold    (forall (x)
                                               (implies (Sensor x) ...))

Concepts form a taxonomy (is-a / subclass). Properties and relations
attach to concepts and are inherited down that taxonomy. Individuals are
concrete instances, not classes. Axioms are First-Order Logic formulas
that constrain all of the above — the linter and solver check that
nothing in the file contradicts them.
```

## One section per file

Run each example with:

```bash
stack exec ontologic-exe -- -i examples/learn/<file> -t lint
```

### `01-concepts.logic` — taxonomy only
Notice: a root concept with no parent, then two levels of children. No
properties, relations, or axioms yet — just `is-a`. Success prints
`✅ Logic Validated successfully.`

### `02-properties.logic` — types, cardinality, default
Notice: all five range types (`Integer`, `Float`, `Double`, `String`,
`Boolean`), the `:cardinality 0..1|1..1|0..*|1..*` options, the
`:optional True|False` shorthand, and `:default` literals. Success
prints the same validated message; try changing a type name to see the
parser reject it.

### `03-relations.logic` — binary relations
Notice: `(def-relation name Domain Range)` reads left-to-right — the
first concept is where the link starts. `controls` adds `:cardinality
1..1` to require exactly one controller per pump.

### `04-axioms.logic` — bounds and a conditional rule
Notice two different axiom shapes: a simple bound (`(Tank t)` implies a
numeric range), and a conditional rule whose antecedent is a conjunction
`(and (Tank t) (gte pressure 180))` — that conjunction is deliberately
*not* simplified to a single predicate, so the rule stays a genuine
"if A and B then C" rather than a per-concept bound.

### `05-individuals.logic` — declared individuals
Notice: `(def-individual name Concept)` names one instance; the concept
argument is optional (`spareUnit` has none) but recommended, since it is
what lets the linter and emitters type-check the individual.

### `06-import-base.logic` / `06-import-user.logic` — imports
Notice: only `06-import-user.logic` is self-contained to run — it
`(import "06-import-base.logic")`s its neighbor by relative path. Lint
the *user* file, not the base file alone, to see the full merged
registry validate.

### `negative/cycle.logic` — expected to fail
Notice: `A` subclasses `B` and `B` subclasses `A`. Running `-t lint`
exits non-zero and prints a `Circular inheritance: [...]` diagnostic
instead of the success banner.

### `negative/duplicate.logic` — expected to fail
Notice: `Sensor` is declared with `def-concept` twice. Running `-t lint`
exits non-zero and prints `Duplicate concept definition: Sensor`.

## A BFO note

OntoLogic concepts usually map onto the Basic Formal Ontology
(BFO) distinctions, even when a file (like these) doesn't say so
explicitly. A **Continuant** persists through time and has properties at
a moment (a sensor, a tank); an **Occurrent** happens and has temporal
parts (a reading process, a calibration run) — don't model a process as
a kind of object. Likewise, keep **information** (a firmware version, a
reading value — an Information Content Entity) distinct from the
**process** that produces or reads it. And model **roles** (`Controller`,
`TrustedRole`) as realizable properties things *bear*, not as the
physical objects themselves — a `Pump` and the `Controller` role placed
on some device are different kinds of concept.

## Why these files live under `examples/learn/`

The test suite's examples integration sweep (`test/ExamplesSpec.hs`)
lints and emits every `*.logic` file found directly inside `examples/`,
expecting each one to pass cleanly with no lint errors. Files in this
pack live one directory deeper, in `examples/learn/`, specifically so
the two files under `examples/learn/negative/` — which are *supposed*
to fail linting — don't get swept into that suite.
