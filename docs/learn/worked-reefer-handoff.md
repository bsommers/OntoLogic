# Worked Example: The Reefer Handoff

## The situation

A refrigerated shipping container — a "reefer" — arrives on a vessel, gets lowered
onto a yard truck, and is driven to a cold store. Two paper facts travel alongside
it: a temperature limit it must stay under, and a bill of lading describing its
contents. If customs flags the container for inspection, it goes on "customs
hold" and the yard truck must not move it until the hold is lifted. This small,
ordinary logistics scene is enough to show five distinctions that OntoLogic forces
you to make explicit, and that are easy to blur in an informal data model: the
container itself versus the event of moving it, a numeric limit versus a role,
and the paperwork versus the thing the paperwork is about. The full model lives
in `examples/learn/worked-reefer-handoff.logic`; this document walks it section
by section.

## The file, section by section

**BFO upper fragment.** The file opens with a trimmed copy of the Basic Formal
Ontology (BFO) spine also used in `examples/bfo_manufacturing.logic`:
`Entity` splits into `Continuant` (things that persist, like the container) and
`Occurrent` (things that happen, like the handoff). Under `Continuant`,
`Object` is for independent things with their own identity; `Quality` and
`Role` are "specifically dependent" — they only exist because some object
has or bears them; and `InformationContentEntity` is "generically dependent" —
content that could in principle be copied onto a different physical carrier.
Only the nodes this story actually uses are copied in (no `Function`,
`ProcessBoundary`, or `SpatiotemporalRegion`), and the file does not import
`ontologic-lib` — it is self-contained, so a newcomer can read every ancestor
of every concept without leaving the file.

**Domain concepts.** Five concepts hang off that spine, one per distinction
the story needs:
- `ReeferContainer` is an `Object` — it has its own identity and keeps it as
  it moves.
- `TemperatureLimit` is a `Quality` — not a `Process`. It is a magnitude the
  container *has*, the same way a BFO `Quality` like "mass" or "color" is a
  dependent feature of its bearer, not an event with a start and an end.
- `CustomsHold` is a `Role` — something a container can acquire and later
  lose while remaining the same container. It is deliberately not a subclass
  of `ReeferContainer`; a container on hold is still fully a `ReeferContainer`
  that happens to bear one more role.
- `BillOfLading` is an `InformationContentEntity` — it is information *about*
  the container, carried on paper or in a database row, and is a different
  kind of thing from the steel box it describes.
- `YardMove` is a `Process` — it covers either leg of the handoff (vessel to
  truck, or truck to cold store). A process is an occurrent: it starts, it
  runs, it ends, and then it is simply over, unlike the container or its
  limit, which persist.

**Relations.** Five `def-property` lines connect the pieces: `bearer_of`
(`Object` to `Role`) and `participates_in` (`Object` to `Process`) are the
same two general BFO relations used in `examples/bfo_manufacturing.logic`.
`has_quality` (`Object` to `Quality`) says an object has a quality, and
`setpoint_c` (`Quality` to `Integer`) puts the actual number on the quality,
not on the container — the container has a quality, and the quality has a
value. `describes` (`InformationContentEntity` to `Object`) links a bill of
lading to the container it is about without ever equating the two.

**Axioms.** There are exactly two, each doing one job:
1. *A reefer on customs hold must not start a yard move.* Written as
   `forall c, implies (ReeferContainer c AND exists h: CustomsHold h AND
   bearer_of c h) (not exists m: YardMove m AND participates_in c m)`. The
   antecedent is kept fully explicit — "is a reefer" *and* "bears a customs
   hold role" — on purpose. Collapsing it to an unconditional "no moves" rule
   would be a stronger, wrong claim; keeping the conditional means the rule
   only fires in the one situation it is actually about.
2. *The setpoint has a visible upper bound.* Written as `forall q, implies
   (TemperatureLimit q) (lt setpoint_c 5)`. This mirrors the
   `Refrigerator`/`temperature` axiom already shipped in
   `examples/dough_factory.logic`: a general numeric property (`setpoint_c`
   is declared on `Quality`), narrowed by an axiom on the one subtype
   (`TemperatureLimit`) that must obey the bound. `5` is picked only so the
   bound is obvious at a glance, not because it is realistic — real reefer
   setpoints are usually negative.

**One named individual.** `(def-individual MRKU1234567 ReeferContainer)`
declares one concrete container. OntoLogic identifiers must start with a
letter or underscore; `MRKU1234567` starts with a letter, so it parses as
written. The brief says to fall back to `Mrku1234567` if the parser rejects a
leading digit — that fallback is not needed here, because ISO 6346 container
codes (the real-world standard for container IDs) always start with a
four-letter owner prefix, never a digit. The leading-digit problem is real for
other identifier schemes (purely numeric lot numbers, for instance); it just
does not arise for this one.

## Running it

Lint the file from the repository root:

```bash
stack exec ontologic-exe -- -i examples/learn/worked-reefer-handoff.logic -t lint
```

This checks the concept hierarchy, property domains/ranges, and axiom shapes
without generating any output files — it is the right first command for any
new `.logic` file.

## What the other targets are for

- **`-t python`** emits Pydantic models, one class per concept, with fields
  for each property typed by its declared range (`Integer`, `Boolean`, a
  related concept, …). Useful once you want to validate real JSON payloads
  against this model in application code.
- **`-t sql`** emits PostgreSQL DDL — one table per concept, columns for
  properties, foreign keys for relations where that makes sense. Useful for
  standing up a relational store that enforces the same shape.
- **`-t mermaid`** emits a class diagram (`classDiagram` syntax) showing the
  concept hierarchy and properties as a picture, with axioms that could not
  be turned into a field constraint appended as comments. Useful for a
  README or a design review where people want to see the shape before
  reading the `.logic` source.

None of these targets are run here; this file only describes what each one
is for.

## Three mistakes this model is designed to prevent

1. **Logic drift.** Without the explicit antecedent in axiom 1, it is easy to
   accidentally write (or later "simplify" into) an unconditional rule like
   "reefers never move," which is false — most reefers move constantly. Lint
   on a concrete `.logic` file catches this kind of drift before it reaches a
   solver or a generated schema, because the condition that triggers the rule
   is right there in the text, not implied by a comment.
2. **Role-as-type.** Modeling "customs hold" as a subclass of
   `ReeferContainer` (e.g. `HeldReeferContainer`) would force every container
   to permanently change its type the moment it is held, and back again when
   released — and anything that referenced the base type would stop matching.
   Modeling it as a `Role` an `Object` bears, via `bearer_of`, lets the same
   individual gain and lose the role without ever changing its fundamental
   type.
3. **Information-as-object.** Treating the bill of lading as a field on
   `ReeferContainer` (or worse, as the same individual) conflates a document
   with the physical thing it describes — two bills of lading can describe
   one container over its life, and one bill of lading template can in
   principle describe many shipments. Giving `BillOfLading` its own
   `InformationContentEntity` concept and linking it with `describes` keeps
   the document and the container separately identifiable.

## What this file deliberately does not cover

- No SMT solving, satisfiability checking, or consistency proof over the
  axioms — this is a lint-level teaching example, not a reasoning exercise.
- No full custody chain state machine (held → released → moved → delivered).
  Only the one rule that matters for the story (hold blocks move) is modeled.
- No vessel, cold store, or yard-truck concepts. The story mentions them for
  color; only the container, the move, the limit, the role, and the paperwork
  are declared, because those are the five distinctions the exercise is
  teaching.
- No cardinality, default values, or import/namespace declarations — those
  are real OntoLogic features, just not ones this particular story needs.
