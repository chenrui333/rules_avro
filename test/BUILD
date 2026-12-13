load("//avro:avro.bzl", "avro_gen", "avro_idl_gen", "avro_idl_schema", "avro_java_library")

avro_gen(
    name = "nested",
    srcs = [
        "more schemas/nested/Child.avsc",
        "more schemas/Top.avsc",
        ":large_protocol",
    ],
    encoding = "UTF-8",
    strings = True,
)

avro_gen(
    name = "ordered",
    files_not_dirs = True,
    srcs = ["more schemas/Top.avsc", "more schemas/First.avsc"],
)

avro_idl_schema(
    name = "multiple",
    srcs = ["src/User.avdl", "more schemas/Other.avdl"],
    imports = ["src/User.avsc"],
)

# Exceed xargs' typical 128 KiB command buffer without checking in generated files.
genrule(
    name = "large_protocol",
    outs = ["large.avpr"],
    cmd = """awk 'BEGIN {
        printf "{\\"protocol\\":\\"Large\\",\\"namespace\\":\\"com.example.n%0150d\\",\\"types\\":[", 1
        for (i = 0; i < 900; i++)
            printf "%s{\\"type\\":\\"enum\\",\\"name\\":\\"Entry%d\\",\\"symbols\\":[\\"VALUE\\"]}", i ? "," : "", i
        print "],\\"messages\\":{}}"
    }' > $@""",
)

avro_gen(
    name = "large",
    srcs = [":large_protocol"],
    files_not_dirs = True,
    type = "protocol",
)

avro_java_library(
    name = "defaults",
    srcs = glob(
        ["src/**/*.avsc"],
    ),
)

avro_java_library(
    name = "customs",
    strings = True,
    srcs = glob(
        ["src/**/*.avsc"],
    ),
)

avro_java_library(
    name = "files",
    strings = True,
    files_not_dirs = True,
    srcs = glob(
        ["src/**/*.avsc"],
    )
)
avro_java_library(
    name = "custom_tool",
    strings = True,
    srcs = glob(
        ["src/**/*.avsc"],
    ),
    # adds the dependency on the downloaded avro library to the java_library, so the sources can compile
    # while using the specified tools to compile the schema
     avro_libs = {"core": "@avro//:org_apache_avro_avro", "tools": "@avro//:org_apache_avro_avro_tools"}
)

avro_idl_gen(
    name = "idl",
    srcs = glob(
        ["src/**/*.avdl"],
    ),
    imports = glob(
        ["src/**/*.avsc"],
    )
)

avro_idl_schema(
    name = "schema",
    srcs = glob(
        ["src/**/*.avdl"],
    ),
    imports = glob(
        ["src/**/*.avsc"],
    )
)