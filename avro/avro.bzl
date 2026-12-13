load("@bazel_lib//lib:utils.bzl", "propagate_common_rule_attributes")
load("@rules_java//java:defs.bzl", _java_library = "java_library")
load("@rules_java//java/common:java_common.bzl", "java_common")

AvroInfo = provider()

# Strings resolve in the calling BUILD package, not in rules_avro's dev graph.
AVRO_LIBS_LABELS = {
    "tools": "@avro//:org_apache_avro_avro_tools",
    "core": "@avro//:org_apache_avro_avro",
}

_TOOL_ATTRS = {
    "_jdk": attr.label(
        default = Label("@bazel_tools//tools/jdk:current_java_runtime"),
        cfg = "exec",
        providers = [java_common.JavaRuntimeInfo],
    ),
    "avro_tools": attr.label(
        cfg = "exec",
        mandatory = True,
        allow_single_file = True,
    ),
}

_IDL_ATTRS = dict(
    _TOOL_ATTRS,
    srcs = attr.label_list(allow_files = [".avdl"], allow_empty = False),
    imports = attr.label_list(allow_files = [".avdl", ".avpr", ".avsc"]),
)

def _inputs(ctx, files):
    runtime = ctx.attr._jdk[java_common.JavaRuntimeInfo]
    return depset(files + [ctx.file.avro_tools], transitive = [runtime.files])

def _java_arg(value):
    # Java launcher argument files use double quotes, not shell escaping.
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'

def _source_arg(file):
    # Avro resolves imports via getParent().toUri(), including root-package inputs.
    return _java_arg("./" + file.path)

def _avro_args(ctx, command):
    # The launcher stops expanding @files after -jar <jar>, so include the
    # launcher arguments too. Keep one invocation even with thousands of inputs.
    args = ctx.actions.args()
    args.use_param_file("@%s", use_always = True)
    args.set_param_file_format("multiline")
    args.add("-Dfile.encoding=UTF-8").add("-jar").add(_source_arg(ctx.file.avro_tools))
    return args.add(command)

def _run_avro(ctx, mnemonic, inputs, args, output):
    ctx.actions.run(
        executable = ctx.attr._jdk[java_common.JavaRuntimeInfo].java_executable_exec_path,
        arguments = [args],
        inputs = _inputs(ctx, inputs),
        outputs = [output],
        mnemonic = mnemonic,
        toolchain = None,
    )

def _idl_schema_impl(ctx):
    output = ctx.actions.declare_directory(ctx.label.name)
    inputs = ctx.files.srcs + ctx.files.imports
    if len(ctx.files.srcs) == 1:
        args = _avro_args(ctx, "idl2schemata").add(_source_arg(ctx.files.srcs[0])).add(_source_arg(output))
        _run_avro(ctx, "AvroSchemata", inputs, args, output)
    else:
        # idl2schemata accepts one IDL at a time. A shared output tree must
        # have one producer, preserving the caller's order for duplicate names.
        paths = ctx.actions.args().add_all(ctx.files.srcs, format_each = "./%s")
        paths.use_param_file("%s", use_always = True)
        paths.set_param_file_format("multiline")
        ctx.actions.run_shell(
            inputs = _inputs(ctx, inputs),
            outputs = [output],
            arguments = [
                ctx.attr._jdk[java_common.JavaRuntimeInfo].java_executable_exec_path,
                ctx.file.avro_tools.path,
                output.path,
                paths,
            ],
            command = 'set -e; while IFS= read -r src; do "$1" -Dfile.encoding=UTF-8 -jar "$2" idl2schemata "$src" "$3" </dev/null; done < "$4"',
            mnemonic = "AvroSchemata",
            toolchain = None,
        )
    return [DefaultInfo(files = depset([output]))]

def avro_idl_schema(name, avro_tools = None, **kwargs):
    _avro_idl_schema(name = name, avro_tools = avro_tools or AVRO_LIBS_LABELS["tools"], **kwargs)

_avro_idl_schema = rule(
    attrs = _IDL_ATTRS,
    implementation = _idl_schema_impl,
)

def _idl_gen_impl(ctx):
    outputs = []
    for src in ctx.files.srcs:
        dest = ctx.actions.declare_file(ctx.label.name + "-proto/" + src.path[:-5] + ".avpr")
        args = _avro_args(ctx, "idl").add(_source_arg(src)).add(_source_arg(dest))
        _run_avro(ctx, "AvroIdl", [src] + ctx.files.imports, args, dest)
        outputs.append(dest)
    return [DefaultInfo(files = depset(outputs))]

_avro_idl_gen = rule(
    attrs = _IDL_ATTRS,
    implementation = _idl_gen_impl,
)

def _zip_entry(file):
    return file.tree_relative_path + "=" + file.path

