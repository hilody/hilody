#!/usr/bin/env bash
# Repeat a PR's changed test files N times (flake proof). Used by
# .github/workflows/repeat-tests.yml; never loop locally (shared machine, see
# .claude/rules/parallel-worktrees.md "Test Runs").
#
#   tool/repeat_tests.sh select <base> <head>
#       Prints "runs <n>" then one test file per line: `test/**/*_test.dart` and
#       `packages/<source package>/test/**/*_test.dart` (source_packages below;
#       also directly under test/; other packages are not covered)
#       added/modified/renamed between <base>...<head>, plus the paths listed in
#       .github/repeat-tests.txt, but only when that file is in the diff itself.
#       List file: one path per line, `#` comments, optional first entry `runs: <1..50>`.
#       Every selected path (diff or list) must match PATH_RE below,
#       else exit 1 (no spaces, no shell metacharacters ever reach `flutter test`).
#       Exit 1 also when nothing is left to repeat.
#   tool/repeat_tests.sh plan <runs> [min-runners]
#       Prints `per=<runs per runner>` and `matrix=<json>`. Runners = max(min-runners
#       (default 4), ceil(runs / 5)), capped at 10 and at runs, so per <= 5 for runs <= 50
#       (5 x 10 min timeout + setup fits the 60 min job limit). Also `total=<per * runners>`,
#       the number of runs that really execute (summary checks it).
#   tool/repeat_tests.sh run <runs> <files...>
#       Runs `flutter test` <runs> times, never stopping at a red run. Package files run
#       from their package, app files from the root; one run holds all of them. Writes
#       $REPEAT_OUT (default repeat-results) with runs.tsv (run, exit) and
#       failures.tsv (run, file, test) and a summary.md; exit 1 if any run was red.
#       Each run is limited to $REPEAT_TIMEOUT (default 10m); a timeout is a red run.
#       Needs `flutter gen-l10n` done and jq.
#   tool/repeat_tests.sh once <json-prefix> <files...>
#       One run (used by `run`): writes <json-prefix>-app.json and one
#       <json-prefix>-<package>.json per package with files; exit 1 if any part was red.
#   tool/repeat_tests.sh summary <dir> <expected-total> <files...>
#       Merges the runs.tsv / failures.tsv found under <dir> into markdown on
#       stdout (green / red runs per file); exit 1 if any run was red or fewer
#       than <expected-total> runs were recorded (missing artifacts).
set -euo pipefail

LIST=.github/repeat-tests.txt
DEFAULT_RUNS=20
DEFAULT_RUNNERS=4
MAX_RUNNERS=10
MAX_PER_RUNNER=5
DEFAULT_TIMEOUT=10m   # per run; MAX_PER_RUNNER x this + setup must stay under the job timeout (60 min)
source_packages=(hilody_source_api hilody_subsonic hilody_webdav)
PATH_RE="^(packages/($(IFS='|'; echo "${source_packages[*]}"))/)?test/"'[A-Za-z0-9_./-]+_test\.dart$'

die() { echo "::error::$*" >&2; exit 1; }

