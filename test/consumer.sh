#!/bin/bash
set -euo pipefail

root=$(pwd -P)
work=$(mktemp -d)
# Only change directories in this disposable tree, never symlink targets.
trap 'find "$work" -type d -exec chmod u+w {} +; rm -rf "$work"' EXIT
work=$(cd "$work" && pwd -P)
mkdir "$work/project"
cp test/consumer/{BUILD.bazel,MODULE.bazel,User.avsc,User.avdl} .bazelversion "$work/project/"
cd "$work/project"
version=${1:-1.12.1}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
sed "s/^AVRO_VERSION = .*/AVRO_VERSION = \"$version\"/" MODULE.bazel > module
mv module MODULE.bazel

# No parent workspace, user rc, action cache or existing repository downloads.
cmd=(bazel --batch --ignore_all_rc_files --output_user_root="$work/output" build
     --override_module="rules_avro=$root" --repository_cache="$work/repository"
     --module_mirrors=https://bcr.cloudflaremirrors.com
     --check_direct_dependencies=error --sandbox_default_allow_network=false)
for field in first second; do
  "${cmd[@]}" --execution_log_json_file="$work/actions.json" //:client //:protocol //:schema
  if [[ $field == first ]]; then
    for artifact in avro avro-tools; do
      grep -F "$artifact-$version.jar" "$work/actions.json" >/dev/null || {
        echo "Missing $artifact $version in executed actions" >&2
        exit 1
      }
    done
  fi
  unzip -Z1 bazel-bin/libclient.jar | grep -Fx 'consumer/User.class'
  unzip -Z1 bazel-bin/protocol_codegen.srcjar | grep -E '(^|/)consumer/Users\.java$'
  unzip -p bazel-bin/client_srcjar_codegen.srcjar '*User.java' > User.java
  unzip -p bazel-bin/protocol_codegen.srcjar '*User.java' > Imported.java
  getter=getFirst
  if [[ $field == second ]]; then getter=getSecond; fi
  grep -F "String $getter()" User.java >/dev/null
  grep -F "$getter()" Imported.java >/dev/null
  grep -F "\"$field\"" bazel-bin/schema/User.avsc >/dev/null
  if [[ $field == first ]]; then
    sed 's/"first"/"second"/' User.avsc > changed
    mv changed User.avsc
  fi
done
