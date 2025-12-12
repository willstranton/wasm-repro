load(":tomli.bzl", "loads")

def _impl(rctx):
    data = rctx.read(rctx.path(Label("//:Cargo.lock")))

    print("executing")
    result = loads(data)

    print(str(result)[:20] + "...")
#    print(str(result["package"][0]))
    print("done")

convert_starlark = repository_rule(
    implementation = _impl,
)
