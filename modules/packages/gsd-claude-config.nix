{ ... }: {
  perSystem = { pkgs, self', ... }: {
    packages.gsd-claude-config = pkgs.runCommand "gsd-claude-config-${self'.packages.gsd-cc.version}" {
      nativeBuildInputs = [ pkgs.jq pkgs.gnused pkgs.findutils pkgs.gnugrep pkgs.coreutils ];
    } ''
      set -euo pipefail
      export HOME=$TMPDIR/home
      mkdir -p $HOME
      stage=$TMPDIR/stage
      mkdir -p $stage
      export CLAUDE_CONFIG_DIR=$stage
      export PATH=${pkgs.nodejs_22}/bin:$PATH

      ${self'.packages.gsd-cc}/bin/get-shit-done-cc --claude --global --yes < /dev/null

      test -f $stage/settings.json
      test -d $stage/skills
      rm -f $stage/gsd-file-manifest.json

      mkdir -p $out
      cp -a $stage/. $out/
      chmod -R u+w $out
      mv $out/settings.json $TMPDIR/settings.raw.json

      # Ownership policy: substitute mutation-oriented skills, append note to the rest
      for d in $out/skills/*/; do
        n=$(basename "$d")
        if grep -qxF "$n" ${../../policy/substitutes.list}; then
          rm -rf "$d"
          install -D -m644 ${../../policy/substitutes}/"$n"/SKILL.md "$out/skills/$n/SKILL.md"
        else
          cat ${../../policy/APPEND.md} >> "$out/skills/$n/SKILL.md"
        fi
      done
      while read -r n; do
        [ -n "$n" ] || continue
        test -f "$out/skills/$n/SKILL.md"
      done < ${../../policy/substitutes.list}

      # Path rewrite: staging dir -> $out
      grep -rIlF --null "$stage" $out | xargs -0 -r sed -i "s|$stage|$out|g"
      sed -i "s|$stage|$out|g" $TMPDIR/settings.raw.json
      if grep -rIF "$stage" $out; then echo "stage path left in output" >&2; exit 1; fi
      if grep -F "$stage" $TMPDIR/settings.raw.json; then echo "stage left in settings" >&2; exit 1; fi

      # Normalise the node path: process.execPath resolves to nodejs-slim, but
      # the module substitutes @node@ with pkgs.nodejs_22.
      realnode=$(readlink -f ${pkgs.nodejs_22}/bin/node)
      realroot=''${realnode%/bin/node}
      grep -rIlF --null "$realroot" $out $TMPDIR/settings.raw.json | xargs -0 -r sed -i "s|$realroot|${pkgs.nodejs_22}|g"

      # Fragment: drop the npm update-check hook, keep everything else
      jq '.hooks.SessionStart |= map(select(any(.hooks[]?; (.command // "") | test("gsd-check-update")) | not))' \
        $TMPDIR/settings.raw.json > $out/settings-fragment.json
      jq -e '.statusLine.command and .hooks' $out/settings-fragment.json > /dev/null
      jq -e '[.. | strings | select(test("gsd-check-update"))] | length == 0' $out/settings-fragment.json > /dev/null

      # Every command must start with the pinned node or bash
      jq -e '[.. | .command? // empty | select(type=="string")
              | (startswith("\"${pkgs.nodejs_22}/bin/node\"") or startswith("bash "))] | all' \
        $out/settings-fragment.json > /dev/null

      # Smoke: tools run from the output path
      ${pkgs.nodejs_22}/bin/node $out/get-shit-done/bin/gsd-tools.cjs generate-slug "Hello World" \
        | jq -e '.slug == "hello-world"' > /dev/null

      # By-product allow-list
      got=$(ls -A $out | sort | tr '\n' ' ')
      want_a="agents get-shit-done hooks package.json settings-fragment.json skills "
      want_b="agents commands get-shit-done hooks package.json settings-fragment.json skills "
      if [ "$got" != "$want_a" ] && [ "$got" != "$want_b" ]; then
        echo "unexpected top-level entries: $got" >&2
        exit 1
      fi

      # Leak gate
      # (TMPDIR is /build in the sandbox and bare "/build" occurs in prose, e.g. "dist/build"; match build-dir shapes)
      if grep -rIlF -e /build/stage -e /build/home -e /build/source -e /build/nix-build $out; then echo "build path leak" >&2; exit 1; fi
    '';
  };
}
