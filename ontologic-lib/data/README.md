# `ontologic-lib/data/`

Generated **instance data**. Nothing here is hand-edited, and nothing here is a `.logic` file:
the DSL has no form for declaring an individual, so instances live in Turtle instead.

## `ecosystem_symbols.ttl`

One instance per exported code symbol across the ecosystem's repositories, typed
`sys:CodeSymbol`, with a `sys:definedIn` triple naming the repository that defines it.
The class layer it depends on — `sys:CodeSymbol`, `sys:Repository`, `sys:definedIn` and the
BFO bridge classes — is declared in [`../ecosystem.logic`](../ecosystem.logic).

**Source:** the `Exported Symbols & AST Catalog` tables in `feed-brain-gh`'s
`docs/repos/*.md`, harvested by `scripts/harvest_ast_to_ontologic.py` in that repository.

### The counts, and a correction

| Number | Meaning |
|---|---|
| 1009 | table rows matched across 65 markdown files |
| 949 | distinct (repository, symbol) pairs — what this file contains |
| 910 | distinct symbol *names*, ignoring which repository defines them |
| 42 | repositories contributing at least one symbol |

Commit `6e97354` ("harvest 1009 cross-ecosystem AST symbols") took its figure from the
harvester, which prints the row count labelled "unique"
(`harvest_ast_to_ontologic.py`, the `Harvested … unique symbols` line). The de-duplication
to 910 happened later, when the file was written. Nothing was ever dropped; only the label
was wrong.

Symbols are keyed by **repository and name** rather than name alone. 15 names occur in more
than one repository — `activate`, for instance, is defined in both `OntoLogic` and
`flowscope` — so keying on the name alone silently merged 39 distinct symbols into one.

### Regenerating

The harvester writes to a cache clone (`~/.cache/feed-brain-gh/repos/OntoLogic`), not to a
working copy, so this file reaches the repository by a copy step. Until that is changed
upstream, check both the class layer and this file after any harvest, and confirm the
`# symbols:` header matches the number of `a sys:CodeSymbol` lines — `test/EcosystemSpec.hs`
asserts exactly that.
