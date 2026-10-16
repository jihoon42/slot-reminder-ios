#!/bin/sh
# Fails when a file that adopts a system delegate protocol says `nonisolated` (docs/app-ios.md §5.3).
#
# The system hands those callbacks a completion handler and runs it where the async implementation ends. A
# `nonisolated` async method ends on the cooperative pool, and UIKit asserts when its handler is not run on the
# main thread — 1.0.0 (1) died that way when a tap on a notification woke the app from the background. The delegate
# type is `@MainActor` and nothing in it opts out.
#
# Usage: scripts/check-isolation.sh [directory]     default: SlotRemind (the app sources)
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
dir=${1:-$here/SlotRemind}

if [ ! -d "$dir" ]; then
    echo "check-isolation: $dir is not a directory" >&2
    exit 2
fi

# The protocols whose callbacks come with a completion handler the system runs.
protocols='UNUserNotificationCenterDelegate|UIApplicationDelegate|UISceneDelegate|UIWindowSceneDelegate'

findings=0
for file in $(find "$dir" -name '*.swift' -type f -exec grep -l -E "$protocols" {} +); do
    # Comments may name the keyword; code may not. `//` to the end of a line goes before matching.
    matches=$(sed 's|//.*$||' "$file" | grep -n -E '(^|[^[:alnum:]_])nonisolated([^[:alnum:]_]|$)' || true)
    [ -n "$matches" ] || continue
    printf '%s\n' "$matches" | while IFS= read -r line; do
        printf '%s:%s    <- forbidden: nonisolated in a system delegate\n' "${file#"$here"/}" "$line"
    done
    findings=$((findings + $(printf '%s\n' "$matches" | wc -l)))
done

if [ "$findings" -gt 0 ]; then
    echo "check-isolation: $findings finding(s). System callbacks end on the main actor: the delegate is @MainActor and nothing in it is nonisolated (docs/app-ios.md §5.3)." >&2
    exit 1
fi
