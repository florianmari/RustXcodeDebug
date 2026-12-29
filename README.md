# RustXcodeDebug

**Debug Rust in Xcode like Swift.** Set breakpoints in `.rs` files, get Rust syntax highlighting in Xcode's editor, and inspect Rust values with `po` on the simulator, a device, or macOS.

<p align="center">
  <a href="docs/images/xcode.webp"><img src="docs/images/xcode.webp" width="900" alt="Xcode stopped at a breakpoint in lib.rs, showing the call stack from Rust to Swift, the Rust variables, and the output of po words and register read"></a>
  <br>
  <em>Stopped on a Rust line in Xcode, with <code>po</code> and <code>register read</code> in the console</em>
</p>

Xcode can already stop in a Rust static library, but `.rs` files have no syntax colors and Rust values print as raw memory. RustXcodeDebug fixes both with one LLDB script and one Xcode language spec. Nothing is added to your app.

**Before:**

```text
(lldb) po order.tags
warning: `po` was unsuccessful, running `p` instead
(alloc::vec::Vec<alloc::string::String, alloc::alloc::Global>) {
  buf = {
    inner = {
      ptr = (pointer = "\U00000001")
      cap = (__0 = 2)
      alloc = {}
    }
    _marker = {}
  }
  len = 2
}
```

**After:**

```text
(lldb) po order.tags
["a", "b"]
```

## Features

- **Readable `po` output** — prints structs, enums, `Option`, `Result`, `Vec`, `HashMap`, tuples, and pointers like Rust's `{:#?}`.
- **Path lookup** — `po self.items[0].name` works and auto-dereferences pointers/references.
- **Rust syntax highlighting** — native Xcode theme colors for `.rs` files.
- **Swift untouched** — in Swift frames, `po` and the variables view behave identically to stock Xcode.
- **Fixes two bugs in Rust's LLDB formatters** — `None` displaying as `Some(<garbage>)` (LLVM < 23 tag truncation), and Swift values displaying as `{}`.

> LLDB cannot evaluate Rust code, so method calls like `po words.len()` are not supported. See [limits and workarounds](docs/debugging.md#limits).

## Install

**Requirements:** macOS with Xcode, [Rust](https://rustup.rs), and an Xcode project linking a debug Rust static library (`cargo build`, without `--release`, built on the same Mac). Works with plain C FFI or [UniFFI](https://mozilla.github.io/uniffi-rs/).

### 1. Install on your Mac (one-time)

```sh
curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh
```

This installs `rust_lldb.py` and a generated `lldbinit` in `~/Library/Developer/Xcode/RustXcodeDebug/`, hooks it into `~/.lldbinit` (or `~/.lldbinit-Xcode` if present), and copies `Rust.xclangspec` to `~/Library/Developer/Xcode/Specifications/`.

### 2. Enable in your Xcode project

1. Add your `.rs` files to the Xcode project as groups (do **not** add them to any build target).
2. *(Optional, for syntax colors)* Close the project, commit your changes, and mark its `.rs` files:
   ```sh
   curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh -s -- --project YourApp.xcodeproj
   ```
   Re-run this whenever you add new `.rs` files.
3. Restart Xcode, click a line number in a `.rs` file, and run. If clicking the gutter does nothing, see [Problems and fixes](docs/debugging.md#problems-and-fixes).

### Installer options

If you cloned the repo, run `sh install.sh` with the same flags.

| Option | Effect |
|---|---|
| `--project PATH` | Mark `.rs` files in `PATH` (`.xcodeproj` or `project.pbxproj`) for Rust colors. May be passed multiple times. |
| `--no-lldbinit` | Do not edit `~/.lldbinit`; instead set **LLDB Init File** in your scheme (*Product > Scheme > Edit Scheme > Run > Info*) to `~/Library/Developer/Xcode/RustXcodeDebug/lldbinit`. |
| `--no-colors` | Install only the LLDB debugger script, without `Rust.xclangspec`. |
| `--uninstall` | Remove installed files, clean up `~/.lldbinit`, and unmark any `--project` passed. |

To uninstall everything:

```sh
curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh -s -- --uninstall
```

<details>
<summary>Manual setup (without <code>install.sh</code>)</summary>

1. **Debugger script:** Copy [`xcode/rust_lldb.py`](xcode/rust_lldb.py) into your project and generate an `lldbinit` next to it:
   ```sh
   cat > lldbinit <<EOF
   command script import "$(rustc --print sysroot)/lib/rustlib/etc/lldb_lookup.py"
   command script import "$PWD/rust_lldb.py"
   EOF
   ```
   Set **LLDB Init File** in *Product > Scheme > Edit Scheme > Run > Info* to that file (keep `lldbinit` out of git since it contains machine-specific paths; see [`example/ios/build-rust.sh`](example/ios/build-rust.sh) for generating it on build).

2. **Breakpoints:** Add your `.rs` files to the Xcode project as groups without adding them to a target.

3. **Colors (optional):** Copy [`xcode/Rust.xclangspec`](xcode/Rust.xclangspec) into `~/Library/Developer/Xcode/Specifications/`, close and commit your project, then mark its `.rs` files:
   ```sh
   mkdir -p ~/Library/Developer/Xcode/Specifications
   cp xcode/Rust.xclangspec ~/Library/Developer/Xcode/Specifications/
   sed -i '' -E '/\.rs \*\/ = /{/xcLanguageSpecificationIdentifier/!s/ };$/ xcLanguageSpecificationIdentifier = xcode.lang.tightbeam; };/;}' YourApp.xcodeproj/project.pbxproj
   ```
   Restart Xcode. [Inside Xcode](docs/xcode-colors.md) explains why it uses `tightbeam`.

</details>

## Try the example app

[`example/`](example/) contains a small iOS SwiftUI + Rust (UniFFI) word-counter app with everything preconfigured. It requires an Apple silicon Mac and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
sh install.sh                                       # installs Rust colors & LLDB script
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
cd example/ios
xcodegen generate
open RustXcodeDebug.xcodeproj
```

1. Restart Xcode if it was already open (so it loads the color spec).
2. Open `core/lib.rs` and set a breakpoint on line 26.
3. Run on a simulator, tap **Analyze**, and type `po words` in the debug console.

To run on a physical iPhone, create `example/ios/Local.xcconfig` (gitignored):

```xcconfig
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.rustxcodedebug
DEVELOPMENT_TEAM = YOURTEAMID
```

## Repository layout

```text
├── install.sh           # macOS / Xcode installer
├── xcode/               # The tool: rust_lldb.py, Rust.xclangspec, and test_po.sh
├── example/
│   ├── core/            # Demo Rust library (UniFFI)
│   └── ios/             # Demo SwiftUI app + XcodeGen spec + build script
└── docs/                # Deep dives and troubleshooting
```

## Documentation

- [Debugging Rust in Xcode](docs/debugging.md) — console commands, limits, and troubleshooting
- [Inside the debugger](docs/lldb-python.md) — how LLDB, Python, and Rust's formatters work, and the two bugs fixed here
- [Inside Xcode](docs/xcode-colors.md) — how Rust syntax colors and breakpoint clicks work under the hood
- [How the example works](docs/how-it-works.md) — build script, DWARF debug maps, Swift/Rust FFI, and async

## Tests & compatibility

```sh
sh xcode/test_po.sh                 # LLDB formatter & Swift regression tests
(cd example/core && cargo test)     # example Rust crate tests
```

Tested with Xcode 27.1 and Rust 1.100.1. Syntax highlighting relies on undocumented Xcode internals and may need updates on future Xcode releases.

## License

[MIT](LICENSE)
