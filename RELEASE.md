# Publish the release ZIPs to GitHub and Bunny Storage

The `release` workflow (`.github/workflows/release.yml`) runs these steps on GitHub for the head of `main`. It reads the storage zone password from the `BUNNY_STORAGE_KEY` repository secret. Start it from the Actions tab or with `gh workflow run release.yml`. It does nothing when that commit is already released and resumes a leftover draft for the same commit. The steps below do the same by hand.

Run these commands in Bash from the repository root. Use a clean checkout of `main` at the commit you want to publish, already pushed to GitHub. You need Python 3 with PyYAML, `jq`, `sha256sum`, and an authenticated GitHub CLI with write access to the repository.

## Build and identify the snapshot

Run the code blocks in order in the same shell. If a check fails, resolve it before moving on.

```bash
set -euo pipefail
repo=sensepitch/sensepitch-known-crawlers
sha=$(git rev-parse HEAD)
tag=$(git show -s --format=%cd --date=format:%Y.%m.%d.%H "$sha")
assets=(output/sensepitch-known-crawlers-{tier1,tier2,tier3,complete}.zip)

test -z "$(git status --porcelain)"
test "$(gh api "repos/$repo/branches/main" --jq .commit.sha)" = "$sha"
bash scripts/build.sh
printf 'Release %s targets %s\n' "$tag" "$sha"
```

The tag uses the committer timestamp in the commit's recorded time zone. For example, `2026-11-26T19:46:48+08:00` yields `2026.11.26.19`.

## Upload the draft

Check for an existing release with `gh release view "$tag" --repo "$repo"`. If it finds a draft for the same commit, resume it as described below. If a release is already published or the tag exists separately, inspect it and stop. Two commits in the same recorded hour can produce the same tag.

The notes list the stable download URLs and each list changed since the latest published release with its new, removed and unmodified prefixes, linked to its update commits. `scripts/release-notes.sh` needs the history back to that release, so fetch it first in a shallow clone. For the first release, leave out the previous commit.

```bash
refs=$(gh api "repos/$repo/git/matching-refs/tags/$tag")
jq -e --arg ref "refs/tags/$tag" 'all(.[]; .ref != $ref)' <<< "$refs"

latest=$(gh api "repos/$repo/releases/latest" --jq .tag_name)
previous=$(gh api "repos/$repo/commits/$latest" --jq .sha)
notes=$(mktemp)
./scripts/release-notes.sh "$repo" "$sha" "$previous" > "$notes"

gh release create "$tag" "${assets[@]}" --repo "$repo" --target "$sha" \
  --title "Crawler IP lists $tag" \
  --notes-file "$notes" \
  --draft
```

If the upload was interrupted, use `gh release view "$tag" --repo "$repo" --json isDraft,targetCommitish,assets` to confirm the draft targets `$sha` and identify missing assets. Upload each missing ZIP with `gh release upload "$tag" "output/<filename>" --repo "$repo"`, substituting its filename. If an uploaded ZIP has the wrong digest, replace that asset in the confirmed draft with the same command and `--clobber`, then recheck all four.

## Verify and publish

Compare GitHub's asset digests with the local ZIPs. Keep the release in draft until every check passes.

```bash
draft=$(gh release view "$tag" --repo "$repo" --json databaseId,isDraft,targetCommitish)
release_id=$(jq -er --arg sha "$sha" \
  'select(.isDraft and .targetCommitish == $sha) | .databaseId' <<< "$draft")
uploaded=$(gh api "repos/$repo/releases/$release_id/assets")
test "$(jq length <<< "$uploaded")" = "${#assets[@]}"

for file in "${assets[@]}"; do
  digest=$(jq -er --arg name "${file##*/}" \
    '.[] | select(.name == $name and .state == "uploaded") | .digest' <<< "$uploaded")
  local_digest=$(sha256sum "$file")
  test "$digest" = "sha256:${local_digest%% *}"
done

gh release edit "$tag" --repo "$repo" --draft=false --latest
```

Confirm the published tag, download the four assets into a temporary directory, and compare them with the originals.

```bash
test "$(gh api "repos/$repo/git/ref/tags/$tag" --jq .object.sha)" = "$sha"
(
  downloads=$(mktemp -d)
  trap 'rm -r -- "$downloads"' EXIT
  gh release download "$tag" --repo "$repo" --dir "$downloads" \
    --pattern 'sensepitch-known-crawlers-*.zip'
  for file in "${assets[@]}"; do
    cmp "$file" "$downloads/${file##*/}"
  done
)
gh release view "$tag" --repo "$repo" --json url --jq .url
```

## Publish to Bunny Storage

Upload the four ZIPs to the root of the `data-sensepitch-org` storage zone, replacing the previous release at the stable URLs `https://storage.sensepitch.org/sensepitch-known-crawlers-<tier>.zip`. Upload only GitHub's latest release, so a rerun for an older release does not replace newer files. You need `curl` and the storage zone password from the Bunny dashboard (Storage › data-sensepitch-org › FTP & API Access).

```bash
test "$(gh api "repos/$repo/releases/latest" --jq .tag_name)" = "$tag"
read -rs BUNNY_STORAGE_KEY && export BUNNY_STORAGE_KEY
./scripts/bunny-upload.sh
```

`scripts/bunny-upload.sh` skips each ZIP whose bytes are already stored, so a rerun for the same release leaves their `Last-Modified` unchanged for polling clients. It uploads the others with their SHA-256, so Bunny rejects corrupted uploads, and uploads the complete archive last. It then checks the stored checksums and downloads each file through the storage API to compare it with the local ZIP. It doesn't check `storage.sensepitch.org` or purge the CDN; the pull zone uses a short cache time, so the CDN may serve the previous release until it expires. A rerun after an interruption is safe.
