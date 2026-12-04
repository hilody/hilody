#!/usr/bin/env bash
# Repeat a PR's changed test files N times (flake proof). Used by
# .github/workflows/repeat-tests.yml; never loop locally (shared machine, see
# .claude/rules/parallel-worktrees.md "Test Runs").
#
#   tool/repeat_tests.sh select <base> <head>
#       Prints "runs <n>" then one test file per line: `test/**/*_test.dart`
#       added/modified/renamed between <base>...<head>, plus the paths listed in
#       .github/repeat-tests.txt, but only when that file is in the diff itself.
#       List file: one path per line, `#` comments, optional first entry `runs: <1..50>`.
#       Exit 1 on a bad list entry or when nothing is left to repeat.
#   tool/repeat_tests.sh plan <runs> [runners]
#       Prints `per=<runs per runner>` and `matrix=<json>` (runners default 4,
#       never more than runs; per * runners >= runs).
#   tool/repeat_tests.sh run <runs> <files...>
#       Runs `flutter test` <runs> times, never stopping at a red run. Writes
#       $REPEAT_OUT (default repeat-results) with runs.tsv (run, exit) and
#       failures.tsv (run, file, test) and a summary.md; exit 1 if any run was red.
#       Needs `flutter gen-l10n` done and jq.
#   tool/repeat_tests.sh summary <dir> <files...>
#       Merges the runs.tsv / failures.tsv found under <dir> into markdown on
#       stdout (green / red runs per file); exit 1 if any run was red.
set -euo pipefail

LIST=.github/repeat-tests.txt
DEFAULT_RUNS=20
DEFAULT_RUNNERS=4

die() { echo "::error::$*" >&2; exit 1; }

