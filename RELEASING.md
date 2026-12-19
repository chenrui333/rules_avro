# Releasing rules_avro

## Compatibility contract

Use Bzlmod. CI covers Bazel 8.9.0 and 9.3.3 and Avro 1.9.1, 1.11.5,
1.12.1 and 1.12.2. The last WORKSPACE revision is `5d3ab78`.
Remove `avro_repositories`, the old `avro` extension and its `use_repo`;
see the [migration guide](README.md#migrating-from-workspace-or-the-old-avro-extension).
The [published module](https://registry.bazel.build/modules/rules_avro/0.2.0) installs with:

```starlark
bazel_dep(name = "rules_avro", version = "0.2.0")
```

This installs the rules, not an application classpath. The [Maven example](test/consumer/MODULE.bazel)
uses matching core and tools versions; pin the transitive core graph in your
own lockfile. Only the executable fat jar excludes transitive dependencies.
The project's Maven install is dev-only. The [registry test](.bcr/test/MODULE.bazel)
uses a checksum-pinned standalone tool instead, without a module override,
custom Bazel registry or repository `.bazelrc` in the consumer.

Generation uses declared inputs and the execution JDK. Declare imported files;
use a registered hermetic execution JDK rather than relying on a machine-local
JDK for remote workers. CI checks sandboxed generation, no-op builds, incremental
schema edits and identical artifact hashes across independent output bases on
each tested platform. It does not certify a live remote executor, remote cache,
cross-platform byte identity or reproducibility across arbitrary tool versions.
Multi-input IDL schema generation still needs a POSIX shell.

On a synthetic 900-file tree the median packaging step fell from 4.09 s to
90 ms (three local runs, same zipper and source contents). This removes
per-file `touch` processes, not Java compilation. The separate archive action
adds a cache boundary; comparable hosted cold consumer builds took about
40–41 s, not a 45× end-to-end speedup.

## Prepare and publish

1. In a reviewed PR update `MODULE.bazel`, `.bcr/test/MODULE.bazel`, the README
   example and this example together. Add `## vX.Y.Z — YYYY-MM-DD` and curated
   notes to `CHANGELOG.md`. Verify `bazel_lib` and `rules_java` in the
   [BCR](https://registry.bazel.build/), and review any lock changes. Keep
   workflow pins at full SHAs; update the publisher CLI pin and digest in
   `tools/check_release.sh` when the reusable publisher changes its CLI.
2. From a clean committed checkout, with Git, Bash, gzip, shasum, jq, OpenSSL,
   curl, Node 22+, Bazelisk and unzip, run:

   ```bash
   tag=v0.2.0
   .github/workflows/release_prep.sh "$tag"
   tools/check_release.sh "$tag" dist
   ```

   The archive uses HEAD and includes copies of the two tracked consumer
   fixtures in `.bcr/test`. The script refuses to reuse `dist`. Main packages
   twice and verifies installation through a temporary registry. Merge only
   with the required `compatibility` check; wait for the **push** run of Main
   on the exact merged commit to pass. Renovate must pass the same gate.
3. Fetch master and tags. Review the exact SHA and confirm the tag is unused.
   Use a lightweight tag. No push or tag automatically publishes a release.

   ```bash
   git fetch origin master --tags
   sha=$(git rev-parse origin/master)
   gh run list --workflow main.yml --event push --commit "$sha"
   git tag "$tag" "$sha"
   git push origin "refs/tags/$tag"
   gh workflow run release.yml --ref "$tag" -f operation=release -f confirm="release $tag"
   ```

   The tag must be on master's history. The pinned `release_ruleset` tests the
   tag, uploads the source tarball, SHA-256 file and GitHub provenance bundle.
   The checkout-free draft check also needs contents write to see unpublished
   drafts. Only the reusable release job gets attestation permissions. Do not
   move a tag or replace a published asset. If no release exists after a
   failure, correct external problems and dispatch again on the same tag.
   Do not use the Actions rerun button: publication jobs run on attempt 1 only.
   For a partial draft inspect the original run's artifacts and upload only
   missing verified files without `--clobber`; publish only a matching draft.
   For incorrect public bytes or a code fix, choose a new version.

## Verify the published bytes and submit

Use the tagged checkout even if master has advanced. Keep the release files
outside the checkout in a new directory. Use a current GitHub CLI.

```bash
sha=$(git rev-parse "$tag^{commit}")
assets=$(mktemp -d)
gh release download "$tag" --dir "$assets"
archive="$assets/rules_avro-${tag#v}.tar.gz"
gh attestation verify "$archive" --repo chenrui333/rules_avro --bundle "$archive.intoto.jsonl" \
  --signer-workflow bazel-contrib/.github/.github/workflows/release_ruleset.yaml \
  --source-ref "refs/tags/$tag" --source-digest "$sha"
tools/check_release.sh "$tag" "$assets"
```

`submit-bcr` verifies the release independently and invokes `publish-to-bcr`
with tagged templates, not master. It does not rebuild or add assets. Archive
provenance is on GitHub; the optional three-file BCR attestation set is not
claimed. Automatic submission requires an immutable GitHub release because
the publisher downloads it again. If the release is mutable, use the manual
path below. For automation only, configure `BCR_PUBLISH_TOKEN` as an Actions
secret for a dedicated identity. The pinned workflow needs a classic PAT with
`public_repo` access to push to `chenrui333/bazel-central-registry` and open
an upstream PR. Never put credentials in a workflow. The publisher force-pushes a
generated branch, so the gate refuses any existing `rules_avro-$tag` branch.

```bash
gh workflow run release.yml --ref "$tag" -f operation=submit-bcr -f confirm="submit-bcr $tag"
```

Inspect the draft and mark it ready. If a branch or PR exists, resume it
manually, never force-push it. With no automation credential, create a branch
from the latest upstream BCR `main` in your fork, fetch the fork refs, and use
the same `publish-to-bcr` CLI revision and checksum in `tools/check_release.sh`:

```bash
# In the tagged rules checkout; bcr is the absolute path to the BCR branch.
cli="$assets/publish.mjs"
curl -fsSL https://raw.githubusercontent.com/bazel-contrib/publish-to-bcr/cebcb91f934347a6cec8a685b60d07378a8f0e2c/dist/cli/index.js -o "$cli"
echo "e297ce791b2aa2bbb523450953d9d3f249e65fc9d2d452a04cfea532e5c97458  $cli" | shasum -a 256 -c -
node "$cli" create-entry --github-repository=chenrui333/rules_avro \
  --local-artifact-path="$assets" --local-registry="$bcr" \
  --templates-dir="$PWD/.bcr" --module-version="${tag#v}" --tag="$tag"
cd "$bcr"
bazel run //tools:bcr_validation -- --check="rules_avro@${tag#v}"
```

Review the allowlist, maintainer ID, generated integrity, module and presubmit.
Commit only `modules/rules_avro`, push normally and open a PR against
`bazelbuild/bazel-central-registry:main`. Code 42 means BCR maintainer review
is needed, not permission to skip checks. Follow the [contribution guide](https://github.com/bazelbuild/bazel-central-registry/blob/main/docs/README.md).
After each BCR merge, copy `.bcr/test` from the **downloaded archive** into a
clean workspace. For each supported Bazel version, use fresh output and
repository caches with no overrides, custom mirrors or registry flags:

```bash
work=$(mktemp -d)
bazel --batch --ignore_all_rc_files --output_user_root="$work/output" build \
  --repository_cache="$work/downloads" --lockfile_mode=off \
  --check_direct_dependencies=error //:client //:protocol //:schema
```

Check `consumer/User.java` in `client_codegen.srcjar`, `consumer/Users.java`
in `protocol_codegen.srcjar` and `schema/User.avsc` under `bazel-bin`.
Only close publication issues after these checks pass.

The registry is add-only. For a bad version publish a fix, then submit a BCR
metadata PR adding the affected version and reason to `yanked_versions`.
Do not edit an accepted version or yank the latest version unless deprecating
the module according to BCR policy.
