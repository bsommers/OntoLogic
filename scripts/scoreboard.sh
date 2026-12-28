#!/usr/bin/env bash
# scripts/scoreboard.sh
# Prints the v1.9 scoreboard: per-backend counts of right, wrong, unknown, error
# and timeout verdicts over the ground-truth corpus (test/corpus/ plus the
# conflict fixtures in test/fixtures/domains/), the Z3/CVC5 disagreements over
# examples/, ontologic-lib/ and test/fixtures/, and the corpus size.
#
# Usage: scripts/scoreboard.sh [-T SECONDS] [-j JOBS] [-b z3,cvc5,vampire,native]
#                              [--details] [--no-agreement]
#                              [--write-known-wrong FILE] [--write-disagreements FILE]
# The default -T 10 matches the limits test/corpus/known-wrong.txt was measured with
# (CorpusSpec with ONTOLOGIC_CORPUS_FULL=1).
set -euo pipefail
cd "$(dirname "$0")/.."

out=.stack-work/scoreboard
mkdir -p "$out"
stack build --silent
stack exec -- ghc -O1 -threaded -rtsopts "-with-rtsopts=-N" -Wall \
    -itest -outputdir "$out" -o "$out/scoreboard" scripts/Scoreboard.hs >/dev/null
exec "$out/scoreboard" "$@"
