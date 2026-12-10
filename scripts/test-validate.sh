#!/usr/bin/env bash
# Checks that validate.sh accepts valid desired state and rejects each rule,
# for the right reason only, using the cases in scripts/testdata.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
status=0

# expect <case> <expected message, or "valid">
expect() {
  output="$("$here/validate.sh" "$here/testdata/$1" 2>&1)"
  result=$?
  # A case fails for one reason only: every FAIL: line must carry the expected
  # message. Promtool output printed before a FAIL: line does not count.
  unexpected="$(grep '^FAIL: ' <<< "$output" | grep -vF "$2")"
  if [ "$2" = valid ] && [ "$result" -eq 0 ]; then
    echo "ok   $1"
  elif [ "$2" != valid ] && [ "$result" -ne 0 ] && grep -qF "$2" <<< "$output" \
    && [ -z "$unexpected" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected \"$2\""
    if [ "$2" != valid ] && [ -n "$unexpected" ]; then
      echo "$unexpected" | sed 's/^/     unexpected: /'
    fi
    echo "$output" | sed 's/^/     /'
    status=1
  fi
}

expect valid valid
expect no-containers valid
expect unencrypted-secret "Secret demo is committed unencrypted"
expect plaintext-enc-file "secret.enc.yaml is not encrypted with SOPS"
expect untagged-image "not pinned to a tag or digest"
expect latest-image "not pinned to a tag or digest"
expect missing-limits "needs CPU and memory requests and limits"
expect invalid-prometheus-config "has an invalid Prometheus configuration"
expect invalid-prometheus-rule "has an invalid Prometheus configuration"
expect failing-rule-test "has failing Prometheus rule tests"
expect run-as-root "Deployment/demo, container demo may run as root: set runAsNonRoot: true"
expect writable-root-filesystem "CronJob/demo, container setup can write to its root filesystem: set readOnlyRootFilesystem: true"

exit "$status"
