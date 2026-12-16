#!/usr/bin/env bash
# Bump get-shit-done-cc in modules/packages/gsd.nix (version, src hash,
# npmDepsHash) and regenerate the vendored eval-time inputs. Run from repo root.
# It does NOT run the full build gate, commit or tag: the workflow does that.
#
# Env: GSD_NIX_FILE (default modules/packages/gsd.nix), NPM_BIN (default npm),
#      REGEN_CMD (default scripts/regen-vendored.sh)
# Flags: --dry-run  stop after the version comparison, never write
set -euo pipefail

dry=0
[ "${1:-}" = "--dry-run" ] && dry=1

file=${GSD_NIX_FILE:-modules/packages/gsd.nix}
npm_bin=${NPM_BIN:-npm}
regen=${REGEN_CMD:-scripts/regen-vendored.sh}
vendored=(pack-manifest.json settings-fragment.tmpl.json)

current=$(sed -nE 's/^ *version = "([^"]+)";.*/\1/p' "$file" | head -n1)
[ -n "$current" ] || { echo "cannot read current version from $file" >&2; exit 1; }

if command -v "$npm_bin" >/dev/null 2>&1; then
  latest=$("$npm_bin" view get-shit-done-cc version)
else
  latest=$(curl -fsS https://registry.npmjs.org/get-shit-done-cc/latest | jq -r .version)
fi

re='^[0-9]+\.[0-9]+\.[0-9]+$'
if ! [[ $latest =~ $re ]]; then
  echo "refusing unexpected registry version: $latest" >&2
  exit 1
fi

newest=$(printf '%s\n%s\n' "$current" "$latest" | sort -V | tail -n1)
if [ "$latest" = "$current" ] || [ "$newest" != "$latest" ]; then
  echo "up to date $current"
  exit 0
fi

if [ "$dry" = 1 ]; then
  echo "would bump $current -> $latest"
  exit 0
fi

work=$(mktemp -d)
cp -p "$file" "$work/gsd.nix"
for v in "${vendored[@]}"; do [ -f "$v" ] && cp -p "$v" "$work/$v"; done

restore() {
  cp -p "$work/gsd.nix" "$file"
  for v in "${vendored[@]}"; do [ -f "$work/$v" ] && cp -p "$work/$v" "$v"; done
  rm -rf "$work"
}
fail() { echo "$1" >&2; restore; exit 1; }

sed -i -E "s/^( *version = \")[^\"]+(\";)/\1$latest\2/" "$file"

url="https://registry.npmjs.org/get-shit-done-cc/-/get-shit-done-cc-${latest}.tgz"
src_hash=$(nix store prefetch-file --json --hash-type sha256 "$url" | jq -r .hash) \
  || fail "prefetch failed"
case $src_hash in sha256-*) ;; *) fail "bad src hash: $src_hash" ;; esac
# first `hash = "sha256-` is the fetchurl one
sed -i -E "0,/^( *hash = \")sha256-[^\"]*(\";)/s//\1$src_hash\2/" "$file"

fake='sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='
sed -i -E "s|^( *npmDepsHash = \")[^\"]*(\";)|\1$fake\2|" "$file"
nix build .#gsd-cc --no-link >"$work/build.log" 2>&1 || true
deps_hash=$(grep -oE 'got: +sha256-[A-Za-z0-9+/=]+' "$work/build.log" | head -n1 | grep -oE 'sha256-.*') \
  || fail "could not read npmDepsHash from build output"
[ -n "$deps_hash" ] || fail "could not read npmDepsHash from build output"
sed -i -E "s|^( *npmDepsHash = \")[^\"]*(\";)|\1$deps_hash\2|" "$file"

$regen || fail "regeneration of vendored inputs failed"

rm -rf "$work"
echo "bumped $current -> $latest"
