#!/usr/bin/env bash
# Gate every app (or the ones named): each app's own gate, run from its folder.
#   scripts/verify.sh            when the app has one (scripts/verify-isolated.sh comes first)
#   mise run verify              when mise.toml defines it
#   otherwise                    xcodegen, an unsigned Mac build (+ tests when the scheme has
#                                any), and an iPhone simulator build when there is a mobile scheme
# Logs go to $VERIFY_ALL_LOGS (default: a new temp folder); prints one PASS/FAIL line per app.
#   tools/verify-all.sh [--jobs N] [App...]
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/macapp.sh
source "$SCRIPT_DIR/lib/macapp.sh"

jobs=1
apps=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --jobs) jobs="$2"; shift 2 ;;
        -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) apps+=("$1"); shift ;;
    esac
done
[[ ${#apps[@]} -gt 0 ]] || mapfile -t apps < <(macapp_list)
logs="${VERIFY_ALL_LOGS:-$(mktemp -d "${TMPDIR:-/tmp}/verify-all.XXXXXX")}"
mkdir -p "$logs"
echo "Logs: $logs"

gate_one() {
    local app="$1" log="$logs/$1.log" start status
    start=$(date +%s)
    (
        set -e
        MACAPP_ROOT="$MONOREPO_ROOT/$app" macapp_resolve_root
        cd "$APP_ROOT"
        if [[ -x scripts/verify-isolated.sh ]]; then
            echo "gate: scripts/verify-isolated.sh"; scripts/verify-isolated.sh
        elif [[ -x scripts/verify.sh ]]; then
            echo "gate: scripts/verify.sh"; mise exec -- scripts/verify.sh
        elif grep -q 'tasks.verify' mise.toml 2>/dev/null; then
            echo "gate: mise run verify"; mise run verify
        else
            echo "gate: build and test"
            [[ -f project.yml ]] && mise exec -- xcodegen generate --quiet
            projects=( *.xcodeproj ); project="${XCODE_PROJECT:-${projects[0]}}"
            name="$(basename "$project" .xcodeproj)"; scheme="${MAC_SCHEME:-$name}"
            action=build
            grep -q '<TestableReference' "$project/xcshareddata/xcschemes/$scheme.xcscheme" 2>/dev/null && action="build test"
            # shellcheck disable=SC2086
            xcodebuild -quiet -project "$project" -scheme "$scheme" -destination 'platform=macOS' \
                -derivedDataPath build CODE_SIGNING_ALLOWED=NO ENABLE_CODE_COVERAGE=NO $action
            mobile="${MOBILE_SCHEME:-${name}Mobile}"
            if [[ -f "$project/xcshareddata/xcschemes/$mobile.xcscheme" ]]; then
                xcodebuild -quiet -project "$project" -scheme "$mobile" -destination 'generic/platform=iOS Simulator' \
                    -derivedDataPath build-ios CODE_SIGNING_ALLOWED=NO build
            fi
        fi
    ) > "$log" 2>&1
    status=$?
    printf '%-12s %s  %4ss  %s\n' "$app" "$([[ $status -eq 0 ]] && echo PASS || echo FAIL)" "$(( $(date +%s) - start ))" "$(sed -n 's/^gate: //p' "$log" | head -1)"
    return $status
}

failed=0
running=0
for app in "${apps[@]}"; do
    gate_one "$app" &
    running=$((running + 1))
    if [[ $running -ge $jobs ]]; then wait -n || failed=$((failed + 1)); running=$((running - 1)); fi
done
while [[ $running -gt 0 ]]; do wait -n || failed=$((failed + 1)); running=$((running - 1)); done
echo "VERIFY-ALL $([[ $failed -eq 0 ]] && echo PASS || echo "FAIL ($failed)")"
[[ $failed -eq 0 ]]
