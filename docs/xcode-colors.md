# Inside Xcode: Rust colors and breakpoints

Xcode has no Rust support and no public way to add a language. None of this is documented by Apple. It was found by inspecting Xcode 27.1, and only checked on that version.

## How Xcode colors a file

Two pieces inside `SourceModel.framework` work together:

| Piece | Says | Can be loaded from outside Xcode.app |
|---|---|---|
| **Metadata**, a `.plist` | Which files belong to a language, its comment style, and which specification to use | No |
| **Specification**, an `.xclangspec` | The rules that split text into keywords, strings, types… | Yes, from `~/Library/Developer/Xcode/Specifications` |

So we can add rules, but not a language to attach them to. The way around it is that a specification loaded later replaces an earlier one with the same identifier.

## Borrowing Tightbeam

Tightbeam is a language Apple uses internally. Its metadata ships in Xcode:

```
languageName           Tightbeam
isHidden               true
languageSpecification  xcode.lang.tightbeam
commentSyntaxes        /* */ and //
```

It suits this well: it is hidden from Xcode's menus, few people outside Apple have such files, and its comments look like Rust's.

1. `Rust.xclangspec` defines `xcode.lang.tightbeam` again, with Rust's rules.
2. `project.yml` assigns that language to each `.rs` file. XcodeGen has no option for it, so `postGenCommand` adds it to the project file with `sed`:

```
lib.rs = {isa = PBXFileReference; … xcLanguageSpecificationIdentifier = xcode.lang.tightbeam; };
```

This is the setting that Editor > Syntax Coloring changes. Setting the file's type to Tightbeam's instead did not work: Xcode still treated the file as a "Rust script" without colors.

Xcode reads specifications once, at launch, so restart it after changing the file. A real `.tightbeam` file would now get Rust's colors.

## The rules

Each rule has an identifier and a `Syntax` block:

```
{
    Identifier = "rust.lang.lifetime";
    Syntax = {
        StartChars = "'";                          // only try here
        Match = ( "^'[A-Za-z_][A-Za-z0-9_]*" );
        Type = "xcode.syntax.attribute";           // the color, from the Xcode theme
    };
}
```

| Key | Meaning |
|---|---|
| `StartChars` | Characters that can start the rule, to skip useless attempts |
| `Match` | Regular expressions for the whole token |
| `Start`, `End`, `Until`, `EscapeChar` | For text between two markers, such as strings |
| `Recursive` | The rule can contain itself, for nested `/* */` and `{ }` |
| `Foldable` | Xcode can fold the block |
| `IncludeRules` | The rules to try inside, in order |
| `Type` | The theme color to use |

The first rule that matches wins, so the order in `IncludeRules` matters:

- `///` before `//`, or doc comments become normal ones.
- Character before lifetime, so that `'a'` is a character and `'a` a lifetime.
- `CONSTANT` before `Type`, since both start with a capital letter.
- The plain identifier last. It takes whole words, so the `for` in `wait_for` is not colored.

Known limits: raw strings work up to `r##"…"##`, and an attribute ends at its first `]`. The rules only see text, so they cannot tell a type from an enum variant.

## Why the line numbers accept breakpoints

This does not depend on the colors. When you click a line number, Xcode checks the file's type (`-[IDEBreakpointManager _canSetBreakpointAtURL:]`) and only accepts types that conform to `public.source-code`.

macOS has no type for `.rs` until an app declares one; CotEditor and other editors do. On a Mac without such an app, Xcode ignores the click. [Debugging Rust in Xcode](debugging.md#problems-and-fixes) has the fix.

The check is only in Xcode's interface. LLDB does not care about file types, so `breakpoint set -f lib.rs -l 26` always works.
