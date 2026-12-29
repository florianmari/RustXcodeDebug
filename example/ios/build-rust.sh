#!/bin/sh
# Xcode build phase: builds the Rust core for the current destination and regenerates its Swift bindings.
set -eu
export PATH="$HOME/.cargo/bin:$PATH"
unset SDKROOT # Xcode's iOS SDK would leak into the proc macros and build scripts, which run on the Mac

# shortcut: Apple silicon only; add x86_64-apple-ios (and lipo it) for simulators on Intel Macs.
case "$PLATFORM_NAME" in
    iphoneos) target=aarch64-apple-ios ;;
    iphonesimulator) target=aarch64-apple-ios-sim ;;
    *) echo "error: unsupported platform $PLATFORM_NAME" >&2; exit 1 ;;
esac
case "$CONFIGURATION" in
    Release) profile=release; flag=--release ;;
    *) profile=debug; flag= ;;
esac

cd "$SRCROOT/../core"
cargo build --lib --target "$target" $flag
lib="target/$target/$profile/libtextstats.a"

out="$SRCROOT/Generated"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bindgen() { cargo run --quiet --features bindgen --bin uniffi-bindgen-swift -- "$lib" "$tmp" "$@"; }
bindgen --swift-sources
bindgen --headers
bindgen --modulemap --module-name textstatsFFI --modulemap-filename module.modulemap
# Rust's own LLDB formatters, so String and Vec show their contents, then our `po`.
cat > "$tmp/lldbinit" <<EOF
command script import "$(rustc --print sysroot)/lib/rustlib/etc/lldb_lookup.py"
command script import "$SRCROOT/../../xcode/rust_lldb.py"
EOF

# Only touch files that changed, so Xcode does not recompile or relink for nothing.
sync() { cmp -s "$1" "$2" || cp "$1" "$2"; }
mkdir -p "$out/include" "$BUILT_PRODUCTS_DIR"
sync "$tmp/textstats.swift" "$out/textstats.swift"
sync "$tmp/textstatsFFI.h" "$out/include/textstatsFFI.h"
sync "$tmp/module.modulemap" "$out/include/module.modulemap"
sync "$tmp/lldbinit" "$out/lldbinit"
sync "$lib" "$BUILT_PRODUCTS_DIR/libtextstats.a"
