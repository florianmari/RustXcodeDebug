# RustXcodeDebug

A small iOS app with its core in Rust, set up so you can debug the Rust code in Xcode like Swift: click a breakpoint in a `.rs` file, run on the simulator or an iPhone, and inspect values with `po`.

<p align="center">
  <a href="docs/images/xcode.webp"><img src="docs/images/xcode.webp" width="900" alt="Xcode stopped at a breakpoint in lib.rs, showing the call stack from Rust to Swift, the Rust variables, and the output of po words and register read"></a>
  <br>
  <em>Stopped on a Rust line in Xcode, with <code>po</code> and <code>register read</code> in the console</em>
</p>

The app counts words. You type a text, Swift passes it to Rust through [UniFFI](https://mozilla.github.io/uniffi-rs/), and Rust returns the result. One button calls a normal Rust method, the other an async one.

## Quick start

You need an Apple silicon Mac with Xcode, [Rust](https://rustup.rs) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
cd ios
xcodegen generate
open RustXcodeDebug.xcodeproj
```

Pick a simulator and press Run. Xcode builds the Rust code for you.

To run on your iPhone, create `ios/Local.xcconfig` with your own values. Git ignores this file:

```
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.rustxcodedebug
DEVELOPMENT_TEAM = YOURTEAMID
```

For Rust syntax colors, install one file and restart Xcode:

```sh
# from the repository root
mkdir -p ~/Library/Developer/Xcode/Specifications
cp ios/xcode/Rust.xclangspec ~/Library/Developer/Xcode/Specifications/
```

## Your first Rust breakpoint

1. In Xcode, open `core/lib.rs` and click line number 26.
2. Run the app and tap **Analyze**.
3. Xcode stops in Rust. In the console, type `po words`.

See [Debugging Rust in Xcode](docs/debugging.md) for the commands and their limits.

## Where things are

| Path | What it is |
|---|---|
| `core/src/lib.rs` | The Rust core and its test |
| `ios/App/` | The SwiftUI app |
| `ios/project.yml` | The Xcode project definition; edit this, not the `.xcodeproj` |
| `ios/Signing.xcconfig` | Default bundle ID; loads your `Local.xcconfig` |
| `ios/build-rust.sh` | Builds Rust and the Swift bindings on every Xcode build |
| `ios/xcode/` | The debugger script, its test and the Rust colors |
| `ios/Generated/`, `ios/RustXcodeDebug.xcodeproj` | Generated, not in git |

## Tests

```sh
(cd core && cargo test)    # the Rust core
sh ios/xcode/test_po.sh    # the debugger scripts
```

## Documentation

- [Debugging Rust in Xcode](docs/debugging.md): console commands, limits, problems and fixes
- [How it works](docs/how-it-works.md): the build, debug info, calls between Swift and Rust, async, adding Rust code
- [Inside the debugger](docs/lldb-python.md): how LLDB, Python and Rust's formatters produce what `po` prints, and the bugs fixed here
- [Inside Xcode](docs/xcode-colors.md): how the Rust colors and breakpoint clicks work
