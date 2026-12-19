# Changelog

## v0.2.0 — 2026-12-13

First tagged release. **Breaking:** Bazel 7 and WORKSPACE support have ended.
Stay on `5d3ab78` until you can migrate to Bzlmod. Replace `avro_repositories`
and the old `avro` extension with your own Maven install. See the
[migration guide](https://github.com/chenrui333/rules_avro/blob/v0.2.0/README.md#getting-started).

- Tested with Bazel 8.9.0 and 9.3.3 and Avro 1.9.1, 1.11.5, 1.12.1 and 1.12.2.
  Consumers select and lock their own runtime and matching tools JAR.
- Schema and IDL generation use the execution JDK and declared inputs, including
  imported schemas, nested paths and filenames with spaces.
- Deterministic source archives use a single zipper response file, avoiding
  truncated large archives and per-file timestamp processes.

Install from the [Bazel Central Registry](https://registry.bazel.build/modules/rules_avro/0.2.0)
with `bazel_dep(name = "rules_avro", version = "0.2.0")`.
