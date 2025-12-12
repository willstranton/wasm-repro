def _impl(rctx):
    data = rctx.read(rctx.path(Label("//:Cargo.lock")))

    print("executing")
    result = toml.decode(data)

    print(str(result)[:20] + "...")
    print("done")

convert_bazel_native = repository_rule(
    implementation = _impl,
)
