#!/bin/sh
# Checks `po` on a Rust program, and that Swift values look the same with and without our scripts.
# Run: sh ios/xcode/test_po.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/t.rs" <<'RS'
use std::{collections::HashMap, rc::Rc};
struct User { name: String, tags: Vec<&'static str>, boss: Option<Rc<User>> }
enum Event { Login { id: u32 }, Rename(String, u8), Quit }
fn main() {
    let unit = 5;
    let boss = Rc::new(User { name: "Ann".into(), tags: vec![], boss: None });
    let user = User { name: "Bob \"B\"".into(), tags: vec!["a", "b"], boss: Some(boss.clone()) };
    let by_ref = &user;
    let events = [Event::Login { id: 7 }, Event::Rename("xy".into(), 2), Event::Quit];
    let none: Option<String> = None;
    let empty = Some(String::new());
    let vecs = [None, Some(vec![1u8]), Some(vec![])];
    let nested = [None, Some(None), Some(Some(String::from("s")))];
    let refs = [None, Some(&unit)];
    let results: [Result<String, u8>; 2] = [Ok("ok".into()), Err(9)];
    let map = HashMap::from([(1, "one")]);
    let pair = (1.5, true, 'c');
    let numbers: Vec<i32> = (0..3).collect();
    let unit_len = numbers.len();
    println!("{unit_len}"); // break here
    drop((by_ref.name.len(), events, none, empty, vecs, nested, refs, results, map, pair, boss));
}
RS
rustc -g -A warnings -o "$tmp/t" "$tmp/t.rs"
cat > "$tmp/commands" <<LLDB
command script import "$(rustc --print sysroot)/lib/rustlib/etc/lldb_lookup.py"
command script import "$here/rust_lldb.py"
breakpoint set -f t.rs -l $(grep -n 'break here' "$tmp/t.rs" | cut -d: -f1)
run
po user
po by_ref.name
po user.tags[1]
po by_ref.boss
po events
po none
po empty
po vecs
po nested
po refs
po results
po map
po pair
po numbers
po numbers[2]
po unit_len
kill
LLDB
xcrun lldb --no-lldbinit -b "$tmp/t" -s "$tmp/commands" 2>&1 | sed -n '/^(lldb) po/,/^(lldb) kill/p' > "$tmp/actual"
diff - "$tmp/actual" <<'EXPECTED'
(lldb) po user
User {
    name: "Bob "B"",
    tags: ["a", "b"],
    boss: Some(Rc { value: User { name: "Ann", tags: [], boss: None } }),
}
(lldb) po by_ref.name
"Bob "B""
(lldb) po user.tags[1]
"b"
(lldb) po by_ref.boss
Some(Rc { value: User { name: "Ann", tags: [], boss: None } })
(lldb) po events
[Login { id: 7 }, Rename("xy", 2), Quit]
(lldb) po none
None
(lldb) po empty
Some("")
(lldb) po vecs
[None, Some([1]), Some([])]
(lldb) po nested
[None, Some(None), Some(Some("s"))]
(lldb) po refs
[None, Some(5)]
(lldb) po results
[Ok("ok"), Err(9)]
(lldb) po map
[(1, "one")]
(lldb) po pair
(1.5, true, 'c')
(lldb) po numbers
[0, 1, 2]
(lldb) po numbers[2]
2
(lldb) po unit_len
3
(lldb) kill
EXPECTED

cat > "$tmp/s.swift" <<'SWIFT'
struct User { var name = "Ann"; var tags = ["a", "b"]; var boss: String? = nil }
enum Event { case login(id: Int), quit }
func check(text: String, pair: (Int, String), closure: (Int) -> String) {
    let user = User()
    let events = [Event.login(id: 7), .quit]
    let ages = ["Ann": 30]
    print(user, events, ages, pair, closure(1)) // break here
}
check(text: "hi", pair: (1, "one"), closure: { "\($0)" })
SWIFT
xcrun swiftc -g -Onone -module-name s -o "$tmp/s" "$tmp/s.swift"
swift_values() {
    xcrun lldb --no-lldbinit -b "$tmp/s" "$@" -o 'settings set target.disable-aslr true' \
        -o "breakpoint set -f s.swift -l $(grep -n 'break here' "$tmp/s.swift" | cut -d: -f1)" -o run \
        -o 'v text pair user events ages' -o 'p user' -o 'po user' -o 'v closure' -o 'bt 1' -o kill 2>&1 |
        sed -n '/^(lldb) v text/,/^(lldb) kill/p'
}
swift_values > "$tmp/plain"
grep -q 'name = "Ann"' "$tmp/plain" # the program ran and stopped
swift_values -o "command script import $(rustc --print sysroot)/lib/rustlib/etc/lldb_lookup.py" \
    -o "command script import $here/rust_lldb.py" | diff "$tmp/plain" -
echo ok
