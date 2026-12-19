# bazel avro rules <!-- omit in toc -->

[![Main](https://github.com/chenrui333/rules_avro/actions/workflows/main.yml/badge.svg)](https://github.com/chenrui333/rules_avro/actions/workflows/main.yml)

> [Bazel](https://bazel.build/) rules for generating java sources and libraries from [avro](https://avro.apache.org/) schemas

## Rules

- [Rules](#rules)
- [Getting started](#getting-started)
- [avro_gen](#avro_gen)
- [avro_java_library](#avro_java_library)

## Getting started

Use Bzlmod on Bazel 8.9 or 9 (tested with 8.9.0 and 9.3.3) on Linux or macOS.
To install [rules_avro from the Bazel Central Registry](https://registry.bazel.build/modules/rules_avro/0.2.0),
add this to `MODULE.bazel`:

```python
bazel_dep(name = "rules_avro", version = "0.2.0")
```

No local checkout, module override or custom registry is required. This installs
the rules, not the Avro runtime or compiler.

### Configure Avro

If you use `rules_jvm_external`, copy the [consumer example](test/consumer/MODULE.bazel)
starting at `bazel_dep(name = "rules_jvm_external", ...)` into your module.
Keep the versioned `rules_avro` dependency above instead of the test harness's
unversioned one. Use the same version for `avro` and `avro-tools`; resolve core
transitively, but exclude `*:*` from the self-contained executable tools jar.
CI exercises Avro 1.9.1, 1.11.5, 1.12.1 and 1.12.2. Prefer 1.12.2 for new builds.
If your existing Maven graph uses another repository, pass its labels via
`avro_libs = {"core": ..., "tools": ...}` or `avro_tools` for generation only.

For reproducibility, set `lock_file = "//:maven_install.json"` on your own
`maven.install`, create the empty file in a Bazel package, run
`REPIN=1 bazel run @avro//:pin` and commit the result. Repeat after changing
coordinates or repositories. This repository's lock is for its tests only;
the dev dependencies and pinned versions do not enter your module graph.

In `BUILD.bazel`:

```python
load("@rules_avro//avro:avro.bzl", "avro_java_library")

avro_java_library(
    name = "user",
    srcs = ["User.avsc"],
)
```

With [User.avsc](test/consumer/User.avsc) beside `BUILD.bazel`, run
`bazel build //:user` from the workspace root. If Bazel cannot find a local
JDK, use `bazel build --java_runtime_version=remotejdk_21 //:user` to download
one. See [RELEASING.md](RELEASING.md) for release verification and
reproducibility limits.

### Migrating from WORKSPACE or the old `avro` extension

Remove the archive setup, `avro_repositories()`, the old `use_extension` for
`avro/extensions.bzl`, its `avro.avro_artifacts()` calls and `use_repo(avro, "avro")`.
Bazel 9 removed WORKSPACE; stay on commit `5d3ab78` if you still require Bazel 7
or WORKSPACE. Keep existing `@io_bazel_rules_avro` loads by setting
`repo_name = "io_bazel_rules_avro"` on the `rules_avro` dependency.
Replace loads of `AVRO_CORE_LABEL` and `AVRO_TOOLS_LABEL` with labels from
your Maven repository. In `select()` branches for `avro_tools`, use an explicit
label instead of `None` (for example `@avro//:org_apache_avro_avro_tools`).

## avro_gen

```python
avro_gen(name, srcs, strings, encoding)
```

Generates `.srcjar` containing generated `.java` source files from a collection of `.avsc` schemas

Only declared files are compiled, including files in separate directories.
The default is path order; set `files_not_dirs = True` to keep the declared
order when a schema depends on an earlier definition. Generated sources live
in a declared Bazel output tree, not an undeclared temporary directory.

<table class="table table-condensed table-bordered table-params">
  <colgroup>
    <col class="col-param" />
    <col class="param-description" />
  </colgroup>
  <thead>
    <tr>
      <th colspan="2">Attributes</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td><code>name</code></td>
      <td>
        <code>Name, required</code>
        <p>A unique name for this rule.</p>
      </td>
    </tr>
    <tr>
      <td><code>srcs</code></td>
      <td>
        <code>List of labels, required</code>
        <p>
          List of <code>.avsc</code> files used as inputs for code generation
        </p>
      </td>
    </tr>
    <tr>
      <td><code>strings</code></td>
      <td>
        <code>Boolean, optional</code>
        <p>use <code>java.lang.String</code> instead of <code>Utf8</code>.</p>
      </td>
    </tr>
    <tr>
      <td><code>encoding</code></td>
      <td>
        <code>String, optional</code>
        <p>set the encoding of output files.</p>
      </td>
    </tr>
    <tr>
      <td><code>avro_tools</code></td>
      <td>
        <code>Label, optional</code>
        <p>Runnable tools jar. Defaults to <code>@avro//:org_apache_avro_avro_tools</code>.</p>
      </td>
    </tr>
  </tbody>
</table>

## avro_java_library

```python
avro_java_library(name, srcs, strings, encoding)
```

Same as above except
  * instead of `avro_tools`, provide `avro_libs` as a dict(core, tools) of Labels for the avro libraries.
    * See tests for an example the re-uses the downloaded library explicitly
  * the outputs include those provided by `java_library` rules.