cmd_select() {
  local base=${1:?base} head=${2:?head}
  local runs=$DEFAULT_RUNS
  local -a files=() tests=(':(glob)test/**/*_test.dart') support=(test/)
  local p
  for p in "${source_packages[@]}"; do
    tests+=(":(glob)packages/$p/test/**/*_test.dart")
    support+=("packages/$p/test/" "packages/$p/lib/src/testing/")
  done
  # NUL-separated (no C-quoting); ':(glob)' so `**/` also matches test/x_test.dart.
  mapfile -d '' -t files < <(git diff -z --name-only --diff-filter=AMR "$base...$head" -- "${tests[@]}")
  local f
  for f in "${files[@]}"; do
    [[ $f =~ $PATH_RE ]] || die "changed test path '$f' has characters outside [A-Za-z0-9_./-]; rename it"
  done

  # Support files changed: their users are not guessed.
  if git diff -z --name-only --diff-filter=AMRD "$base...$head" -- "${support[@]}" \
    | grep -zv '_test\.dart$' | grep -qz .; then
    echo "::notice::A test support file changed; its users are not guessed. List them in $LIST." >&2
  fi

  # The list is read only when this PR changes it, so a stale copy on dev is inert.
  if git diff --name-only --diff-filter=AMR "$base...$head" -- "$LIST" | grep -q .; then
    local line first=1 path
    while IFS= read -r line || [ -n "$line" ]; do
      line=${line%%#*}
      line=$(printf '%s' "$line" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
      [ -n "$line" ] || continue
      if [ "$first" = 1 ] && [[ $line =~ ^runs:[[:space:]]*([0-9]+)$ ]]; then
        runs=${BASH_REMATCH[1]}
        { [ "$runs" -ge 1 ] && [ "$runs" -le 50 ]; } || die "$LIST: runs must be 1..50, got $runs"
        first=0
        continue
      fi
      first=0
      path=$line
      [[ $path =~ $PATH_RE ]] || die "$LIST: '$path' must be a test/**/*_test.dart or packages/<source package>/test/**/*_test.dart path"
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
  # Keep per-runner runs <= MAX_PER_RUNNER by adding runners (a hung suite then still
  # ends by its own per-run timeout, not by the job limit, so summary rows survive).
  local need=$(((runs + MAX_PER_RUNNER - 1) / MAX_PER_RUNNER))
  [ "$runners" -ge "$need" ] || runners=$need
  [ "$runners" -le "$MAX_RUNNERS" ] || runners=$MAX_RUNNERS
  [ "$runners" -le "$runs" ] || runners=$runs
  local per=$(((runs + runners - 1) / runners))
  echo "per=$per"
  echo "total=$((per * runners))"
  local m="" i
  for ((i = 1; i <= runners; i++)); do m+="${m:+,}$i"; done
  echo "matrix={\"runner\":[$m]}"
}

# jq: failing tests of one json report as "<file>\t<test name>" (loading errors included).
# shellcheck disable=SC2016
# suite.path is absolute (verified on Flutter 3.47.4): $ws is stripped so it equals the
# path of the files list (package files keep their prefix).
FAILED_JQ='
  (map(select(.type=="suite") | {key:(.suite.id|tostring), value:(.suite.path | ltrimstr($ws + "/"))}) | from_entries) as $suite
  | (map(select(.type=="testStart") | {key:(.test.id|tostring), value:.test}) | from_entries) as $t
  | map(select(.type=="testDone" and .hidden!=true and (.result=="error" or .result=="failure")))
  | .[] | $t[(.testID|tostring)] as $x
  | [($suite[($x.suiteID|tostring)] // "?"), ($x.name | gsub("[\t\n|]"; " "))] | @tsv'

cmd_once() {
  local json=${1:?json-prefix}; shift
  [[ $json == /* ]] || json=$PWD/$json
  local -a app=() pkg=()
  local f p rc=0
  for f in "$@"; do
    p=${f#packages/}
    p=${p%%/*}
    [[ $f == packages/* && " ${source_packages[*]} " == *" $p "* ]] || app+=("$f")
  done
  if [ "${#app[@]}" -gt 0 ]; then
    flutter test --reporter expanded --file-reporter "json:$json-app.json" "${app[@]}" || rc=1
  fi
  for p in "${source_packages[@]}"; do
    pkg=()
    for f in "$@"; do
      if [[ $f == "packages/$p"/* ]]; then pkg+=("${f#"packages/$p"/}"); fi
    done
    [ "${#pkg[@]}" -gt 0 ] || continue
    (cd "packages/$p" && flutter test --reporter expanded --file-reporter "json:$json-$p.json" "${pkg[@]}") || rc=1
  done
  return "$rc"
}

cmd_run() {
  local runs=${1:?runs}; shift
  [ "$#" -gt 0 ] || die "no test files"
  local out=${REPEAT_OUT:-repeat-results} label=${REPEAT_RUNNER:-1} i rc red=0
  mkdir -p "$out"
  : > "$out/runs.tsv"; : > "$out/failures.tsv"
  for ((i = 1; i <= runs; i++)); do
    echo "::group::run $label.$i of $runs"
    rc=0
    # One timeout around all parts: the limit is per run.
    timeout -k 30s "${REPEAT_TIMEOUT:-$DEFAULT_TIMEOUT}" "$BASH" "$SELF" once "$out/run-$i" "$@" || rc=$?
    echo "::endgroup::"
    printf '%s.%s\t%s\n' "$label" "$i" "$rc" >> "$out/runs.tsv"
    if [ "$rc" -ne 0 ]; then
      red=1
      local before; before=$(wc -l < "$out/failures.tsv")
      if [ "$rc" -eq 124 ]; then
        printf '%s.%s\t*\t(timeout after %s)\n' "$label" "$i" "${REPEAT_TIMEOUT:-$DEFAULT_TIMEOUT}" >> "$out/failures.tsv"
      else
        # One file at a time: test ids start again in each.
        local json
        for json in "$out/run-$i"-*.json; do
          [ -f "$json" ] && jq -rs --arg ws "$PWD" "$FAILED_JQ" "$json" 2>/dev/null || true
        done | sort -u \
          | awk -F'\t' -v r="$label.$i" '{print r "\t" $1 "\t" $2}' >> "$out/failures.tsv" || true
      fi
      # Nonzero exit with nothing parsed (crash, timeout): never lose the red run.
      if [ "$(wc -l < "$out/failures.tsv")" = "$before" ]; then
        printf '%s.%s\t*\t(exit %s, no failing test parsed)\n' "$label" "$i" "$rc" >> "$out/failures.tsv"
      fi
    fi
    command rm -f "$out/run-$i"-*.json
  done
  cmd_summary "$out" "$runs" "$@" | tee "$out/summary.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  [ "$red" = 0 ]
}

cmd_summary() {
  local dir=${1:?dir} expected=${2:?expected-total}; shift 2
  [[ $expected =~ ^[0-9]+$ ]] || die "bad expected total: $expected"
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
  if [ "$total" -lt "$expected" ]; then
    echo
    echo "**Only $total of $expected expected runs were recorded (missing artifacts or a runner died).**"
    echo "::error::only $total of $expected expected runs recorded" >&2
    return 1
  fi
  [ "$red" = 0 ]
}

SELF=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")

case ${1:-} in
  select) shift; cmd_select "$@" ;;
  plan) shift; cmd_plan "$@" ;;
  run) shift; cmd_run "$@" ;;
  once) shift; cmd_once "$@" ;;
  summary) shift; cmd_summary "$@" ;;
  *) echo "usage: tool/repeat_tests.sh select <base> <head> | plan <runs> [runners] | run <runs> <files...> | once <json-prefix> <files...> | summary <dir> <expected-total> <files...>" >&2; exit 2 ;;
esac
