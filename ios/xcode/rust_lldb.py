"""Makes `po` print Rust values the way Rust's {:#?} does, and fixes two bugs in Rust's formatters.

Loaded by ios/Generated/lldbinit, after Rust's own formatters.

LLDB cannot run Rust code, so `po` takes variables and paths (`words[0]`, `self.min_word_length`),
not method calls. Outside Rust frames it is LLDB's own `po`.
"""

import re

import lldb
import lldb_lookup  # Rust's formatters
from lldb_providers import ClangEncodedEnumProvider

MAX_ITEMS = 100
MAX_DEPTH = 8  # Rc cycles would never end


rust_is_udt = lldb_lookup.is_udt


def is_udt(type, _dict):
    """Replaces Rust's check, which also claims Swift types and shows them as {}."""
    return not type.GetTypeFlags() & lldb.eTypeIsSwift and rust_is_udt(type, _dict)


def is_tuple(type, _dict):
    return not type.GetTypeFlags() & lldb.eTypeIsSwift and re.fullmatch(r"\(.*\)", type.GetName() or "") is not None


def variant_index(self, all_variants):
    """Replaces Rust's lookup, which shows None as Some(garbage) for types such as Option<String>.

    LLDB names each variant `$variant$<tag>`, but before LLVM 23 it kept only the low 32 bits of the
    tag. String and Vec store tags as a capacity with the high bit set, which no real capacity has.
    """
    variants = [all_variants.GetChildAtIndex(i) for i in range(all_variants.GetNumChildren())]
    default = next((i for i, v in enumerate(variants) if v.GetName() == "$variant$"), 0)
    for i, variant in enumerate(variants):
        tag = variant.GetChildMemberWithName(self.DISCRIMINANT_MEMBER_NAME)
        value = tag.GetValueAsUnsigned()
        names = (f"$variant${value}", f"$variant${value & 0xFFFFFFFF}")
        if tag.IsValid() and variant.GetName() in names:
            if value >> 63 or not is_capacity(variants[default], tag.GetLoadAddress()):
                return i
    return default


def is_capacity(value, address):
    """Whether the bytes at address are a String or Vec capacity inside value."""
    if "UsizeNoHighBit" in (value.GetType().GetName() or ""):
        return value.GetLoadAddress() == address
    if value.GetType().IsPointerType():
        return False
    value = value.GetNonSyntheticValue()
    return any(is_capacity(value.GetChildAtIndex(i), address) for i in range(value.GetNumChildren()))


def describe(value, depth=0):
    if not value.GetError().Success():
        return f"<{value.GetError().GetCString()}>"
    if value.GetType().IsPointerType() and value.GetValueAsUnsigned() and not value.GetSummary():
        return describe(value.Dereference(), depth)

    kind = value.GetType().GetCanonicalType().GetUnqualifiedType().GetName() or ""
    summary = value.GetSummary() or ""
    if summary.startswith('"'):
        return summary
    if value.GetValue() is not None and not value.GetNumChildren():
        text = value.GetValue()
        return repr(chr(value.GetValueAsUnsigned())) if text.startswith("U+") else text
    if depth == MAX_DEPTH:
        return "..."

    count = value.GetNumChildren()
    children = [value.GetChildAtIndex(i) for i in range(min(count, MAX_ITEMS))]
    items = [describe(child, depth + 1) for child in children]
    is_list = all(re.fullmatch(r"\[\d+\]", child.GetName() or "") for child in children)
    is_tuple = all(re.fullmatch(r"_*\d+", child.GetName() or "") for child in children)
    if not is_list and not is_tuple:
        items = [f"{child.GetName()}: {item}" for child, item in zip(children, items)]
    if count > MAX_ITEMS:
        items.append(f"... {count - MAX_ITEMS} more")

    # Enum summaries start with the variant name; other types use the type name without its path.
    variant = re.match(r"[A-Z]\w*", summary)
    name = variant.group() if variant else re.sub(r"<.*| \*.*", "", kind).split("::")[-1]
    if not count:
        return "[]" if summary.startswith("size=") else name
    if is_list:
        return block("[", items, "]")
    if is_tuple:
        return block(("" if name.startswith("(") else name) + "(", items, ")")
    return block(name + " {", items, "}")


def block(start, items, end):
    line = ", ".join(items)
    if len(start + line) <= 80 and "\n" not in line:
        space = " " if start.endswith("{") else ""
        return f"{start}{space}{line}{space}{end}"
    body = "".join(f"{item},\n" for item in items)
    return start + "\n" + re.sub(r"(?m)^(?=.)", "    ", body) + end


def find(frame, path):
    """The value at a path such as `self.items[0].name`, or None. Follows references like Rust does."""
    if not re.fullmatch(r"\w+((\.|->)\w+|\[\d+\])*", path):
        return None
    first, *rest = re.findall(r"\w+|\[\d+\]", path)
    value = frame.FindVariable(first)
    for name in rest:
        child = value.GetChildMemberWithName(name)
        if not child.IsValid() and value.GetType().IsPointerType():
            child = value.Dereference().GetChildMemberWithName(name)
        value = child
    return value if value.IsValid() and value.GetError().Success() else None


def po(debugger, command, context, result, _dict):
    frame = context.GetFrame()
    if frame.IsValid() and frame.GetCompileUnit().GetLanguage() == lldb.eLanguageTypeRust:
        value = find(frame, command.strip())
        if value:
            result.AppendMessage(describe(value))
            return
    # context, not the debugger's selection, says which frame the command is for
    debugger.GetCommandInterpreter().HandleCommand(f"dwim-print -O -- {command}", context, result)


def __lldb_init_module(debugger, _dict):
    ClangEncodedEnumProvider._getCurrentVariantIndex = variant_index
    lldb_lookup.is_udt = is_udt
    # Rust matches tuples by name, which Swift tuples and closures share.
    swift_too = lldb.SBTypeNameSpecifier(r"^\(.*\)$", True)
    rust_only = lldb.SBTypeNameSpecifier(f"{__name__}.is_tuple", lldb.eFormatterMatchCallback)
    summary = lldb_lookup.RUST_CATEGORY.GetSummaryForType(swift_too)
    synthetic = lldb_lookup.RUST_CATEGORY.GetSyntheticForType(swift_too)
    if summary.IsValid() and synthetic.IsValid():  # already moved when this file is reloaded
        lldb_lookup.RUST_CATEGORY.AddTypeSummary(rust_only, summary)
        lldb_lookup.RUST_CATEGORY.AddTypeSynthetic(rust_only, synthetic)
        lldb_lookup.RUST_CATEGORY.DeleteTypeSummary(swift_too)
        lldb_lookup.RUST_CATEGORY.DeleteTypeSynthetic(swift_too)
    debugger.HandleCommand("command unalias po")
    debugger.HandleCommand(f"command script add -f {__name__}.po po")
