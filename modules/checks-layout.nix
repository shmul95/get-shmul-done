{ ... }: {
  perSystem = { pkgs, self', ... }: {
    checks.gsd-layout = let
      cfg = self'.packages.gsd-claude-config;
      substList = ../policy/substitutes.list;
      manifest = ../pack-manifest.json;
      tmpl = ../settings-fragment.tmpl.json;
    in pkgs.runCommand "gsd-layout" {
      nativeBuildInputs = [ pkgs.jq pkgs.gnugrep pkgs.coreutils pkgs.findutils pkgs.gnused ];
    } ''
      set -uo pipefail

      # check_root <root> : prints reasons and returns non-zero on any violation
      check_root() {
        local root=$1 fail=0
        bad() { echo "FAIL: $*" >&2; fail=1; }

        for d in skills agents get-shit-done hooks; do [ -d "$root/$d" ] || bad "missing dir $d"; done
        [ -f "$root/settings-fragment.json" ] || bad "missing settings-fragment.json"

        local ns na
        ns=$(find "$root/skills" -mindepth 1 -maxdepth 1 -type d | wc -l)
        na=$(find "$root/agents" -mindepth 1 -maxdepth 1 -name '*.md' | wc -l)
        [ "$ns" -ge 60 ] || bad "skills count $ns < 60"
        [ "$na" -ge 10 ] || bad "agents count $na < 10"
        if find "$root/skills" "$root/agents" -mindepth 1 -maxdepth 1 -type l | grep -q .; then bad "symlink entry in skills/agents"; fi
        for s in "$root"/skills/*/; do [ -f "$s/SKILL.md" ] || bad "no SKILL.md in $s"; done

        [ -f "$root/hooks/gsd-context-monitor.js" ] || bad "missing hooks/gsd-context-monitor.js"
        [ -f "$root/get-shit-done/bin/gsd-tools.cjs" ] || bad "missing gsd-tools.cjs"

        local f="$root/settings-fragment.json"
        jq -e '.statusLine.command and (.hooks | length > 0)' "$f" >/dev/null 2>&1 || bad "fragment lacks statusLine/hooks"
        if grep -q gsd-check-update "$f" 2>/dev/null; then bad "update hook in fragment"; fi
        jq -e --arg r "$root" '[.. | .command? // empty | select(type=="string") | contains($r)] | all' "$f" >/dev/null 2>&1 || bad "fragment command not under root"

        if grep -rIlF -e /build/stage -e /build/home -e /build/source -e /build/nix-build "$root" | grep -q .; then bad "build path leak"; fi

        for s in "$root"/skills/*/; do
          n=$(basename "$s")
          if grep -qxF "$n" ${substList}; then
            if grep -qE 'npx|npm install|get-shit-done-cc' "$s/SKILL.md"; then bad "substitute $n has mutation text"; fi
          else
            grep -q "Nix-managed install" "$s/SKILL.md" || bad "$n lacks APPEND note"
            if grep -qE 'workflows/(update|reapply-patches|sync-skills)\.md' "$s/SKILL.md"; then bad "$n reaches mutating workflow"; fi
          fi
        done

        local got
        got=$(ls -A "$root" | sort | tr '\n' ' ')
        case "$got" in
          "agents get-shit-done hooks package.json settings-fragment.json skills ") ;;
          "agents commands get-shit-done hooks package.json settings-fragment.json skills ") ;;
          *) bad "unexpected top-level entries: $got" ;;
        esac

        # drift gate: committed eval-time inputs vs built tree
        local m
        m=$(jq -n \
          --argjson skills "$(ls -1 "$root/skills" | LC_ALL=C sort | jq -R . | jq -s .)" \
          --argjson agents "$(ls -1 "$root/agents" | LC_ALL=C sort | jq -R . | jq -s .)" \
          --argjson commands "$( { [ -d "$root/commands" ] && ls -1 "$root/commands" || true; } | LC_ALL=C sort | jq -R . | jq -s 'map(select(. != ""))')" \
          '{skills:$skills,agents:$agents,commands:$commands}' | jq -S .)
        [ "$m" = "$(jq -S . ${manifest})" ] || bad "pack-manifest.json drift"
        local t
        t=$(sed -e "s|@out@|$root|g" -e "s|@node@|${pkgs.nodejs_22}|g" ${tmpl} | jq -S .)
        [ "$t" = "$(jq -S . "$f")" ] || bad "settings-fragment.tmpl.json drift"

        return $fail
      }

      echo "== positive"
      check_root ${cfg} || { echo "positive check failed" >&2; exit 1; }

      # negative controls: copy, inject a fault, expect failure.
      # The fragment/template check embeds the root path, so copies are checked
      # with paths rewritten to the copy.
      mk() {
        rm -rf "$TMPDIR/neg"; mkdir -p "$TMPDIR/neg"
        cp -a ${cfg}/. "$TMPDIR/neg/"
        chmod -R u+w "$TMPDIR/neg"
        grep -rIlF --null ${cfg} "$TMPDIR/neg" | xargs -0 -r sed -i "s|${cfg}|$TMPDIR/neg|g"
      }
      expect_fail() {
        local name=$1
        if check_root "$TMPDIR/neg" 2>/dev/null; then echo "negative control '$name' was NOT rejected" >&2; exit 1; fi
        echo "rejected: $name"
      }

      mk; check_root "$TMPDIR/neg" || { echo "pristine copy must pass" >&2; exit 1; }
      echo "pristine copy passes"

      mk; echo "see /build/stage/x" >> "$TMPDIR/neg/skills/gsd-fast/SKILL.md"; expect_fail leak
      mk; sed -i '/Nix-managed install/d' "$TMPDIR/neg/skills/gsd-fast/SKILL.md"; expect_fail missing-append
      mk; jq '.hooks.SessionStart += [{"hooks":[{"type":"command","command":"node \"'"$TMPDIR"'/neg/hooks/gsd-check-update.js\""}]}]' "$TMPDIR/neg/settings-fragment.json" > "$TMPDIR/f" && cp "$TMPDIR/f" "$TMPDIR/neg/settings-fragment.json"; expect_fail update-hook
      mk; jq 'del(.statusLine)' "$TMPDIR/neg/settings-fragment.json" > "$TMPDIR/f" && cp "$TMPDIR/f" "$TMPDIR/neg/settings-fragment.json"; expect_fail no-statusline
      mk; rm -rf "$TMPDIR/neg/skills/gsd-fast"; expect_fail manifest-drift
      mk; sed -i 's|nodejs-22[^"/]*/bin/node|nodejs-22.0.0-bogus/bin/node|' "$TMPDIR/neg/settings-fragment.json"; expect_fail template-drift
      mk; mkdir "$TMPDIR/neg/gsd-pristine"; expect_fail by-product

      touch $out
    '';
  };
}
