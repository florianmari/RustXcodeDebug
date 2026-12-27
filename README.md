# RustXcodeDebug

**Debug Rust in Xcode like Swift.** Click a breakpoint in a `.rs` file, run on the simulator or an iPhone, and read Rust values with `po`.

<p align="center">
  <a href="docs/images/xcode.webp"><img src="docs/images/xcode.webp" width="900" alt="Xcode stopped at a breakpoint in lib.rs, showing the call stack from Rust to Swift, the Rust variables, and the output of po words and register read"></a>
  <br>
  <em>Stopped on a Rust line in Xcode, with <code>po</code> and <code>register read</code> in the console</em>
</p>

If your app has a Rust core, Xcode can stop in it, but it shows `.rs` files without colors and Rust values as raw memory. This repo fixes that with one debugger script and one color file. Nothing is added to your app.

Printing a `Vec<String>` in Xcode's debugger, before:

```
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

After:

```
(lldb) po order.tags
["a", "b"]
```

## What you get

- **Readable values.** `po` prints structs, enums, `Option`, `Vec`, `HashMap` and more, close to Rust's `{:#?}`.
- **Paths.** `po self.items[0].name` works and follows references.
- **Rust syntax colors** in Xcode's editor.
- **Swift debugging unchanged.** In Swift code, `po` is still Xcode's own.
- **Fixes for two bugs** in Rust's own LLDB formatters: `None` shown as `Some(garbage)`, and Swift values shown as `{}`.

LLDB cannot run Rust code, so expressions such as `po words.len()` do not work. See [all the limits](docs/debugging.md#limits).

## Install

You need a Mac with Xcode and [Rust](https://rustup.rs), and an Xcode project that links a Rust static library. The library must be a debug build (`cargo build` without `--release`), made on the same Mac. [UniFFI](https://mozilla.github.io/uniffi-rs/) is optional; plain C functions work too.

Run [`install.sh`](install.sh):

```sh
curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh
```

This installs `rust_lldb.py` and `lldbinit` in `~/Library/Developer/Xcode/RustXcodeDebug`, wires it into `~/.lldbinit` (or `~/.lldbinit-Xcode` if you already have one), and copies `Rust.xclangspec` into `~/Library/Developer/Xcode/Specifications`.

To also mark `.rs` files in an existing Xcode project for syntax coloring (close the project and commit it first):

```sh
curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh -s -- --project YourApp.xcodeproj
```

Then in Xcode:

1. Add your `.rs` files to the project as groups, without adding them to a target.
2. Restart Xcode so it loads the Rust colors.
3. Click a line number in a `.rs` file and run. If the click does nothing, see [Problems and fixes](docs/debugging.md#problems-and-fixes).

### Installer options

If you cloned the repo, run `sh install.sh` with the same flags.

| Option | What it does |
|---|---|
| `--project PATH` | Mark `.rs` files in `PATH` (`.xcodeproj` or `project.pbxproj`) for Rust colors. Run again after adding `.rs` files. |
| `--no-lldbinit` | Do not edit `~/.lldbinit`; set **LLDB Init File** in your scheme to `~/Library/Developer/Xcode/RustXcodeDebug/lldbinit` instead. |
| `--no-colors` | Skip installing `Rust.xclangspec`. |
| `--uninstall` | Remove the installed files and the `~/.lldbinit` entry (and unmark any `--project` passed). |

<details>
<summary>Manual setup (without the installer)</summary>

### 1. Readable values

Copy [`rust_lldb.py`](ios/xcode/rust_lldb.py) into your project, then run this in the folder you put it in:

```sh
cat > lldbinit <<EOF
command script import "$(rustc --print sysroot)/lib/rustlib/etc/lldb_lookup.py"
command script import "$PWD/rust_lldb.py"
EOF
```

In Xcode, choose Product > Scheme > Edit Scheme > Run > Info, and set **LLDB Init File** to that `lldbinit`.

The file contains paths from your Mac, so keep it out of git. The example writes it on every build instead, in [`build-rust.sh`](ios/build-rust.sh).

### 2. Breakpoints

Add your `.rs` files to the Xcode project as groups, without adding them to a target. Then click a line number, as in Swift. If the click does nothing, see [Problems and fixes](docs/debugging.md#problems-and-fixes).

### 3. Colors (optional)

Copy [`Rust.xclangspec`](ios/xcode/Rust.xclangspec) into Xcode's folder:

```sh
mkdir -p ~/Library/Developer/Xcode/Specifications
cp Rust.xclangspec ~/Library/Developer/Xcode/Specifications/
```

Close the project, commit it, and mark its `.rs` files as Rust, with your project's name:

```sh
sed -i '' -E '/\.rs \*\/ = /{/xcLanguageSpecificationIdentifier/!s/ };$/ xcLanguageSpecificationIdentifier = xcode.lang.tightbeam; };/;}' YourApp.xcodeproj/project.pbxproj
```

Restart Xcode. Run the `sed` command again when you add `.rs` files. [Inside Xcode](docs/xcode-colors.md) explains why it says `tightbeam`.

</details>

## Try it with the example app

The repo includes a small iOS app that counts words in Rust, with everything above already set up. It needs an Apple silicon Mac and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
cd ios
xcodegen generate
open RustXcodeDebug.xcodeproj
```

1. In Xcode, open `core/lib.rs` and click line number 26.
2. Pick a simulator, press Run, and tap **Analyze** in the app.
3. Xcode stops in Rust. In the console, type `po words`.

For the colors, run `sh install.sh` (or copy `ios/xcode/Rust.xclangspec` to `~/Library/Developer/Xcode/Specifications/`) and restart Xcode; the project is already marked.

To run on your iPhone, create `ios/Local.xcconfig` with your own values. Git ignores this file:

```
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.rustxcodedebug
DEVELOPMENT_TEAM = YOURTEAMID
```

## Documentation

- [Debugging Rust in Xcode](docs/debugging.md): console commands, limits, problems and fixes
- [Inside the debugger](docs/lldb-python.md): how LLDB, Python and Rust's formatters produce what `po` prints, and the bugs fixed here
- [Inside Xcode](docs/xcode-colors.md): how the Rust colors and breakpoint clicks work
- [How the example works](docs/how-it-works.md): the build, debug info, calls between Swift and Rust, async

## What's in the repo

| Path | What it is |
|---|---|
| `install.sh` | Installer for macOS and Xcode |
| `ios/xcode/` | **The solution**: the debugger script, its test and the Rust colors |
| `core/` | Example: the Rust library |
| `ios/App/` | Example: the SwiftUI app |
| `ios/build-rust.sh` | Example: builds Rust, the Swift bindings and `lldbinit` on every Xcode build |
| `ios/project.yml` | Example: the Xcode project definition; edit this, not the `.xcodeproj` |

To run the tests:

```sh
sh ios/xcode/test_po.sh    # the debugger script
(cd core && cargo test)    # the example's Rust library
```

Checked with Xcode 27.1 and Rust 1.100.1. The colors rely on Xcode internals that Apple does not document, so a new Xcode version may break them.

## License

[MIT](LICENSE)
