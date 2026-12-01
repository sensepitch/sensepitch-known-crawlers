#!/usr/bin/env bash
# Upload the release ZIPs in output/ to the root of the Bunny storage zone,
# replacing the previous release at the same stable URLs. Files whose bytes
# are already stored are left untouched, so pollers see no change.
# See "Publish to Bunny Storage" in RELEASE.md.
#
# Needs BUNNY_STORAGE_KEY, the storage zone password. BUNNY_STORAGE_URL
# overrides the storage zone endpoint.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if (( $# )); then
  echo 'Usage: bunny-upload.sh' >&2
  exit 2
fi
: "${BUNNY_STORAGE_KEY:?BUNNY_STORAGE_KEY must hold the storage zone password}"
storage=${BUNNY_STORAGE_URL:-https://storage.bunnycdn.com/data-sensepitch-org}
# The complete archive goes last, after the tier archives.
assets=(output/sensepitch-known-crawlers-{tier1,tier2,tier3,complete}.zip)

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Pass the key in a file so it does not show up in the process list.
printf 'AccessKey: %s\n' "$BUNNY_STORAGE_KEY" > "$work/auth"

# Print the JSON listing of the storage zone root.
list_root() {
  local status
  status=$(curl -sS --retry 3 --header @"$work/auth" --output "$work/listing" \
    --write-out '%{http_code}' "$storage/")
  if [[ $status != 200 ]]; then
    echo "bunny-upload.sh: listing the storage zone returned HTTP $status" >&2
    return 1
  fi
  cat "$work/listing"
}

# Print the stored SHA-256 (upper-case hex) of <name> in <listing>, if any.
stored_checksum() {
  jq -r --arg name "$2" \
    '.[] | select(.ObjectName == $name and (.IsDirectory | not)) | .Checksum // "unknown"' <<< "$1"
}

checksum() {
  local sum
  sum=$(sha256sum "$1")
  sum=${sum%% *}
  printf '%s' "${sum^^}"
}

# Upload <file> as <name>. Bunny rejects the upload if its SHA-256 differs.
upload() {
  curl -fsS --retry 3 -X PUT --header @"$work/auth" \
    --header 'Content-Type: application/octet-stream' \
    --header "Checksum: $(checksum "$1")" \
    --data-binary @"$1" --output /dev/null "$storage/$2"
}

for file in "${assets[@]}"; do
  [[ -f $file ]] || { echo "bunny-upload.sh: missing $file; run scripts/build.sh" >&2; exit 1; }
done

listing=$(list_root)
for file in "${assets[@]}"; do
  name=${file##*/}
  if [[ $(stored_checksum "$listing" "$name") == "$(checksum "$file")" ]]; then
    echo "Unchanged $name"
  else
    upload "$file" "$name"
    echo "Uploaded $name"
  fi
done

# Verify through the storage API; the CDN may still cache the previous release.
listing=$(list_root)
mkdir "$work/stored"
for file in "${assets[@]}"; do
  name=${file##*/}
  test "$(stored_checksum "$listing" "$name")" = "$(checksum "$file")"
  curl -fsS --retry 3 --header @"$work/auth" --output "$work/stored/$name" "$storage/$name"
  cmp "$file" "$work/stored/$name"
done
echo "Verified ${#assets[@]} files in $storage/"
