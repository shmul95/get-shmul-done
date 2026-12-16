#!/usr/bin/env bash
# Regenerate the committed eval-time inputs (pack-manifest.json,
# settings-fragment.tmpl.json) from the built gsd-claude-config. Run from repo root.
set -euo pipefail
O=$(nix build .#gsd-claude-config --no-link --print-out-paths "$@")

jq -n \
  --argjson skills "$(ls -1 "$O/skills" | LC_ALL=C sort | jq -R . | jq -s .)" \
  --argjson agents "$(ls -1 "$O/agents" | LC_ALL=C sort | jq -R . | jq -s .)" \
  --argjson commands "$( { [ -d "$O/commands" ] && ls -1 "$O/commands" || true; } | LC_ALL=C sort | jq -R . | jq -s 'map(select(. != ""))')" \
  '{skills: $skills, agents: $agents, commands: $commands}' > pack-manifest.json

cmd=$(jq -r '.statusLine.command' "$O/settings-fragment.json")
node=${cmd#\"}; node=${node%%\"*}; node=${node%/bin/node}
sed -e "s|$O|@out@|g" -e "s|$node|@node@|g" "$O/settings-fragment.json" | jq -S . > settings-fragment.tmpl.json
if grep -q '/nix/store/' settings-fragment.tmpl.json; then
  echo "store path left in template" >&2; exit 1
fi
