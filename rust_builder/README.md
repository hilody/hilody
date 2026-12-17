# rust_builder

Flutter plugin package wrapping vendored `cargokit` to compile
`rust/crates/hilody_bridge` for Linux, Android, and iOS.

`cargokit/build_tool/lib/src/android_environment.dart` carries a local patch
that sets `CLANG_PATH` and `LIBCLANG_PATH` from the Android NDK so `bindgen`
(required by `rquickjs-sys` on Android) avoids host glibc headers. `tool/check_rust`
verifies the patch markers; re-apply the patch whenever re-vendoring cargokit.
See [docs/code-standards.md](../docs/code-standards.md) (Rust section) for
details.
