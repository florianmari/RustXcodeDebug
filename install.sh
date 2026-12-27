#!/bin/sh
# Installs RustXcodeDebug for Xcode on macOS:
#   - Debugger script (rust_lldb.py) and generated lldbinit
#   - Wires lldbinit into ~/.lldbinit (or ~/.lldbinit-Xcode if present)
#   - Rust syntax coloring specification (Rust.xclangspec)
#   - Optionally marks .rs files in an .xcodeproj for syntax coloring
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh
#   sh install.sh [options]
set -eu

REPO_RAW_BASE="https://raw.githubusercontent.com/florianmari/RustXcodeDebug/${RUST_XCODE_DEBUG_REF:-main}/ios/xcode"
INSTALL_DIR="$HOME/Library/Developer/Xcode/RustXcodeDebug"
SPECS_DIR="$HOME/Library/Developer/Xcode/Specifications"
MARKER_START="# >>> RustXcodeDebug >>>"
MARKER_END="# <<< RustXcodeDebug <<<"

usage() {
    cat <<'EOF'
Install RustXcodeDebug for Xcode on macOS.

Usage:
  sh install.sh [options]
  curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh
  curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh -s -- [options]

Options:
  --project PATH   Mark .rs files in PATH (an .xcodeproj or project.pbxproj)
                   for Rust syntax coloring. May be passed multiple times.
  --no-lldbinit    Do not modify ~/.lldbinit; print the lldbinit path for your
                   Xcode scheme instead.
  --no-colors      Skip installing Rust.xclangspec.
  --uninstall      Remove installed files and the ~/.lldbinit entry (and unmark
                   any --project passed).
  -h, --help       Show this help.
EOF
}

die() {
    printf 'error: %s\n' "$1" >&2
    exit 1
}

strip_lldbinit_block() {
    awk -v start="$MARKER_START" -v end="$MARKER_END" '
        $0 == start { skip = 1; next }
        $0 == end { skip = 0; next }
        !skip { print }
    ' "$1"
}

resolve_pbxproj() {
    p=$1
    if [ -d "$p" ] && [ -f "$p/project.pbxproj" ]; then
        printf '%s\n' "$p/project.pbxproj"
    elif [ -f "$p" ]; then
        printf '%s\n' "$p"
    else
        die "Xcode project not found: $p"
    fi
}

mark_project() {
    pbxproj=$(resolve_pbxproj "$1")
    if ! grep -q '\.rs \*/ = ' "$pbxproj"; then
        printf 'Note: no .rs file references found in %s (add .rs files in Xcode first, then re-run --project)\n' "$pbxproj"
        return
    fi
    sed -E '/\.rs \*\/ = /{/xcLanguageSpecificationIdentifier/!s/ };$/ xcLanguageSpecificationIdentifier = xcode.lang.tightbeam; };/;}' "$pbxproj" > "$tmp/pbxproj"
    if cmp -s "$pbxproj" "$tmp/pbxproj"; then
        printf 'Already marked .rs files in %s\n' "$pbxproj"
    else
        cp "$tmp/pbxproj" "$pbxproj"
        printf 'Marked .rs files in %s\n' "$pbxproj"
    fi
}

unmark_project() {
    pbxproj=$(resolve_pbxproj "$1")
    sed -E '/\.rs \*\/ = /s/ xcLanguageSpecificationIdentifier = xcode\.lang\.tightbeam;//' "$pbxproj" > "$tmp/pbxproj"
    if ! cmp -s "$pbxproj" "$tmp/pbxproj"; then
        cp "$tmp/pbxproj" "$pbxproj"
        printf 'Unmarked .rs files in %s\n' "$pbxproj"
        removed=1
    fi
}