def _gen_impl(ctx):
    sources = ctx.actions.declare_directory(ctx.label.name + "-sources")
    args = _avro_args(ctx, "compile")
    if ctx.attr.encoding:
        args.add("-encoding", _java_arg(ctx.attr.encoding))
    if ctx.attr.strings:
        args.add("-string")
    args.add(ctx.attr.type)

    # Never scan the execroot: an unsandboxed build can see undeclared siblings.
    # Preserve explicit file order for schemas referencing earlier definitions.
    srcs = ctx.files.srcs
    if not ctx.attr.files_not_dirs:
        extension = "avsc" if ctx.attr.type == "schema" else "avpr"
        srcs = sorted([src for src in srcs if src.extension == extension], key = _source_path)
    if not srcs:
        fail("No inputs for Avro " + ctx.attr.type)
    args.add_all(srcs, map_each = _source_arg).add(_source_arg(sources))
    _run_avro(ctx, "AvroCompile", srcs, args, sources)

    # Bazel expands the declared tree in stable order at execution time. Pass
    # the entire mapping to one zipper invocation, even beyond ARG_MAX.
    entries = ctx.actions.args()
    entries.add_all([sources], map_each = _zip_entry)
    entries.set_param_file_format("multiline")
    entries.use_param_file("@%s", use_always = True)
    ctx.actions.run(
        executable = ctx.executable._zipper,
        arguments = ["c", ctx.outputs.codegen.path, entries],
        inputs = [sources],
        outputs = [ctx.outputs.codegen],
        mnemonic = "AvroArchive",
        toolchain = None,
    )
    return [AvroInfo(codegen = ctx.outputs.codegen)]

def _source_path(src):
    return src.path

def avro_gen(name, avro_tools = None, **kwargs):
    _avro_gen(name = name, avro_tools = avro_tools or AVRO_LIBS_LABELS["tools"], **kwargs)

_avro_gen = rule(
    attrs = dict(
        _TOOL_ATTRS,
        srcs = attr.label_list(allow_files = [".avsc", ".avpr"], allow_empty = False),
        type = attr.string(default = "schema", values = ["schema", "protocol"]),
        strings = attr.bool(),
        encoding = attr.string(),
        files_not_dirs = attr.bool(),
        _zipper = attr.label(
            default = Label("@bazel_tools//tools/zip:zipper"),
            executable = True,
            cfg = "exec",
        ),
    ),
    outputs = {"codegen": "%{name}_codegen.srcjar"},
    implementation = _gen_impl,
)

def avro_java_library(
  name, srcs=[], type=None, strings=None, encoding=None, visibility=None, files_not_dirs=False, avro_libs=None, **kwargs):
    libs = avro_libs if avro_libs else AVRO_LIBS_LABELS
    tools = libs["tools"]
    deps = [libs["core"]]
    common_kwargs = propagate_common_rule_attributes(kwargs)

    avro_gen(
        name=name + '_srcjar',
        srcs = srcs,
        type = type,
        strings=strings,
        encoding=encoding,
        files_not_dirs=files_not_dirs,
        visibility=visibility,
        avro_tools=tools,
        **common_kwargs
    )
    args = {
        "name": name,
        "srcs": [name + '_srcjar'],
        "deps": deps,
        "visibility": visibility,
    }
    args.update(kwargs)
    _java_library(**args)

def avro_idl_gen(
        name,
        srcs = [],
        imports = [],
        strings = None,
        encoding = None,
        visibility = None,
        avro_tools = None,
        **kwargs):
    common_kwargs = propagate_common_rule_attributes(kwargs)
    _avro_idl_gen(
        name = name + "_idl",
        srcs = srcs,
        imports = imports,
        avro_tools = avro_tools or AVRO_LIBS_LABELS["tools"],
        **common_kwargs
    )

    avro_gen(
        name = name,
        srcs = [name + "_idl"],
        type = "protocol",
        strings = strings,
        encoding = encoding,
        visibility = visibility,
        files_not_dirs = True,
        avro_tools = avro_tools,
        **common_kwargs
    )

def avro_idl_java_library(
        name,
        srcs = [],
        imports = [],
        strings = None,
        encoding = None,
        visibility = None,
        avro_libs = None,
        **kwargs):
    """Generate a Java library from an AVRO IDL definition"""

    libs = avro_libs if avro_libs else AVRO_LIBS_LABELS
    tools = libs["tools"]
    deps = [libs["core"]]
    common_kwargs = propagate_common_rule_attributes(kwargs)

    avro_idl_gen(
        name = name + "_srcjar",
        srcs = srcs,
        imports = imports,
        strings = strings,
        encoding = encoding,
        visibility = visibility,
        avro_tools = tools,
        **common_kwargs
    )

    args = {
        "name": name,
        "srcs": [name + "_srcjar"],
        "deps": deps,
        "visibility": visibility
    }
    args.update(kwargs)
    _java_library(**args)