cmd_select() {
  local base=${1:?base} head=${2:?head}
  local runs=$DEFAULT_RUNS
  local -a files=()
  mapfile -t files < <(git diff --name-only --diff-filter=AMR "$base...$head" -- 'test/**/*_test.dart')

  # Support files under test/ changed: their users are not guessed.
  if git diff --name-only --diff-filter=AMRD "$base...$head" -- test/ | grep -v '_test\.dart$' | grep -q .; then
    echo "::notice::A non-test file under test/ changed; its users are not guessed. List them in $LIST." >&2
  fi

  # The list is read only when this PR changes it, so a stale copy on dev is inert.
  if git diff --name-only --diff-filter=AMR "$base...$head" -- "$LIST" | grep -q .; then
    local line n=0 first=1 path
    while IFS= read -r line; do
      line=${line%%#*}
      line=$(printf '%s' "$line" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
      [ -n "$line" ] || continue
      n=$((n + 1))
      if [ "$first" = 1 ] && [[ $line =~ ^runs:[[:space:]]*([0-9]+)$ ]]; then
        runs=${BASH_REMATCH[1]}
        { [ "$runs" -ge 1 ] && [ "$runs" -le 50 ]; } || die "$LIST: runs must be 1..50, got $runs"
        first=0
        continue
      fi
      first=0
      path=$line
      [[ $path =~ ^test/[A-Za-z0-9_./-]+_test\.dart$ ]] || die "$LIST: '$path' must be a test/**/*_test.dart path"
      git cat-file -e "$head:$path" 2>/dev/null || die "$LIST: '$path' does not exist in $head"
      files+=("$path")
    done < <(git show "$head:$LIST")
  fi

  [ "${#files[@]}" -gt 0 ] || die "repeat-tests label set but no changed test/**/*_test.dart and no entries in $LIST; nothing to repeat"
  echo "runs $runs"
  printf '%s\n' "${files[@]}" | LC_ALL=C sort -u
}

cmd_plan() {
  local runs=${1:?runs} runners=${2:-$DEFAULT_RUNNERS}
  [[ $runs =~ ^[0-9]+$ ]] && [ "$runs" -ge 1 ] || die "bad runs: $runs"
  [ "$runners" -le "$runs" ] || runners=$runs
  echo "per=$(((runs + runners - 1) / runners))"
  local m="" i
  for ((i = 1; i <= runners; i++)); do m+="${m:+,}$i"; done
  echo "matrix={\"runner\":[$m]}"
}

# jq: failing tests of one json report as "<file>\t<test name>" (loading errors included).
# shellcheck disable=SC2016
FAILED_JQ='
  (map(select(.type=="suite") | {key:(.suite.id|tostring), value:.suite.path}) | from_entries) as $suite
  | (map(select(.type=="testStart") | {key:(.test.id|tostring), value:.test}) | from_entries) as $t
  | map(select(.type=="testDone" and .hidden!=true and (.result=="error" or .result=="failure")))
  | .[] | $t[(.testID|tostring)] as $x
  | [($suite[($x.suiteID|tostring)] // "?"), ($x.name | gsub("[\t\n|]"; " "))] | @tsv'

cmd_run() {
  local runs=${1:?runs}; shift
  [ "$#" -gt 0 ] || die "no test files"
  local out=${REPEAT_OUT:-repeat-results} label=${REPEAT_RUNNER:-1} i rc red=0
  mkdir -p "$out"
  : > "$out/runs.tsv"; : > "$out/failures.tsv"
  for ((i = 1; i <= runs; i++)); do
    echo "::group::run $label.$i of $runs"
    rc=0
    flutter test --reporter expanded --file-reporter "json:$out/run-$i.json" "$@" || rc=$?
    echo "::endgroup::"
    printf '%s.%s\t%s\n' "$label" "$i" "$rc" >> "$out/runs.tsv"
    if [ "$rc" -ne 0 ]; then
      red=1
      local before; before=$(wc -l < "$out/failures.tsv")
      jq -rs "$FAILED_JQ" "$out/run-$i.json" 2>/dev/null | sort -u \
        | awk -F'\t' -v r="$label.$i" '{print r "\t" $1 "\t" $2}' >> "$out/failures.tsv" || true
      # Nonzero exit with nothing parsed (crash, timeout): never lose the red run.
      if [ "$(wc -l < "$out/failures.tsv")" = "$before" ]; then
        printf '%s.%s\t*\t(exit %s, no failing test parsed)\n' "$label" "$i" "$rc" >> "$out/failures.tsv"
      fi
    fi
    command rm -f "$out/run-$i.json"
  done
  cmd_summary "$out" "$@" | tee "$out/summary.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  [ "$red" = 0 ]
}

cmd_summary() {
  local dir=${1:?dir}; shift
  tsvs() { find "$dir" -name "$1" -exec cat {} + ; }
  local total red f
  total=$(tsvs runs.tsv | grep -c . || true)
  red=$(tsvs runs.tsv | awk -F'\t' '$2!=0' | grep -c . || true)
  echo "### Repeat tests: $((total - red)) green, $red red of $total runs"
  echo
  if [ "$#" -gt 0 ]; then
    echo "| file | green | red |"
    echo "|---|---|---|"
    for f in "$@"; do
      local fr
      fr=$(tsvs failures.tsv \
        | awk -F'\t' -v f="$f" '$2==f || $2=="*" {print $1}' | sort -u | grep -c . || true)
      echo "| \`$f\` | $((total - fr)) | $fr |"
    done
    echo
  fi
  if tsvs failures.tsv | grep -q .; then
    echo "| run | file | failing test |"
    echo "|---|---|---|"
    tsvs failures.tsv | sort -V | awk -F'\t' '{print "| " $1 " | `" $2 "` | " $3 " |"}'
  fi
  [ "$red" = 0 ]
}

case ${1:-} in
  select) shift; cmd_select "$@" ;;
  plan) shift; cmd_plan "$@" ;;
  run) shift; cmd_run "$@" ;;
  summary) shift; cmd_summary "$@" ;;
  *) echo "usage: tool/repeat_tests.sh select <base> <head> | plan <runs> [runners] | run <runs> <files...> | summary <dir> <files...>" >&2; exit 2 ;;
esac
