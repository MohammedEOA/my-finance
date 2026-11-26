#!/usr/bin/env bash
# Prints the lowest build still allowed (empty: none) for a new release:
# this build when its commit marks it required, else the one carried in the
# previous public release's notes ($1), so skipping a required build never frees anyone.
# Usage: min_build.sh "<previous release body>" "<commit message>" <this build>
here=$(dirname "$0")
if "$here/is_required.sh" "$2"; then echo "$3"; exit 0; fi
printf '%s\n' "$1" | grep -oE 'min_build: *[0-9]+' | grep -oE '[0-9]+' | tail -n 1 || true
