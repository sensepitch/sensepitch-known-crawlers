#!/usr/bin/env bash
# Print Markdown release notes for <commit>: one line per list changed since
# <previous> with its new, removed and unmodified prefixes between the two
# commits, linked to each commit that changed it on GitHub.
# Without <previous>, the notes say "Initial release." instead.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if (( $# < 2 || $# > 3 )); then
  echo 'Usage: release-notes.sh <owner/repo> <commit> [<previous>]' >&2
  exit 2
fi
repo=$1
commit=$2
previous=${3:-}

range=$commit
if [[ -n $previous ]]; then
  if ! git merge-base --is-ancestor "$previous" "$commit"; then
    echo "release-notes.sh: $previous is not an ancestor of $commit" >&2
    exit 1
  fi
  range=$previous..$commit
fi

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Commits per list path, oldest first.
declare -A commits=()
hash=
while IFS= read -r line; do
  if [[ $line =~ ^commit\ ([0-9a-f]{40})$ ]]; then
    hash=${BASH_REMATCH[1]}
  elif [[ $line == lists/*.json ]]; then
    commits[$line]+="$hash "
  fi
done < <(git log --reverse --no-merges --format='commit %H' --name-only "$range" -- lists/)

# Write <path> at <rev> to <file>, or '-' when it does not exist there.
blob() {
  if [[ -n $2 ]] && git cat-file -e "$2:$1" 2>/dev/null; then
    git show "$2:$1" > "$3"
    echo "$3"
  else
    echo -
  fi
}

changes=
while IFS= read -r name; do
  [[ -n $name ]] || continue
  path=lists/$name.json
  read -r -a hashes <<< "${commits[$path]}"
  new=$(blob "$path" "$commit" "$tmp/new")
  if [[ $new == - ]]; then
    summary='list removed'
  else
    summary=$(python3 lib/iplist.py --prefix-delta "$(blob "$path" "$previous" "$tmp/old")" "$new")
  fi
  if (( ${#hashes[@]} == 1 )); then
    changes+="- **$name**: [$summary](https://github.com/$repo/commit/${hashes[0]})"$'\n'
  else
    links=
    for i in "${!hashes[@]}"; do
      links+="${links:+, }[$((i + 1))](https://github.com/$repo/commit/${hashes[i]})"
    done
    changes+="- **$name**: $summary ($links)"$'\n'
  fi
done < <(for path in "${!commits[@]}"; do
  name=${path#lists/}
  echo "${name%.json}"
done | LC_ALL=C sort)

echo 'Crawler and service IP lists packaged as three tier ZIPs and a complete ZIP for edge proxies.'
echo
echo '## Downloads'
echo
echo 'The ZIPs are attached to this release. The latest release is also published at stable URLs, for polling with conditional requests:'
echo
for archive in tier1 tier2 tier3 complete; do
  echo "- https://data.sensepitch.org/sensepitch-known-crawlers-$archive.zip"
done
echo
if [[ -z $previous ]]; then
  echo 'Initial release.'
  exit 0
fi
echo '## Updated lists'
echo
if [[ -z $changes ]]; then
  echo 'No list changed since the previous release.'
else
  printf '%s\nCompare: https://github.com/%s/compare/%s...%s\n' \
    "$changes" "$repo" "$previous" "$commit"
fi
