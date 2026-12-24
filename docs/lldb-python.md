# Inside the debugger: LLDB, Python and Rust values

What happens between typing `po words` and seeing `["Hello", "brave"]`. The outputs below come from this project with Rust 1.100.1, Xcode 27.1 (`lldb-2103.0.34.103`) and Python 3.9.6, the version built into Xcode's LLDB.

## The layers

```
po words
  │
  ▼
rust_lldb.py: po()          our command: finds the value, prints it like {:#?}
  │  SBValue (LLDB's Python API)
  ▼
lldb_providers.py           Rust's formatters: turn a raw struct into "4 strings"
  │  SBValue, without formatting
  ▼
LLDB type system            builds C++-like types from the debug info
  │
  ├── DWARF                 where each variable is, and the shape of its type
  └── process memory        the actual bytes, read from the simulator or iPhone
```

All the Python runs on the Mac, inside the debugger. Nothing is added to the app, and the phone only answers requests to read memory and registers.

## Loading the scripts

The Xcode scheme names `ios/Generated/lldbinit` as its LLDB init file. The build script writes it with two lines:

```
command script import "<rust toolchain>/lib/rustlib/etc/lldb_lookup.py"
command script import "<project>/ios/xcode/rust_lldb.py"
```

`command script import` loads a Python file and calls its `__lldb_init_module(debugger, dict)`. That function is where each script registers itself.

The order matters: `rust_lldb.py` imports `lldb_lookup` and `lldb_providers`, and that only works because LLDB added their folder to Python's path when it loaded the first file. The path comes from `rustc --print sysroot`, so the formatters always match your compiler, and with it the memory layout of `String` or `Vec`.

## Step 1: from a name to bytes

LLDB has no Rust support of its own, but it reads DWARF, the debug format that `rustc` writes. For a variable, DWARF gives a location and a type:

```
DW_TAG_variable
  DW_AT_name       ("words")
  DW_AT_location   (DW_OP_breg31 WSP+176)
  DW_AT_type       ("alloc::vec::Vec<alloc::string::String, alloc::alloc::Global>")
```

The location reads "stack pointer + 176". Debug builds keep every variable in memory like this, which is why they are always readable. Optimized code moves values between registers or removes them.

At that address, LLDB rebuilds the type as if it were a C++ struct:

```
words                      @+0   24 bytes
  buf.inner.cap.__0        @+0   2                    capacity
  buf.inner.ptr…pointer    @+8   0x00000001006c5790   heap buffer
  len                      @+16  2
```

Correct, but useless to read: the strings are behind the pointer, and LLDB does not know that `len` says how many there are.

## Step 2: Rust's formatters

`lldb_lookup.py` creates a type category named `Rust` and registers two kinds of formatter in it:

| Kind | Role | For `Vec` |
|---|---|---|
| **Summary**, a function | Returns the one-line text | `size=2` |
| **Synthetic**, a class | Replaces the children with useful ones | `[0]`, `[1]` |

LLDB picks one by matching the type name with a regex, such as `^(alloc::([a-z_]+::)+)Vec<.+>$`, or by calling a Python function that looks at the type, such as `is_gnu_enum`.

A synthetic class implements a small protocol. This is `Vec`'s, shortened:

```python
class StdVecSyntheticProvider:
    def update(self):                       # after each stop
        self.data_ptr = ...                 # buf.inner.ptr
        self.length = ...                   # len
        self.element_type = self.valobj.GetType().GetTemplateArgumentType(0)
        self.element_type_size = self.element_type.GetByteSize()

    def num_children(self):
        return self.length

    def get_child_at_index(self, index):    # pointer arithmetic, done by hand
        address = self.data_ptr.GetValueAsUnsigned() + index * self.element_type_size
        return self.data_ptr.CreateValueFromAddress(f"[{index}]", address, self.element_type)
```

Other types follow the same idea:

- **`String`**: the summary reads `len` bytes at the pointer with `process.ReadMemory` and decodes them as UTF-8.
- **`HashMap`**: reads the table's control bytes, one per slot. A slot is in use when the top bit is 0. Entries are stored backwards from the control bytes, so slot `i` is at `ctrl - (i + 1) * size`.
- **Enums**: described below, because this is where it goes wrong.

Every `SBValue` therefore has two views. `value.GetChildAtIndex(0)` gives the formatted child, here the first string. `value.GetNonSyntheticValue()` gives the raw struct.

## Step 3: our `po`

By default, `po` compiles and runs an expression. LLDB cannot compile Rust, so it tries another language, and the results are poor:

```
(lldb) po words.len()
error: called object type 'unsigned long' is not a function or function pointer
note: Expression evaluation in Rust not supported. Falling back to default language.
      Ran expression as 'Objective C++'.
```

`rust_lldb.py` replaces the command. It compiles nothing; it walks to a value that already exists and prints it.

**`po()`** is the command. It receives an execution context, which holds the selected frame. If the frame's compile unit is Rust (DWARF language 28), it looks up the path. In every other frame, or if the path is not found, it runs `dwim-print -O`, which is what the normal `po` does.

**`find()`** resolves paths such as `self.items[0].name`. A regex first checks that the text is a path, so anything else goes to the fallback. It then goes one name at a time with `GetChildMemberWithName`. That call uses the formatted children, which is why `[0]` works on a `Vec`. If a pointer has no such child, it tries the value behind it, like Rust's auto-dereference.

