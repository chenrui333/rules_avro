load("@bazel_lib//lib:utils.bzl", "propagate_common_rule_attributes")
load("@rules_java//java:defs.bzl", _java_library = "java_library")
load("@rules_java//java/common:java_common.bzl", "java_common")

AvroInfo = provider()

# Strings resolve in the calling BUILD package, not in rules_avro's dev graph.
AVRO_LIBS_LABELS = {
    "tools": "@avro//:org_apache_avro_avro_tools",
    "core": "@avro//:org_apache_avro_avro",
}

def _join_list(l, delimiter):
    """
    Join a list into a single string. Inverse of List#split()

    l: List[String]
    delimiter: String
    """
    joined = ""
    for item in l:
        joined += (item + delimiter)
    return joined

def _input_path(file):
    # Avro's IDL and schema parsers resolve imports via getParent().toUri().
    return "./" + file.path

def _files(files):
    if not files:
        return ""
    return " ".join([_input_path(f) for f in files])


def _common_dir(dirs):
    if not dirs:
        return ""

    if len(dirs) == 1:
        return dirs[0]

    split_dirs = [dir.split("/") for dir in dirs]

    shortest = min(split_dirs)
    longest = max(split_dirs)

    for i, piece in enumerate(shortest):
        # if the next dir does not match, we've found our common parent
        if piece != longest[i]:
            return _join_list(shortest[:i], "/")

    return _join_list(shortest, "/")

def _new_idl2schemata_command(ctx, src_file, gen_dir):
    java_path = ctx.attr._jdk[java_common.JavaRuntimeInfo].java_executable_exec_path

    return [
        "{java} -jar {tool} idl2schemata {src} {dest}".format(
            java = java_path,
            tool = ctx.file.avro_tools.path,
            src = _input_path(src_file),
            dest = gen_dir.path,
        ),
    ]

def _idl_schema_impl(ctx):
    files = []
    gen_dir = ctx.actions.declare_directory(
        "{out}".format(
            out = ctx.label.name,
        ),
    )

    commands = ["mkdir -p {gen_dir}".format(gen_dir = gen_dir.path)]
    for file in ctx.files.srcs:
        commands.extend(_new_idl2schemata_command(ctx, file, gen_dir))

    # forcing a timestamp for deterministic artifacts
    commands.append("find {gen_dir} -exec touch -t 198001010000 {{}} \\;".format(
        gen_dir = gen_dir.path,
    ))

    inputs = ctx.files.srcs + ctx.files.imports + ctx.files._jdk + [
        ctx.file.avro_tools,
    ]

    ctx.actions.run_shell(
        inputs = inputs,
        outputs = [gen_dir],
        command = " && ".join(commands),
        progress_message = "generating avro schemata",
        arguments = [],
    )

    return [
        DefaultInfo(files = depset([gen_dir])),
    ]

def avro_idl_schema(name, avro_tools = None, **kwargs):
    _avro_idl_schema(name = name, avro_tools = avro_tools or AVRO_LIBS_LABELS["tools"], **kwargs)

_avro_idl_schema = rule(
    attrs = {
        "srcs": attr.label_list(
            allow_files = [".avdl"],
        ),
        "imports": attr.label_list(
            allow_files = [".avdl", ".avpr", ".avsc"],
        ),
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
    },
    implementation = _idl_schema_impl,
)

def _new_idl_command(ctx, src_file, gen_dir, outputs):
    java_path = ctx.attr._jdk[java_common.JavaRuntimeInfo].java_executable_exec_path
    dest = ctx.actions.declare_file(
        gen_dir + "/" + src_file.path[:src_file.path.rfind(".")] + ".avpr",
    )
    outputs.append(dest)

    return [
        "mkdir -p {dest}".format(dest = dest.dirname),
        "{java} -jar {tool} idl {src} {dest}".format(
            java = java_path,
            tool = ctx.file.avro_tools.path,
            src = _input_path(src_file),
            dest = dest.path,
        ),
        # forcing a timestamp for deterministic artifacts
        "touch -t 198001010000 {dest}".format(dest = dest.path),
    ]

def _idl_gen_impl(ctx):
    all_outputs = []
    gen_dir = "{out}-proto".format(
        out = ctx.label.name,
    )

    base_inputs = ctx.files.imports + ctx.files._jdk + [
        ctx.file.avro_tools,
    ]

    for file in ctx.files.srcs:
        outputs = []
        commands = _new_idl_command(ctx, file, gen_dir, outputs)
        ctx.actions.run_shell(
            inputs = [file] + base_inputs,
            outputs = outputs,
            command = " && ".join(commands),
            progress_message = "generating avro proto for {}".format(file.basename),
            arguments = [],
        )

        all_outputs.extend(outputs)

    return [
        DefaultInfo(files = depset(all_outputs)),
    ]

