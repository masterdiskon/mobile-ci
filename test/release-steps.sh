#!/usr/bin/env bash
# Runs the tag, .env and credential steps of the release workflows against a
# throwaway repo. No real secrets, no network. Needs ruby (for YAML), node and jq.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

step() { # workflow, step name -> script file
  ruby -ryaml -e '
    job = YAML.load_file(ARGV[0])["jobs"]["release"]
    puts job["steps"].find { |s| s["name"] == ARGV[1] }.fetch("run")
  ' "$root/.github/workflows/$1.yml" "$2" > "$work/step.sh"
}
expect() { # ok|fail, label, env...
  local want=$1 label=$2 got=ok
  shift 2
  (cd "$work/app" && env GITHUB_ENV="$work/env" RUNNER_TEMP="$work" "$@" bash --noprofile --norc -eo pipefail "$work/step.sh") > "$work/out" 2>&1 || got=fail
  if [ "$got" = "$want" ]; then echo "ok   $label"; else echo "FAIL $label"; cat "$work/out"; failed=1; fi
}

git init -q -b main "$work/app"
cd "$work/app"
git config user.email ci@example.com
git config user.name ci
mkdir -p android/app
printf 'android {\n    defaultConfig {\n        versionName "1.2.3"\n    }\n}\n' > android/app/build.gradle
git add . && git commit -qm init
main=$(git rev-parse HEAD)
git update-ref refs/remotes/origin/main "$main"
git checkout -q -b side && git commit -q --allow-empty -m side
side=$(git rev-parse HEAD)

tag=(TAG_PREFIX=android-v DEFAULT_BRANCH=main)
step android-release 'Verify the release tag'
expect ok   'android: tag on main, version matches' "${tag[@]}" GITHUB_SHA="$main" GITHUB_REF_NAME=android-v1.2.3
grep -qx 'RELEASE_VERSION=1.2.3' "$work/env"
expect fail 'android: version differs'              "${tag[@]}" GITHUB_SHA="$main" GITHUB_REF_NAME=android-v1.2.4
expect fail 'android: commit not on main'           "${tag[@]}" GITHUB_SHA="$side" GITHUB_REF_NAME=android-v1.2.3
expect fail 'android: wrong prefix'                 "${tag[@]}" GITHUB_SHA="$main" GITHUB_REF_NAME=v1.2.3
step ios-release 'Verify the release tag'
expect ok   'ios: tag on main'                      TAG_PREFIX=ios-v DEFAULT_BRANCH=main GITHUB_SHA="$main" GITHUB_REF_NAME=ios-v3.0.37
# shellcheck disable=SC2016 # the literal text is the attack being tested
expect fail 'ios: shell text in the tag'            TAG_PREFIX=ios-v DEFAULT_BRANCH=main GITHUB_SHA="$main" 'GITHUB_REF_NAME=ios-v3;$(id)'

step android-release 'Write .env'
expect ok   'env: app without .env.example, no secret' APP_ENV=
printf 'API_URL=\n# note\nAPI_KEY=\n' > .env.example
expect fail 'env: secret empty'                     APP_ENV=
expect fail 'env: one key missing'                  APP_ENV='API_URL=https://x'
expect ok   'env: complete'                         APP_ENV=$'API_URL=https://x\nAPI_KEY=1'
grep -qx 'API_KEY=1' .env

step android-release 'Check store access and versionCode'
expect fail 'play key: empty'                       SERVICE_ACCOUNT_BASE64=
expect fail 'play key: no private key'              SERVICE_ACCOUNT_BASE64="$(printf '{"client_email":"a@b"}' | base64)"
grep -q 'not a valid service account' "$work/out"

step android-release 'Write app files'
expect ok   'app files: none listed'                APP_FILES=
printf '# note\nconf/a.json\n../peer/.env\n' > app-files.txt
expect fail 'app files: secret empty'               APP_FILES=
expect fail 'app files: one missing'                APP_FILES='{"conf/a.json":"e30="}'
expect ok   'app files: complete'                   APP_FILES='{"conf/a.json":"e30=","../peer/.env":"QT0x"}'
[ "$(cat conf/a.json ../peer/.env)" = '{}A=1' ]

step android-release 'Fetch companion repos'
expect ok   'companions: none listed'               COMPANION_DEPLOY_KEYS= GITHUB_WORKSPACE="$PWD"
echo 'some/repo main' > companion-repos.txt
expect fail 'companions: branch instead of commit'  COMPANION_DEPLOY_KEYS='{"some/repo":"k"}' GITHUB_WORKSPACE="$PWD"
echo "some/repo $main" > companion-repos.txt
expect fail 'companions: no key'                    COMPANION_DEPLOY_KEYS='{}' GITHUB_WORKSPACE="$PWD"
grep -q 'no key for some/repo' "$work/out"
rm companion-repos.txt app-files.txt

step android-release 'Check the destination'
expect ok   'destination: firebase'                 DESTINATION=firebase
expect fail 'destination: typo'                     DESTINATION=firebse

step android-release 'Set versionCode'
printf 'android {\n    defaultConfig {\n        versionCode 7\n        versionName "1.2.3"\n    }\n}\n' > android/app/build.gradle
expect ok   'versionCode: replaced'                 RELEASE_VERSION_CODE=42
grep -qx '        versionCode 42' android/app/build.gradle
grep -q 'versionName "1.2.3"' android/app/build.gradle

step android-release 'Prepare signing and store credentials'
play=$(printf '{"client_email":"a@b"}' | base64)
expect ok   'credentials: valid'                    KEYSTORE_BASE64="$(printf key | base64)" SERVICE_ACCOUNT_BASE64="$play" KEYSTORE_PATH=android/app/up.jks
test "$(cat android/app/up.jks)" = key
test -s android/fastlane/play-console.json
rm android/fastlane/play-console.json
expect ok   'credentials: firebase'                 DESTINATION=firebase KEYSTORE_BASE64="$(printf key | base64)" SERVICE_ACCOUNT_BASE64="$play" KEYSTORE_PATH=
grep -q '^GOOGLE_APPLICATION_CREDENTIALS=' "$work/env"
test ! -e android/fastlane/play-console.json
expect fail 'credentials: keystore empty'           KEYSTORE_BASE64= SERVICE_ACCOUNT_BASE64="$play" KEYSTORE_PATH=
expect fail 'credentials: not a service account'    KEYSTORE_BASE64="$(printf key | base64)" SERVICE_ACCOUNT_BASE64="$(printf '{}' | base64)" KEYSTORE_PATH=
exit "$failed"
