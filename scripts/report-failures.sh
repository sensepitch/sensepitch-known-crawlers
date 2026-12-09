#!/usr/bin/env bash
#
# Report the source problems from update.sh's stderr for GitHub Actions.
#
#   report-failures.sh summary <update.err> <exit status>
#     Markdown for $GITHUB_STEP_SUMMARY: a table of failures, or a note.
#   report-failures.sh annotations <update.err> <exit status>
#     ::error / ::warning workflow commands, one per failure line.
#
# update.sh reports each problem as `<name>: error: <detail>` or
# `<name>: warning: <detail>` on stderr; other lines are ignored here.
set -euo pipefail

mode=$1 err=$2 status=$3

failures() {
  [[ -f $err ]] || return 0
  grep -E '^[^ ]+: (error|warning): ' "$err" || true
}

# Workflow command data: escape %, CR and LF. Properties also escape : and ,.
escape_data() {
  local s=${1//'%'/'%25'}
  s=${s//$'\r'/'%0D'}
  printf '%s' "${s//$'\n'/'%0A'}"
}
escape_property() {
  local s
  s=$(escape_data "$1")
  s=${s//:/'%3A'}
  printf '%s' "${s//,/'%2C'}"
}

errors=0 warnings=0
case $mode in
  summary)
    rows=()
    while IFS= read -r line; do
      name=${line%%: *} rest=${line#*: }
      level=${rest%%: *} detail=${rest#*: }
      if [[ $level == error ]]; then errors=$((errors + 1)); else warnings=$((warnings + 1)); fi
      rows+=("| \`$name\` | $level | ${detail//|/\\|} |")
    done < <(failures)
    echo "### Update failures"
    echo
    if (( ${#rows[@]} )); then
      echo "$errors error(s), $warnings warning(s). Errors fail the run; warnings are retrieval failures younger than 24 hours."
      echo
      echo '| Source | Level | Detail |'
      echo '| --- | --- | --- |'
      printf '%s\n' "${rows[@]}"
    elif [[ $status != 0 ]]; then
      echo "update.sh exited with status $status without naming a source; see its output below."
    else
      echo 'No failures.'
    fi
    if [[ $status != 0 && $errors == 0 && ${#rows[@]} != 0 ]]; then
      echo
      echo "update.sh exited with status $status without naming a source error; see its output below."
    fi
    echo ;;
  annotations)
    while IFS= read -r line; do
      name=${line%%: *} rest=${line#*: }
      level=${rest%%: *} detail=${rest#*: }
      [[ $level != error ]] || errors=$((errors + 1))
      printf '::%s title=%s::%s\n' "$level" "$(escape_property "$name")" "$(escape_data "$detail")"
    done < <(failures)
    if [[ $status != 0 && $errors == 0 ]]; then
      echo "::error title=update.sh::update.sh exited with status $status without naming a source; see the Update sources log"
    fi ;;
  *)
    echo 'Usage: report-failures.sh summary|annotations <update.err> <exit status>' >&2
    exit 2 ;;
esac