detect_local_xcode_dir() {
    case "$0" in
        */*)
            dir=$(cd "$(dirname "$0")" 2>/dev/null && pwd) || dir=""
            if [ -n "$dir" ] && [ -f "$dir/ios/xcode/rust_lldb.py" ] && [ -f "$dir/ios/xcode/Rust.xclangspec" ]; then
                printf '%s\n' "$dir/ios/xcode"
                return
            fi
            ;;
        *)
            if [ -f "./ios/xcode/rust_lldb.py" ] && [ -f "./ios/xcode/Rust.xclangspec" ]; then
                printf '%s\n' "$PWD/ios/xcode"
                return
            fi
            ;;
    esac
    printf ''
}

fetch_file() {
    name=$1
    dest=$2
    if [ -n "$local_xcode_dir" ]; then
        cp "$local_xcode_dir/$name" "$dest"
    else
        command -v curl >/dev/null 2>&1 || die "curl is required to download $name"
        curl -fsSL "$REPO_RAW_BASE/$name" -o "$dest"
    fi
}

do_uninstall() {
    removed=0
    if [ -d "$INSTALL_DIR" ]; then
        rm -rf "$INSTALL_DIR"
        printf 'Removed %s\n' "$INSTALL_DIR"
        removed=1
    fi
    if [ -f "$SPECS_DIR/Rust.xclangspec" ]; then
        rm -f "$SPECS_DIR/Rust.xclangspec"
        printf 'Removed %s\n' "$SPECS_DIR/Rust.xclangspec"
        removed=1
    fi
    for f in "$HOME/.lldbinit" "$HOME/.lldbinit-Xcode"; do
        if [ -f "$f" ] && grep -Fxq "$MARKER_START" "$f"; then
            strip_lldbinit_block "$f" > "$tmp/lldbinit.clean"
            if [ -s "$tmp/lldbinit.clean" ]; then
                cp "$tmp/lldbinit.clean" "$f"
                printf 'Removed RustXcodeDebug from %s\n' "$f"
            else
                rm -f "$f"
                printf 'Removed %s\n' "$f"
            fi
            removed=1
        fi
    done
    if [ -s "$tmp/projects.list" ]; then
        while IFS= read -r proj; do
            unmark_project "$proj"
        done < "$tmp/projects.list"
    fi
    if [ "$removed" -eq 0 ]; then
        printf 'Nothing to uninstall.\n'
    else
        printf 'Done. Restart Xcode if it is open.\n'
    fi
}

main() {
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    : > "$tmp/projects.list"

    edit_lldbinit=1
    install_colors=1
    uninstall=0

    while [ $# -gt 0 ]; do
        case "$1" in
            --project)
                [ $# -ge 2 ] || die "--project requires a path"
                printf '%s\n' "$2" >> "$tmp/projects.list"
                shift 2
                ;;
            --project=*)
                proj_val=${1#--project=}
                [ -n "$proj_val" ] || die "--project requires a path"
                printf '%s\n' "$proj_val" >> "$tmp/projects.list"
                shift
                ;;
            --no-lldbinit)
                edit_lldbinit=0
                shift
                ;;
            --no-colors)
                install_colors=0
                shift
                ;;
            --uninstall)
                uninstall=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                printf 'error: unknown option: %s\n\n' "$1" >&2
                usage >&2
                exit 1
                ;;
        esac
    done

    if [ "$uninstall" -eq 1 ]; then
        if [ -s "$tmp/projects.list" ]; then
            while IFS= read -r proj; do
                resolve_pbxproj "$proj" >/dev/null
            done < "$tmp/projects.list"
        fi
        do_uninstall
        exit 0
    fi

    if [ "$(uname -s)" != "Darwin" ]; then
        die "RustXcodeDebug is for macOS and Xcode."
    fi

    if [ "$install_colors" -eq 0 ] && [ -s "$tmp/projects.list" ]; then
        die "--project cannot be combined with --no-colors"
    fi

    if [ -s "$tmp/projects.list" ]; then
        while IFS= read -r proj; do
            resolve_pbxproj "$proj" >/dev/null
        done < "$tmp/projects.list"
    fi

    export PATH="$HOME/.cargo/bin:$PATH"
    command -v rustc >/dev/null 2>&1 || die "rustc not found. Install Rust from https://rustup.rs and try again."

    sysroot=$(rustc --print sysroot)
    lldb_lookup="$sysroot/lib/rustlib/etc/lldb_lookup.py"
    [ -f "$lldb_lookup" ] || die "Rust LLDB scripts not found at $lldb_lookup"

    local_xcode_dir=$(detect_local_xcode_dir)

    fetch_file "rust_lldb.py" "$tmp/rust_lldb.py"
    if [ "$install_colors" -eq 1 ]; then
        fetch_file "Rust.xclangspec" "$tmp/Rust.xclangspec"
    fi

    mkdir -p "$INSTALL_DIR"
    cp "$tmp/rust_lldb.py" "$INSTALL_DIR/rust_lldb.py"
    cat > "$INSTALL_DIR/lldbinit" <<EOF
command script import "$lldb_lookup"
command script import "$INSTALL_DIR/rust_lldb.py"
EOF
    printf 'Installed debugger script to %s\n' "$INSTALL_DIR"

    if [ "$edit_lldbinit" -eq 1 ]; then
        if [ -f "$HOME/.lldbinit-Xcode" ]; then
            target_lldbinit="$HOME/.lldbinit-Xcode"
        else
            target_lldbinit="$HOME/.lldbinit"
        fi
        if [ -f "$target_lldbinit" ]; then
            strip_lldbinit_block "$target_lldbinit" > "$tmp/lldbinit.clean"
        else
            : > "$tmp/lldbinit.clean"
        fi
        cat >> "$tmp/lldbinit.clean" <<EOF
$MARKER_START
command source -s true "$INSTALL_DIR/lldbinit"
$MARKER_END
EOF
        cp "$tmp/lldbinit.clean" "$target_lldbinit"
        printf 'Added RustXcodeDebug to %s\n' "$target_lldbinit"
    fi

    if [ "$install_colors" -eq 1 ]; then
        mkdir -p "$SPECS_DIR"
        cp "$tmp/Rust.xclangspec" "$SPECS_DIR/Rust.xclangspec"
        printf 'Installed Rust colors to %s/Rust.xclangspec\n' "$SPECS_DIR"
    fi

    if [ -s "$tmp/projects.list" ]; then
        while IFS= read -r proj; do
            mark_project "$proj"
        done < "$tmp/projects.list"
    fi

    printf '\nNext steps:\n'
    if [ "$edit_lldbinit" -eq 0 ]; then
        printf '  - In Xcode: Product > Scheme > Edit Scheme > Run > Info > LLDB Init File:\n'
        printf '    %s/lldbinit\n' "$INSTALL_DIR"
    fi
    printf '  - Add your .rs files to your Xcode project as groups (not to any target).\n'
    if [ "$install_colors" -eq 1 ] && [ ! -s "$tmp/projects.list" ]; then
        printf '  - For Rust syntax colors, close your project, commit it, and mark its .rs files:\n'
        if [ -n "$local_xcode_dir" ]; then
            printf '    sh install.sh --project YourApp.xcodeproj\n'
        else
            printf '    curl -fsSL https://raw.githubusercontent.com/florianmari/RustXcodeDebug/main/install.sh | sh -s -- --project YourApp.xcodeproj\n'
        fi
    fi
    if [ "$install_colors" -eq 1 ]; then
        printf '  - Restart Xcode to load the Rust syntax colors.\n'
    fi
}

main "$@"
