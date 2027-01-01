#!/usr/bin/env bash
# Checks the commit list that promote.sh writes in the pull request body, with
# a dry run and a fake `gh` that serves the comparison and the provenance.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
sha=1111111111111111111111111111111111111111
bin="$(mktemp -d)"
trap 'rm -rf "$bin"' EXIT

cat > "$bin/gh" << 'GH'
#!/usr/bin/env bash
case "$1" in
  api)
    jq -n '{status: "ahead", files: [], commits: [
      {parents: [{}], commit: {message: "fix: squashed (#12)\n\nBody of #13"}},
      {parents: [{}], commit: {message: "Revert #14 and fabriciolelis/platform-docs#15"}},
      {parents: [{}, {}], commit: {message: "Merge pull request #16 from fabriciolelis/topic"}},
      {parents: [{}, {}], commit: {message: "Merge branch '\''main'\'' into topic"}}]}'
    ;;
  attestation)
    repo=https://github.com/fabriciolelis/formula-insights-api
    jq -n --arg sha "$FAKE_SHA" --arg repo "$repo" '[{verificationResult: {
      statement: {predicateType: "provenance", subject: [{name: "image", digest: {sha256: "abc"}}]},
      signature: {certificate: {
        buildSignerURI: ($repo + "/.github/workflows/api-checks.yml@refs/heads/main"),
        sourceRepositoryDigest: $sha}}}}]'
    ;;
  *) exit 1 ;;
esac
GH
chmod +x "$bin/gh"

expected='- fix: squashed (fabriciolelis/formula-insights-api#12)
- Revert fabriciolelis/formula-insights-api#14 and fabriciolelis/platform-docs#15'
commits="$(FAKE_SHA=$sha PATH="$bin:$PATH" "$here/promote.sh" --dry-run "$sha" | grep '^- ')"
if [ "$commits" = "$expected" ]; then
  echo "ok   commit list"
else
  echo "FAIL commit list"
  diff <(echo "$expected") <(echo "$commits") | sed 's/^/     /'
  exit 1
fi
