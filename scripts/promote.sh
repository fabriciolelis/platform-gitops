#!/usr/bin/env bash
# Opens the promotion pull request for the local environment (ADR-003): changes
# newTag in the local overlay to an API image whose provenance verifies, and
# writes the body README.md asks for ("Promote a new image"). Merging the pull
# request is still the maintainer's; this script never merges.
#
# Usage: scripts/promote.sh [--dry-run] [--refs "<text>"] [<commit-sha>]
#   <commit-sha>  full SHA of a formula-insights-api commit on main; default:
#                 the latest push to main whose API checks run succeeded, which
#                 is the run that published and attested the image.
#   --refs        a line put first in the body, such as
#                 "Refs fabriciolelis/formula-insights-api#84, fabriciolelis/platform-docs#56."
#   --dry-run     prints the change and the body; creates no branch, commit or
#                 pull request.
# Needs git, gh (signed in), jq and yq on PATH. Run it from a clean checkout of
# main that is up to date with origin.
set -euo pipefail

api_repo=fabriciolelis/formula-insights-api
image=ghcr.io/fabriciolelis/formula-insights-api
signer="https://github.com/$api_repo/.github/workflows/api-checks.yml@refs/heads/main"
overlay=applications/formula-insights/overlays/local/kustomization.yaml

die() { echo "promote: $*" >&2; exit 1; }

dry_run=false
refs=
sha=
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=true ;;
    --refs) refs="${2:?--refs needs a value}"; shift ;;
    -h | --help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option $1" ;;
    *) [ -z "$sha" ] || die "only one commit SHA"; sha="$1" ;;
  esac
  shift
done

cd "$(dirname "$0")/.."
for tool in git gh jq yq; do
  command -v "$tool" > /dev/null || die "$tool is not on PATH"
done

if ! "$dry_run"; then
  [ "$(git branch --show-current)" = main ] || die "check out main first"
  [ -z "$(git status --porcelain)" ] || die "the working tree has changes"
  git fetch --quiet origin main
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] \
    || die "main is not the same as origin/main; pull first"
fi

if [ -z "$sha" ]; then
  sha="$(gh run list -R "$api_repo" --workflow api-checks.yml --branch main --event push \
    --status success --limit 1 --json headSha --jq '.[0].headSha // empty')"
  [ -n "$sha" ] || die "no successful API checks run on main"
fi
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "'$sha' is not a full commit SHA"
short="${sha:0:7}"

current="$(yq '.images[] | select(.name == "'"$image"'") | .newTag' "$overlay")"
[[ "$current" =~ ^[0-9a-f]{40}$ ]] || die "unexpected newTag in $overlay: '$current'"
if [ "$current" = "$sha" ]; then
  echo "The local environment already runs $short; nothing to promote."
  exit 0
fi

# Only forward: going back is a rollback, which reverts a promotion in Git.
compare="$(gh api "repos/$api_repo/compare/$current...$sha")"
status="$(jq -r .status <<< "$compare")"
[ "$status" = ahead ] \
  || die "$short is not ahead of the running image ${current:0:7} (GitHub compare: $status); to roll back, revert the promotion pull request (README.md)"

# The same command and output as README.md; it fails without a valid attestation.
provenance="$(gh attestation verify "oci://$image:$sha" --owner fabriciolelis --format json \
  | jq -er '.[].verificationResult
      | "predicate: \(.statement.predicateType)",
        "image:     \(.statement.subject[0].name)@sha256:\(.statement.subject[0].digest.sha256)",
        "signer:    \(.signature.certificate.buildSignerURI)",
        "commit:    \(.signature.certificate.sourceRepositoryDigest)"')" \
  || die "the provenance of $image:$sha does not verify"
grep -qxF "signer:    $signer" <<< "$provenance" || die "$short was not signed by api-checks.yml on main"
grep -qxF "commit:    $sha" <<< "$provenance" || die "the attestation is for another commit"

# Without the merge commits, which repeat the commits they merge. A bare #N
# would link to this repository, so name the API's.
commits="$(jq -r --arg repo "$api_repo" '.commits[]
  | select(.parents | length < 2)
  | .commit.message | split("\n")[0]
  | "- " + gsub("(?<![\\w-])#(?<n>[0-9]+)"; "\($repo)#\(.n)")' <<< "$compare")"
migrations="$(jq -r '[.files[].filename | select(startswith("migrations/versions/"))] | .[]' <<< "$compare")"
if [ -n "$migrations" ]; then
  # shellcheck disable=SC2016 # the backticks are Markdown, not a substitution
  migration_note="New migrations, which Argo CD runs before the API pods start:

$(sed 's/^/- `/; s/$/`/' <<< "$migrations")"
else
  migration_note="There are no new migrations since ${current:0:7}."
fi

title="feat: promote the API image $short to local"
body="$(cat << EOF
${refs:+$refs

}Promotes the API image $short from ${current:0:7}. Its commits:

$commits

$migration_note

Its provenance verifies:

\`\`\`text
$provenance
\`\`\`
EOF
)"

if "$dry_run"; then
  echo "newTag: $current -> $sha"
  echo
  echo "$title"
  echo
  echo "$body"
  exit 0
fi

branch="promote/api-$short"
git switch --quiet --create "$branch"
yq -i '(.images[] | select(.name == "'"$image"'") | .newTag) = "'"$sha"'"' "$overlay"
git commit --quiet --message "$title" -- "$overlay"
git push --quiet --set-upstream origin "$branch"
gh pr create --base main --head "$branch" --title "$title" --body "$body"
git switch --quiet main
