#!/usr/bin/env bash
# Render reference pages and assemble the LSP corpus from the runtime facts in
# m2-facts.jsonl, extracting those facts first when asked to.
#
# Usage: scripts/generate_reference.sh [--extract] [EXTRACTOR ARGUMENTS...]
#
# The generator changes far more often than the extractor, and a full
# extraction takes much longer than rendering, so existing facts are reused.
# They are extracted again with --extract (every standard package), when
# extractor arguments such as packages=default,Text choose a corpus, or when
# m2-facts.jsonl is missing.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
m2="${M2_BIN:-$(command -v M2)}"
work="$(mktemp -d "${TMPDIR:-/tmp}/m2book-reference-XXXXXX")"
trap 'rm -rf -- "$work"' EXIT

extract=false
if [[ "${1:-}" == --extract ]]; then
    extract=true
    shift
fi
if (( $# > 0 )) || [[ ! -s m2-facts.jsonl ]]; then
    extract=true
fi

if [[ "$extract" == true ]]; then
    if (( $# == 0 )); then
        "$root/scripts/extract_all_packages.sh" m2-facts.jsonl
    else
        "$m2" --script scripts/extract_m2_facts.m2 m2-facts.jsonl "$@"
    fi
fi

"$m2" --script scripts/render_markdown.m2 m2-facts.jsonl "$work/pages"
"$m2" --script scripts/assemble_jsonl.m2 "$work/pages" m2-facts.jsonl \
    "$work/reference.jsonl" "$work/index.jsonl"

mkdir -p reference
if [[ -e reference/src ]]; then
    mv -- reference/src "$work/previous-pages"
fi
mv -- "$work/pages" reference/src
mv -- "$work/reference.jsonl" m2-reference.jsonl
mv -- "$work/index.jsonl" m2-index.jsonl
