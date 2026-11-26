#!/usr/bin/env bash
# Exit 0 when the commit's first line marks a required update: the word «إلزامي»
# on its own (`v0.9.26 إلزامي` or `[إلزامي]`), never «غير إلزامي». The rest of
# the message and an empty message never make an update required.
first=$(printf '%s\n' "$1" | head -n 1)
[ -n "$first" ] || exit 1
FIRST="$first" perl -CSDA -Mutf8 -e '
  my $t = $ENV{FIRST}; utf8::decode($t);
  $t =~ s/غير\s+إلزامي//g;
  exit($t =~ /(?<!\p{L})إلزامي(?!\p{L})/ ? 0 : 1);
'
