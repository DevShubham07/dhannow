#!/usr/bin/env bash
# Temporary CI diagnostic: turn the useful part of a failed step's output into
# check-run annotations, which are readable through the REST API without log access.
# Usage: annotate_failure.sh LOGFILE TITLE [GREP_REGEX]
set -u
log="$1"; title="$2"; pattern="${3:-.}"
[ -f "$log" ] || { echo "::error title=$title::no log at $log"; exit 0; }
grep -E -- "$pattern" "$log" | grep -v -E '^\s*$' | head -120 > /tmp/annot.txt || true
[ -s /tmp/annot.txt ] || tail -60 "$log" > /tmp/annot.txt
# Up to 9 annotations of ~14 lines each; %0A is a newline inside an annotation.
split -l 14 -d /tmp/annot.txt /tmp/annot_part_
n=0
for f in /tmp/annot_part_*; do
  n=$((n+1)); [ "$n" -gt 9 ] && break
  msg=$(sed -e 's/%/%25/g' -e 's/\r//g' "$f" | awk 'BEGIN{ORS="%0A"} {print}')
  echo "::error title=$title ($n)::$msg"
done
rm -f /tmp/annot_part_* /tmp/annot.txt
