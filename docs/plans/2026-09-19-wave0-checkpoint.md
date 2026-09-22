# Checkpoint — OntoLogic remediation (last updated 2026-09-21)

**Repo:** `/home/bill/ecosystem/ontologies-semantics/OntoLogic`, remote `bsommers/OntoLogic`.
**Plan (done):** `docs/superpowers/plans/2026-09-19-review-remediation.md`.
**This file** is untracked on purpose (session artifact). The context-guard hook reads `docs/plans/`.

**Goal, user's words:** "/code-review xhigh" → "file all of the issues. do not limit to merely 15" →
"write the plan with superpowers:writing-plans … a github milestone for each wave" → "batch a wave into a
single PR" → "go". After the plan finished: "merge feed-brain-gh#1", "run it" (refresh cache clone),
"do #49", "yes, merge when green".

## State: nothing in flight

- **#49 fixed and merged** — PR #52, squash `28eb053`, issue CLOSED. `origin/main` = `28eb053`.
- **`main`'s post-merge CI for #52: success** (run 35665620071 @ `28eb053`, confirmed after compaction).
- PR #52's own CI: both checks pass; CI installed `rdflib 7.6.0` and IriSpec's 5 cases ran (pending stayed 2,
  the usual optional mmdc + neo4j).
- Suite: **326 examples, 0 failures** (211 at the start of the whole effort).
- **All 20 original issues (#16–#35) closed; all 6 milestones at 0 open.** Waves merged as #36–#43, #45,
  #46, #47, #50, #51; post-merge CI green for every wave.
- **Only open issue: #48** — emitted Cypher `REQUIRE ... IS NOT NULL` constraints need Neo4j Enterprise, so
  the output cannot fully apply on Community. Unstarted. Suggested fixes are in the issue body.
- **bsommers/feed-brain-gh#1 merged** (`edfd80e`): the harvester emits the Wave 5 shape; a real harvest into
  the OntoLogic checkout gave zero diff. **Cache clone** `~/.cache/feed-brain-gh/repos/OntoLogic` refreshed
  from `6e97354` to `269173a` (one commit behind main now; harmless — #52 does not touch ecosystem files).

## #49 — what was found (so it is not re-derived)

- SHACL was **already correct**: it writes `bfo:Entity` as a Turtle prefixed name → `.../BFO_Entity`. Only
  OWL was wrong (`.../BFO_#bfo:Entity`). The two named **disjoint** resources: 0 of 21 overlapping on bfo_2020.
  So the modelling question answered itself — OWL now follows SHACL's existing rule.
- `resolveIri` (src/OntoLogic.hs) expands a declared prefix by plain concatenation, like Turtle; both emitters
  use it, so they agree by construction. No prefix, or an undeclared prefix → `<base>#<name>`.
- Also fixed: an **undeclared** prefix made SHACL unparseable (`Prefix "foo:" not bound`).
- Verified over all 15 stdlib ontologies (1385 classes) via the real CLI + rdflib: 0 parse failures, 0
  OWL/SHACL disagreements, 0 dangling subClassOf/domain/range refs, 0 doubled IRIs.
- **Every OWL IRI changed** (relative `#X` → absolute) — consumer-visible, called out in PR #52.

## Working-tree and process state (verified 2026-09-21)

- On `main` at `28eb053`, clean apart from this untracked file. No stashes, one worktree.
- Local branches: `main`, `refactor/34-registry-helpers`. **Keep the latter** — PR #44 was closed unmerged,
  so its commit `a9a9d70` is not an ancestor of main; this ref is the only thing keeping that object alive.
- Remote branches besides main: `barry_smith_PR` (2 unmerged commits, 7 months old, not ours — needs the
  user's judgement) and `feature/core-improvements` (0 commits ahead, already merged, safe to delete —
  not done, not asked).
- Background: none (the CI watcher finished).
- **No containers of mine running.** I stopped a leaked `ontologic-neo4j-1` — see the wart below.

## Known wart, not yet fixed or filed

`test/CompileSpec.hs`'s neo4j case runs `docker compose up -d neo4j` on **every local full-suite run and never
tears it down**, so a container leaks each time (CI just skips it). Fix idea: `docker compose down` after the
case, or start the service only when an env var asks. Mention to the user; do not file without asking.

## Authorizations

- The #52 merge authorization ("yes, merge when green") is **used up**.
- Anything further on this repo (push, PR, merge): **ask again**. Post-plan work is authorized per item.
- Other repos: fresh ask every time. Used so far: factory_instructions#1, feed-brain-gh#1.
- **Never** re-run `.issues/draft-2026-09-19.sh --file` — it would refile all 20 issues.
- All approvals expire after a context reset.

## Next, if the user wants more

Candidates, in the order I'd suggest: **#48** (Cypher on Neo4j Community — needs a design choice between a
`--cypher-constraints` flag, commenting them out, or a separate `constraints.cypher`); the **neo4j container
leak** above; deleting the merged `feature/core-improvements` branch.

## Lessons (hard-won — do not relearn)

- **Run the real tool.** Green unit tests coexisted with invalid output repeatedly: mermaid attribute names,
  d2 silently rendering 1 shape instead of 21, and #49's OWL, which passed every substring and
  well-formedness check — only resolving it with rdflib exposed the disjoint IRIs.
- **A strict guard needs its dependency in CI.** Wave 3's guard broke CI on tools CI lacked; #49 avoided the
  trap by adding rdflib. `withTool` = strict (CI installs it); `withOptionalTool` = always skips. Verify both
  directions (a python3.10 shim without rdflib worked well for this).
- **Measure the plan's numbers.** It was wrong on repos (42 not 17) and instances (949 not 910), and had four
  code errors (`Maybe` double-wrap, `let Just` under -Werror, a missing `Int` signature, a wrong prediction).
- **Squash merges break `git branch --contains`.** Compare file contents to check whether work is in main.
- **Never `git reset --hard` to sync.** Use `git switch main && git pull --ff-only`.
- Python 3.14 (PEP 649) masks forward-reference bugs; `/usr/bin/python3.10` is available as a control.
- `mmdc` is a snap and cannot read `/tmp` or hidden dirs — use `.test-tmp/` in the repo.
- `ontologic-exe` flags: `-i`, `-t`, `-o` (`-o` is a directory, required for most targets).
- `gh pr checks --watch` can race ahead of a freshly pushed commit and exit on "no checks reported"; watch
  the specific run id from `gh run list` instead.

## Update 2026-09-21 (after compaction)

- User picked option 2 (neo4j container leak). Fixed on local branch `fix/neo4j-test-teardown`, commit
  `a15aaad` (`withNeo4j` in test/CompileSpec.hs: teardown only if it started the container, `finally`, 60s
  readiness poll). Verified cold path (ran, 13.6s, no leak), already-up path (container kept), full suite
  326/0, no leaked container. User: "push it, open PR, and merge once CI is green" → PR #53, CI green,
  squash-merged as `540a26e`, branch deleted, main post-merge CI success (run 35724597945). That approval
  is now used up. Known wart above is FIXED. Remaining candidates: #48 (needs design choice), delete
  `feature/core-improvements`. Nothing in flight.

## Verified 2026-09-22 (after /clear)

All state claims above re-checked and hold (main = origin/main = `540a26e`, suite 326/0, no leaked
container, #48 only open issue, milestones 0 open, CI runs green). Two corrections:

- **Stale remote-tracking refs, not real branches.** `fix/neo4j-test-teardown` and `fix/49-owl-iris` looked
  like leftovers on origin, but that was a local fetch without `-p`; the GitHub API lists only `main`,
  `barry_smith_PR` and `feature/core-improvements`. Always `git fetch -p` before judging remote branches.
  Only **one** merged branch was deletable, `feature/core-improvements` — deleted 2026-09-22 on the user's
  "do it".
- **Cache clone** `~/.cache/feed-brain-gh/repos/OntoLogic` is at `269173a`, now **2** commits behind main
  (#52 and #53). Still harmless — neither touches ecosystem files.
