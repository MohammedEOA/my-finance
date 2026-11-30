#!/usr/bin/env bash
# An optional popup is requested by a suffix on the release commit's first line.
first=${1%%$'\n'*}
case "$first" in
  *' بنافذة منبثقة') printf '1\n' ;;
  *) printf '0\n' ;;
esac
