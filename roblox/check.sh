#!/bin/sh
# Runs every check there is without Roblox Studio. Usage: sh roblox/check.sh   (needs rojo, lune and luau-lsp in PATH)
cd "$(dirname "$0")" || exit 1
fail=0
types=${LUAU_TYPES:-/tmp/roblox-types.d.luau}
[ -s "$types" ] || curl -sSL -o "$types" https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau
rojo sourcemap default.project.json -o /tmp/roblox-sourcemap.json >/dev/null || fail=1
echo "== types against the real Roblox API"
luau-lsp analyze --definitions=@roblox="$types" --sourcemap=/tmp/roblox-sourcemap.json --no-strict-dm-types src || fail=1
for t in tests/*.spec.luau; do echo "== $t"; lune run "$t" || fail=1; done
echo "== building the place file"
rojo build default.project.json -o DipAnEggInLava.rbxl || fail=1
[ $fail = 0 ] && echo "ALL GOOD" || echo "SOMETHING FAILED"
exit $fail
