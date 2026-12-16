#!/usr/bin/env bash
# shellcheck disable=SC2015
# Stubbed tests for scripts/bump.sh (no network, no real nix). Run from repo root.
set -euo pipefail
root=$(pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
ok()   { echo "ok: $1"; }
bad()  { echo "FAIL: $1" >&2; fails=$((fails + 1)); }

mkdir -p "$tmp/bin"
cat > "$tmp/bin/npm" <<'S'
#!/usr/bin/env bash
echo "$STUB_VERSION"
S
cat > "$tmp/bin/nix" <<'S'
#!/usr/bin/env bash
case "$1" in
  store) echo '{"hash":"sha256-STUBSRC="}' ;;
  build)
    if [ "${STUB_BUILD:-got}" = got ]; then
      echo "error: hash mismatch in fixed-output derivation"
      echo "         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
      echo "            got:    sha256-STUBDEPS="
    else
      echo "something unrelated went wrong"
    fi
    exit 1 ;;
  *) echo "unexpected nix call: $*" >&2; exit 2 ;;
esac
S
cat > "$tmp/bin/regen" <<'S'
#!/usr/bin/env bash
echo x >> "$REGEN_LOG"
[ "${STUB_REGEN:-ok}" = ok ] || { echo corrupt > pack-manifest.json; exit 1; }
S
chmod +x "$tmp/bin/"*

setup() {
  rm -rf "$tmp/w"; mkdir -p "$tmp/w"
  cp "$root/modules/packages/gsd.nix" "$tmp/w/gsd.nix"
  echo '{"skills":[]}' > "$tmp/w/pack-manifest.json"
  echo '{}' > "$tmp/w/settings-fragment.tmpl.json"
  cp "$tmp/w/gsd.nix" "$tmp/orig.nix"
  : > "$tmp/regen.log"
}
run() { # args passed to bump.sh; env set by caller
  ( cd "$tmp/w" && PATH="$tmp/bin:$PATH" GSD_NIX_FILE="$tmp/w/gsd.nix" NPM_BIN=npm \
      REGEN_CMD="$tmp/bin/regen" REGEN_LOG="$tmp/regen.log" "$root/scripts/bump.sh" "$@" )
}
cur=$(sed -nE 's/^ *version = "([^"]+)";.*/\1/p' "$root/modules/packages/gsd.nix" | head -n1)

# same version
setup
out=$(STUB_VERSION=$cur run) && rc=0 || rc=$?
[ "$rc" = 0 ] && [ "$out" = "up to date $cur" ] && cmp -s "$tmp/w/gsd.nix" "$tmp/orig.nix" \
  && [ ! -s "$tmp/regen.log" ] && ok same-version || bad "same-version ($out)"

# newer
setup
out=$(STUB_VERSION=9.9.9 run) && rc=0 || rc=$?
{ [ "$rc" = 0 ] && [ "$out" = "bumped $cur -> 9.9.9" ] \
  && grep -q 'version = "9.9.9";' "$tmp/w/gsd.nix" \
  && grep -q 'hash = "sha256-STUBSRC=";' "$tmp/w/gsd.nix" \
  && grep -q 'npmDepsHash = "sha256-STUBDEPS=";' "$tmp/w/gsd.nix" \
  && [ "$(wc -l < "$tmp/regen.log")" = 1 ]; } && ok newer || bad "newer ($out)"

# failing regen restores everything
setup
STUB_VERSION=9.9.9 STUB_REGEN=fail run >/dev/null 2>&1 && rc=0 || rc=$?
{ [ "$rc" = 1 ] && cmp -s "$tmp/w/gsd.nix" "$tmp/orig.nix" \
  && [ "$(cat "$tmp/w/pack-manifest.json")" = '{"skills":[]}' ]; } && ok regen-failure-restores || bad regen-failure

# unparsable build error
setup
STUB_VERSION=9.9.9 STUB_BUILD=garbage run >/dev/null 2>&1 && rc=0 || rc=$?
{ [ "$rc" = 1 ] && cmp -s "$tmp/w/gsd.nix" "$tmp/orig.nix" && [ ! -s "$tmp/regen.log" ]; } \
  && ok build-failure-restores || bad build-failure

# dry-run with newer never writes
setup
out=$(STUB_VERSION=9.9.9 run --dry-run) && rc=0 || rc=$?
{ [ "$rc" = 0 ] && [ "$out" = "would bump $cur -> 9.9.9" ] && cmp -s "$tmp/w/gsd.nix" "$tmp/orig.nix"; } \
  && ok dry-run || bad "dry-run ($out)"

# no downgrade
setup
out=$(STUB_VERSION=0.0.1 run) && rc=0 || rc=$?
{ [ "$rc" = 0 ] && [ "$out" = "up to date $cur" ] && cmp -s "$tmp/w/gsd.nix" "$tmp/orig.nix"; } \
  && ok no-downgrade || bad "no-downgrade ($out)"

# malformed registry value
setup
STUB_VERSION='1.0.0; rm -rf /' run >/dev/null 2>&1 && rc=0 || rc=$?
{ [ "$rc" = 1 ] && cmp -s "$tmp/w/gsd.nix" "$tmp/orig.nix"; } && ok malformed-version || bad malformed-version

[ "$fails" = 0 ] || { echo "$fails failure(s)" >&2; exit 1; }
echo "all bump tests passed"
