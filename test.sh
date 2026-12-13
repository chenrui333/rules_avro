#!/bin/bash
set -euo pipefail

work=$(mktemp -d)
# Bazel seals tree artifacts and extracted toolchain directories read-only.
trap 'find "$work" -type d -exec chmod u+w {} +; rm -rf "$work"' EXIT
work=$(cd "$work" && pwd -P)

# Don't clean the developer's Bazel server or rely on workspace convenience links.
for pass in first second; do
  cmd=(bazel --batch --output_base="$work/$pass")
  "${cmd[@]}" build //test/... --symlink_prefix=/ --sandbox_default_allow_network=false
  bin=$("${cmd[@]}" info bazel-bin)/test
  (
    cd "$bin"
    for target in defaults customs files custom_tool; do
      unzip -Z1 "${target}_srcjar_codegen.srcjar" | grep -Ex '(\./)?com/example/avro/User\.java'
      unzip -Z1 "lib${target}.jar" | grep -Fx 'com/example/avro/User.class'
    done
    unzip -Z1 idl_codegen.srcjar | grep -E '(^|/)UserProto\.java$'
    test -s schema/User.avsc
    test -s multiple/User.avsc
    test -s multiple/Other.avsc
    unzip -Z1 nested_codegen.srcjar > "$work/entries"
    grep -Fx 'sample/Child.java' "$work/entries"
    grep -Fx 'sample/Top.java' "$work/entries"
    unzip -Z1 large_codegen.srcjar | awk -F/ '/\/Entry[0-9]+\.java$/ { seen[$NF] = 1 }
      END { for (i = 0; i < 900; i++) if (!( ("Entry" i ".java") in seen)) exit 1 }'
    shasum -a 256 ./*.srcjar ./*.jar schema/*.avsc multiple/*.avsc
  ) > "$work/$pass.sha256"
  if [[ $pass == first ]]; then
    "${cmd[@]}" build //test/... --symlink_prefix=/ --sandbox_default_allow_network=false --execution_log_json_file="$work/noop.json"
    test ! -s "$work/noop.json" || { echo 'Unchanged build executed actions' >&2; exit 1; }
  fi
done
diff -u "$work/first.sha256" "$work/second.sha256"
