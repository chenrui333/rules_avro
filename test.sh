#!/bin/bash

set -euo pipefail

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

for mode in --noenable_bzlmod --enable_bzlmod; do
  echo "Checking generation and reproducibility with $mode"
  for pass in first second; do
    bazel clean "$mode"
    bazel build "$mode" //test/...
    bin=$(bazel info "$mode" bazel-bin)/test
    (
      cd "$bin"
      for target in defaults customs files custom_tool; do
        unzip -Z1 "${target}_srcjar_codegen.srcjar" | grep -Ex '(\./)?com/example/avro/User.java'
        unzip -Z1 "lib${target}.jar" | grep -Fx 'com/example/avro/User.class'
      done
      unzip -Z1 idl_codegen.srcjar | grep -E '(^|/)UserProto.java$'
      test -s schema/User.avsc
      unzip -Z1 large_codegen.srcjar | awk -F/ '/^.*\/Entry[0-9]+\.java$/ { seen[$NF] = 1 }
        END { for (i = 0; i < 900; i++) if (!(("Entry" i ".java") in seen)) exit 1 }'
      shasum -a 256 ./*.srcjar ./*.jar schema/*.avsc
    ) > "$tmp/$pass"
  done
  diff -u "$tmp/first" "$tmp/second"
done
