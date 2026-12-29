# Debugging Rust in Xcode

Set breakpoints in `.rs` files as in Swift, by clicking a line number. Use the Debug configuration, which is what Run uses. Release builds contain no Rust debug info, so breakpoints do not stop there.

## Console commands

These examples are for a stop on line 26 of `core/lib.rs`, after tapping **Analyze**.

| Command | Shows |
|---|---|
| `po words` | The value, close to Rust's `{:#?}` |
| `po words[0]` | One item of a `Vec`, slice or array |
| `po self.min_word_length` | A field; references are followed for you |
| `v words` | The value with its types, and strings letter by letter |
| `bt` | The call stack, from Rust back into Swift |
| `register read` | The CPU registers |

`po` prints values like this:

```
(lldb) po words
["Hello", "brave", "Rust", "world"]
(lldb) po longest_word
Some("world")
(lldb) po self
Analyzer { min_word_length: 1 }
```

Long lists stop at 100 items and nesting stops at 8 levels. In Swift code, `po` is the usual one.

## Limits

- **No method calls.** LLDB cannot run Rust code, so `po words.len()` fails. Use variables, fields and indexes, or store the result in a `let` and inspect that.
- **Moved variables show garbage.** Once Rust has moved a value, its old variable points to reused memory. In `analyze_async`, `text` is moved before the `.await`, so it is wrong on line 34 while `stats` is right.
- **LLDB prints a warning** that it has no plugin for Rust. You can ignore it.

## Problems and fixes

**The breakpoint never stops.** Check that the scheme runs the Debug configuration, and that the line has code on it. If you moved or renamed the project folder, run `cargo clean` in `example/core/` and build again: cargo keeps its old build, whose debug info points to the old folder.

**Clicking the line number does nothing.** Xcode only accepts breakpoints in files that macOS knows are source code, and macOS learns about `.rs` from other apps, such as CotEditor. Select the file and set its Type to any source type in the File Inspector. `xcodegen generate` resets this. You can also type `breakpoint set -f lib.rs -l 26` in the console.

**`.rs` files have no colors, or odd ones.** Check that `~/Library/Developer/Xcode/Specifications/Rust.xclangspec` exists, then restart Xcode. If you just regenerated the project, open another file and come back.

**A new `.rs` file is missing in Xcode.** Run `xcodegen generate` in `example/ios/`.

**`po` prints raw memory or "`po` was unsuccessful".** The debugger script did not load. Build once so `example/ios/Generated/lldbinit` exists, then run again. After a Rust update, run `sh xcode/test_po.sh`: the script builds on Rust's own LLDB formatters, which can change. [Inside the debugger](lldb-python.md) explains how.

**The app stops in Swift with `rustPanic`.** Rust panicked earlier. Run `breakpoint set -n rust_panic` in the console and try again to stop at the cause.