_avro_idl_gen = rule(
    attrs = {
        "srcs": attr.label_list(
            allow_files = [".avdl"],
        ),
        "imports": attr.label_list(
            allow_files = [".avdl", ".avpr", ".avsc"],
        ),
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
    },
    implementation = _idl_gen_impl,
)

def _new_generator_command(ctx, src_dir, type, gen_dir):
  java_path = ctx.attr._jdk[java_common.JavaRuntimeInfo].java_executable_exec_path
  gen_command  = "{java} -jar {tool} compile ".format(
     java=java_path,
     tool=ctx.file.avro_tools.path,
  )

  if ctx.attr.strings:
    gen_command += " -string"

  if ctx.attr.encoding:
    gen_command += " -encoding {encoding}".format(
      encoding=ctx.attr.encoding
    )

  gen_command += " {type} {src} {gen_dir}".format(
    src=src_dir,
    type=type,
    gen_dir=gen_dir,
  )

  return gen_command


def _gen_impl(ctx):
    src_dir = _files(ctx.files.srcs) if ctx.attr.files_not_dirs else (_common_dir([f.dirname for f in ctx.files.srcs]) or ".")

    gen_dir = "{out}-tmp".format(
         out=ctx.outputs.codegen.path
    )

    commands = [
        # Remove source files generated by previous executions.
        "rm -rf {gen_dir}".format(gen_dir=gen_dir),
        "mkdir -p {gen_dir}".format(gen_dir=gen_dir),
        _new_generator_command(ctx, src_dir, ctx.attr.type, gen_dir),
        # forcing a timestamp for deterministic artifacts
        "find {gen_dir} -exec touch -t 198001010000 {{}} \\;".format(
          gen_dir=gen_dir
        ),
        "base_dir=$(pwd)",
        "pushd {gen_dir}".format(gen_dir = gen_dir),
        # Sort the entries when zipping in order to guarantee deterministic outputs.
        # Note that we use zip instead of jar because jar does not seem to respect insert ordering.
        # zipper recreates its output on every invocation. Keep the list outside the archive.
        "set -o pipefail",
        "list=\"${{base_dir}}/{output}.params\"".format(output = ctx.outputs.codegen.path),
        "trap 'rm -f \"$list\"' EXIT",
        "find . -print | LC_ALL=C sort > \"$list\"",
        "\"${{base_dir}}/{zipper}\" c \"${{base_dir}}/{output}\" \"@$list\"".format(
            zipper = ctx.executable._zipper.path,
            output = ctx.outputs.codegen.path,
        ),
        # Leave the source files we created in gen_dir, since they are useful for IDE code navigation.
    ]

    inputs = ctx.files.srcs + ctx.files._jdk + [
      ctx.file.avro_tools,
    ]

    ctx.actions.run_shell(
        inputs = inputs,
        tools = [ctx.executable._zipper],
        outputs = [ctx.outputs.codegen],
        command = " && ".join(commands),
        progress_message = "generating avro srcs",
        arguments = [],
    )

    return [AvroInfo(codegen = ctx.outputs.codegen)]

def avro_gen(name, avro_tools = None, **kwargs):
    _avro_gen(name = name, avro_tools = avro_tools or AVRO_LIBS_LABELS["tools"], **kwargs)

_avro_gen = rule(
    attrs = {
        "srcs": attr.label_list(
          allow_files = [".avsc", ".avpr"],
        ),
        "type": attr.string(
            default = "schema",
            values = ["schema", "protocol"],
        ),
        "strings": attr.bool(),
        "encoding": attr.string(),
        "files_not_dirs": attr.bool(
            default = False
        ),
        "_jdk": attr.label(
                    default=Label("@bazel_tools//tools/jdk:current_java_runtime"),
                    cfg = "exec",
                    providers = [java_common.JavaRuntimeInfo]
                ),
        "_zipper": attr.label(
            default = Label("@bazel_tools//tools/zip:zipper"),
            executable = True,
            cfg = "exec",
        ),
        "avro_tools": attr.label(
            cfg = "exec",
            mandatory = True,
            allow_single_file = True,
        )
    },
    outputs = {
        "codegen": "%{name}_codegen.srcjar",
    },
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
