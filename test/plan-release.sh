#!/usr/bin/env bash
# Runs the release plan against a fake `gh`. No network. Needs ruby and jq.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0
ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["jobs"]["plan"]["steps"][0]["run"]' \
  "$root/.github/workflows/plan-release.yml" > "$work/plan.sh"

# Commits old, same, up and down stand for the versionName they hold.
mkdir "$work/bin"
cat > "$work/bin/gh" <<'GH'
#!/usr/bin/env bash
case "${*: -1}" in
  */pulls) echo "${PULLS:-[]}" ;;
  *ref=up) echo '    versionName "3.0.10"' ;;
  *ref=down) echo '    versionName "3.0.8"' ;;
  *ref=missing) echo '{"message":"Not Found"}'; exit 1 ;;
  *) echo '    versionName "3.0.9"' ;;
esac
GH
printf '#!/bin/sh\n' > "$work/bin/sleep"
chmod +x "$work/bin/gh" "$work/bin/sleep"

plan() { # expected target, label, env...
  local want=$1 label=$2 got
  shift 2
  : > "$work/out"
  env PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" GITHUB_REPOSITORY=org/app GITHUB_REF_NAME=x \
    STAGING_BRANCH=feature/main PRODUCTION_BRANCH=main VERSION_FILE=android/app/build.gradle MANUAL_TARGET='' "$@" \
    bash --noprofile --norc -eo pipefail "$work/plan.sh" > "$work/log" 2>&1 || true
  got=$(sed -n 's/^target=//p' "$work/out")
  if [ "${got:-error}" = "$want" ]; then echo "ok   $label"; else echo "FAIL $label: got ${got:-error}"; cat "$work/log"; failed=1; fi
}

push=(GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/main BEFORE_SHA=old)
pull() { printf '[{"merged_at":%s,"base":{"ref":"%s"},"merge_commit_sha":"%s"}]' "$1" "$2" "$3"; }
plan android-firebase   'merge to staging'                  GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/feature/main
plan android-production 'release PR merged, version up'     "${push[@]}" GITHUB_SHA=up PULLS="$(pull '"t"' main up)"
plan none               'release PR merged, version same'   "${push[@]}" GITHUB_SHA=same PULLS="$(pull '"t"' main same)"
plan none               'release PR merged, version down'   "${push[@]}" GITHUB_SHA=down PULLS="$(pull '"t"' main down)"
plan none               'direct push to production'         "${push[@]}" GITHUB_SHA=up
plan none               'PR still open'                     "${push[@]}" GITHUB_SHA=up PULLS="$(pull null main up)"
plan none               'PR merged into another branch'     "${push[@]}" GITHUB_SHA=up PULLS="$(pull '"t"' feature/main up)"
plan none               'old PR, newer direct push'         "${push[@]}" GITHUB_SHA=up PULLS="$(pull '"t"' main other)"
plan error              'version cannot be read'            GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/main BEFORE_SHA=missing GITHUB_SHA=up PULLS="$(pull '"t"' main up)"
plan none               'push to a ticket branch'           GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/feat/x
plan ios-release        'iOS tag'                           GITHUB_EVENT_NAME=push GITHUB_REF=refs/tags/ios-v3.0.1

pr=(GITHUB_EVENT_NAME=pull_request PR_BASE_SHA=old PR_REPO=org/app PR_DRAFT=false)
plan android-internal   'PR to production, version up'      "${pr[@]}" PR_BASE=main PR_HEAD_SHA=up
if grep -q '::warning::' "$work/log"; then echo 'FAIL unexpected warning'; failed=1; fi
plan android-internal   'PR to production, version same'    "${pr[@]}" PR_BASE=main PR_HEAD_SHA=same
grep -q 'will NOT release' "$work/log"
plan none               'PR to staging'                     "${pr[@]}" PR_BASE=feature/main PR_HEAD_SHA=up
plan none               'draft PR'                          "${pr[@]}" PR_BASE=main PR_HEAD_SHA=up PR_DRAFT=true
plan none               'PR from a fork'                    "${pr[@]}" PR_BASE=main PR_HEAD_SHA=up PR_REPO=else/app
plan android-firebase   'by hand: firebase'                 GITHUB_EVENT_NAME=workflow_dispatch MANUAL_TARGET=android-firebase
plan error              'by hand: production is refused'    GITHUB_EVENT_NAME=workflow_dispatch MANUAL_TARGET=android-production
exit "$failed"
