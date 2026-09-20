# Ontological Semantic Binding: OntoLogic

This directory contains the non-destructive semantic bindings mapping this repository to the Basic Formal Ontology (BFO) 2020 framework.

## Contents
- `bfo_binding.cql`: OpenCypher graph mappings.
- `domain_schema.ttl`: RDF/Turtle domain schemas.

## Relationship to `ontology/`

`.ontology/` holds bindings seeded by the ecosystem pipeline (step 6 of `docs/DOMAIN_ONTOLOGY_EXPANSION_PLAN.md`).
`ontology/` holds the component ontology written by the DarkOS spider. Different owners, so both are kept.

Note that the files here still carry seed-time placeholders — the domain is named `OntologyLogic` rather
than `OntoLogic`, and `domain_schema.ttl` uses a `bfo:` prefix that does not match BFO 2020's `BFO_nnnnnnn`
IRIs. Both are raised upstream with the generator rather than hand-edited here.