**`describe()`** prints a value recursively. It has no table of Rust types; it uses what the formatters already provide:

| It sees | It prints |
|---|---|
| A value LLDB cannot read | `<the error>` |
| A non-null pointer without a summary | The value it points to |
| A summary starting with `"` | That string |
| A value without children | The value; `U+0063` becomes `'c'` |
| Children named `[0]`, `[1]`… | `[a, b]` |
| Children named `0` or `__0`… | `Name(a, b)` or `(a, b)` |
| Other children | `Name { field: value }` |

For an enum, the name is the variant, taken from the start of the summary. For a struct, it is the type name without its path and generics.

**`block()`** keeps a value on one line up to 80 characters, then switches to one item per line. Two limits keep output finite: 100 items per level, and 8 levels, because an `Rc` cycle never ends.

## The enum bug

Rust's formatter showed `None` as `Some(<garbage>)`. The cause takes three steps.

**1. Rust hides the tag in unused values.** A capacity can never have its top bit set, so `Option<String>` needs no extra byte: impossible capacities mean "no string". This is a *niche*. DWARF describes it as a variant part:

```
Option<alloc::string::String>       24 bytes, the same as String
  discriminant: u64 at offset 0     the same 8 bytes as the capacity
    0xffffffffffffffff  → None
    (no value)          → Some      the default: any other number
```

**2. LLDB shortens the tag.** It turns the variants into fields named `$variant$<tag>`, and the default into `$variant$`. Up to LLVM 22 it stored the tag as a 32-bit number, so half of it is lost. Xcode's LLDB does the same:

```
none
  $variants$
    $variant$4294967295        should be 18446744073709551615
      $discr$ = 18446744073709551615
    $variant$                  Some
```

**3. Rust's formatter compares the two.** It looks for a field named `$variant$` + the full tag, finds none, and uses the default, `Some`. It then reads a `String` from bytes that are not one.

It can also fail the other way. Take this enum:

```rust
enum Event { Login { id: u32 }, Rename(String, u8), Quit }
```

`Quit` has the tag `0x8000000000000002`, which LLDB shortens to `2`. A `Rename` whose string has a capacity of 2 has a `2` in the same place:

| Value | First 8 bytes | Rust's formatter | Correct |
|---|---|---|---|
| `Login { id: 7 }` | `0x8000000000000000` | `Rename(<error>, 104)` | `Login` |
| `Rename("xy", 2)` | `0x0000000000000002` | `Quit` | `Rename` |
| `Quit` | `0x8000000000000002` | `Rename(<error>, 96)` | `Quit` |

### The fix

`variant_index()` replaces the formatter's lookup method. It accepts the full tag or its low 32 bits, then rules out the false match: if the top bit is clear and those bytes are the capacity of a `String` or `Vec` in the default variant, the value is a capacity and not a tag. `is_capacity()` finds this by searching the default variant for a field of type `UsizeNoHighBit` at the tag's address.

The replacement is one assignment on Rust's class:

```python
ClangEncodedEnumProvider._getCurrentVariantIndex = variant_index
```

Python looks methods up when they are called, so everything that uses the class gets the fix, including `v` and Xcode's variables panel.

LLVM 23 stores the full tag. Once Xcode's LLDB includes that change, `variant_index` and `is_capacity` can be deleted. Until then both forms work.

**Known limit:** the capacity check only covers types built on `UsizeNoHighBit`. Another type with a 64-bit niche could still show the wrong variant if its low 32 bits match a tag.

## The Swift bug

Rust's formatters also apply to Swift. LLDB can limit a category to one language, but a comment in `lldb_lookup.py` explains that this does not work for Rust yet. One check, `is_udt`, accepts any struct from any language, so Swift values lost their content:

```
(lldb) v text
(String) text = {}
```

LLDB sets a flag on Swift types, so `rust_lldb.py` replaces two checks:

- `is_udt` now refuses types with the `eTypeIsSwift` flag, then asks Rust's original.
- The tuple formatters matched any name in parentheses, including Swift tuples and closures. They now use `is_tuple`, which makes the same test on the flag.

C and Objective-C structs are not covered; `v` can still show them in Rust's compact style.

## Working on the script

The debugger reads `rust_lldb.py` from the project, so there is nothing to build. At a breakpoint, load your changes with:

```
command script import /path/to/ios/xcode/rust_lldb.py
```

LLDB prints two errors, about the `po` alias and the existing `po` command. They are harmless: the command keeps its name and uses the new code. LLDB can keep a value it has already formatted, so continue to the next stop if a result looks old.

Useful commands for exploring:

| Command | Shows |
|---|---|
| `v -R -T words` | The raw struct, without formatters |
| `v -L words` | The address of each part |
| `type summary list -w Rust` | Every summary and what it matches |
| `type synthetic list -w Rust` | Every synthetic class |
| `script print(lldb.frame.FindVariable("words").GetNumChildren())` | Any Python, on the current frame |

Then run the test:

```sh
sh ios/xcode/test_po.sh
```

It builds a small Rust program, stops in LLDB and compares `po` with the expected text, including the enums above. It then builds a Swift program and checks that LLDB's output is identical with and without the scripts. Run it after updating Rust or Xcode: `rust_lldb.py` relies on internal names in Rust's formatters, and either update can change them.
