# ontology/ — component ontology (generated)

Written by the DarkOS ontology spider (`factory_instructions/src/darkos/control/ontology.py`).
Every ecosystem repository carries this layout, so the conventions here are the spider's, not this repo's:

- `component.logic` — this repository as a DSL concept, imported from `factory_domain.logic` (vendored into `ontologic-lib/`).
- `component_schema.ttl` — the same node in RDF, where the spider declares it as an individual.
- `bfo_binding.cql` — the same node as an OpenCypher graph binding.

Regenerate with the spider rather than editing by hand. For the seeded BFO bindings, see [`.ontology/`](../.ontology/README.md).

## Known upstream inconsistencies

These are spider conventions shared by all repositories, not defects in this one, and are tracked
upstream against `factory_instructions` rather than patched here:

- `component.logic` declares the repo node as a **subclass** of `dsf:DarkSoftwareFactory`, while
  `component_schema.ttl` and `bfo_binding.cql` treat it as an **individual**.
- The `.logic` IRI base is `<repo>/ontology#` and the TTL base is `<repo>/`, so the same node has two IRIs.
- `bfo_binding.cql` MERGEs on the whole property map, so changing `poset_tier` creates a second node
  instead of updating the first.
