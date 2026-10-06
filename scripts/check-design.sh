#!/bin/sh
# Fails when app code uses something docs/design.md §2 forbids and a grep can see (§8.2): fixed font sizes, custom
# fonts, colour literals, colour asset names outside DesignTokens.swift (§8.1), shadows, gradients.
# A file opts out with a comment line containing "design-lint: allow" — DesignTokens.swift does; the Canvas code
# of the weekly grid may if it ever needs one of these.
#
# Usage: scripts/check-design.sh [directory]     default: SlotRemind (the app sources)
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
dir=${1:-$here/SlotRemind}

if [ ! -d "$dir" ]; then
    echo "check-design: $dir is not a directory" >&2
    exit 2
fi

checked=$(mktemp)
trap 'rm -f "$checked"' EXIT
# Swift files without the opt-out marker, NUL-separated so any path survives.
find "$dir" -name '*.swift' -type f -exec grep -L -F 'design-lint: allow' {} + | tr '\n' '\0' > "$checked"

if [ ! -s "$checked" ]; then
    echo "check-design: no Swift files to check under $dir" >&2
    exit 2
fi

findings=0
while IFS= read -r pattern; do
    [ -n "$pattern" ] || continue
    # grep's own status is not used: with several xargs batches it only says that some batch had no match.
    matches=$(xargs -0 grep -n -F -e "$pattern" /dev/null < "$checked" || true)
    if [ -n "$matches" ]; then
        printf '%s\n' "$matches" | while IFS= read -r line; do
            printf '%s    <- forbidden: %s\n' "${line#"$here"/}" "$pattern"
        done
        findings=$((findings + $(printf '%s\n' "$matches" | wc -l)))
    fi
done <<'PATTERNS'
.system(size:
Font.custom(
Color(red:
Color(hex
UIColor(red:
Color("
UIColor(named:
.shadow(
LinearGradient
PATTERNS

if [ "$findings" -gt 0 ]; then
    echo "check-design: $findings finding(s). Use a text style and a Token from DesignTokens.swift (docs/design.md §2, §4, §8)." >&2
    exit 1
fi
