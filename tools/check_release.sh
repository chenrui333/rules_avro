#!/usr/bin/env bash
# Verify the supplied archive, never a replacement built from the current branch.
set -euo pipefail
tag=${1:?expected vX.Y.Z}
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
version=${tag#v}
dist=$(cd "${2:?expected release directory}" && pwd -P)
prefix=rules_avro-$version
archive=$prefix.tar.gz
(cd "$dist" && shasum -a 256 "$archive" | cmp - "$archive.sha256")
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'find "$work" -type d -exec chmod u+w {} +; rm -rf "$work"' EXIT
cd "$work"
tar -xzf "$dist/$archive" "$prefix/MODULE.bazel" "$prefix/.bcr" "$prefix/.bazelversion"

# Same CLI revision as the pinned publish-to-bcr reusable workflow.
curl -fsSL https://raw.githubusercontent.com/bazel-contrib/publish-to-bcr/cebcb91f934347a6cec8a685b60d07378a8f0e2c/dist/cli/index.js -o publish.mjs
echo 'e297ce791b2aa2bbb523450953d9d3f249e65fc9d2d452a04cfea532e5c97458  publish.mjs' | shasum -a 256 -c -
node publish.mjs create-entry --github-repository=chenrui333/rules_avro \
  --local-artifact-path="$dist" --local-registry="$work/registry" \
  --templates-dir="$work/$prefix/.bcr" --module-version="$version" --tag="$tag"
entry=registry/modules/rules_avro/$version
cmp "$prefix/MODULE.bazel" "$entry/MODULE.bazel"
cmp "$prefix/.bcr/presubmit.yml" "$entry/presubmit.yml"
sri=sha256-$(openssl dgst -sha256 -binary "$dist/$archive" | openssl base64 -A)
jq -e --arg sri "$sri" --arg prefix "$prefix" \
  --arg url "https://github.com/chenrui333/rules_avro/releases/download/$tag/$archive" \
  '. == {integrity: $sri, strip_prefix: $prefix, url: $url}' "$entry/source.json"
# Change only transport in this disposable registry; Bazel still verifies SRI.
file_url() {
  node -p 'require("node:url").pathToFileURL(process.argv[1]).href' "$1"
}
archive_url=$(file_url "$dist/$archive")
registry_url=$(file_url "$work/registry")
jq --arg url "$archive_url" '.url = $url' "$entry/source.json" > source.json
mv source.json "$entry/source.json"
mv "$prefix/.bcr/test" consumer
cp "$prefix/.bazelversion" consumer/
cd consumer
bazel --batch --ignore_all_rc_files --output_user_root="$work/output" build \
  --repository_cache="$work/downloads" --lockfile_mode=off --check_direct_dependencies=error \
  --registry="$registry_url" --registry=https://bcr.bazel.build \
  --sandbox_default_allow_network=false //:client //:protocol //:schema
unzip -p bazel-bin/client_codegen.srcjar consumer/User.java | grep -F 'String getFirst()'
unzip -Z1 bazel-bin/protocol_codegen.srcjar | grep -Fx consumer/Users.java
grep -F '"first"' bazel-bin/schema/User.avsc
