#!/usr/bin/env bash
# release_ruleset captures stdout as the release body.
set -euo pipefail
export LC_ALL=C

tag=${1:?expected vX.Y.Z}
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
version=${tag#v}
prefix=rules_avro-$version
archive=$prefix.tar.gz
git diff --quiet HEAD -- MODULE.bazel .bcr CHANGELOG.md test/consumer
[[ $(sed -n '/^module(/,/^)/p' MODULE.bazel | sed -n 's/^    version = "\([0-9.]*\)",$/\1/p') == "$version" ]]
grep -Fxq "bazel_dep(name = \"rules_avro\", version = \"$version\")" .bcr/test/MODULE.bazel
notes=$(awk -v tag="$tag" '/^## / { show = $2 == tag; next } show' CHANGELOG.md)
[[ -n $notes ]]

mkdir dist
git -c tar.umask=0022 archive --format=tar \
  --prefix="$prefix/.bcr/test/" --add-file=test/consumer/User.avsc --add-file=test/consumer/User.avdl \
  --prefix="$prefix/" HEAD | gzip -n -9 > "dist/$archive"
(cd dist && shasum -a 256 "$archive" > "$archive.sha256")
printf '%s\n' "$notes"
