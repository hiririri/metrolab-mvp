#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift package --disable-dependency-cache resolve

python3 - <<'PY'
from pathlib import Path
import stat

# GRDB 4.14 relies on an implicit declaration of strcmp on Apple platforms.
path = Path(".build/checkouts/GRDB.swift/GRDB/Core/StatementAuthorizer.swift")
source = path.read_bytes()
newline = b"\r\n" if b"\r\n" in source else b"\n"
original = newline.join([b"#if os(Linux)", b"import Glibc", b"#endif"])
patched = newline.join([
    b"#if os(Linux)", b"import Glibc",
    b"#elseif canImport(Darwin)", b"import Darwin", b"#endif",
])

if patched not in source:
    if source.count(original) != 1:
        raise SystemExit(f"Unexpected GRDB source in {path}")
    mode = stat.S_IMODE(path.stat().st_mode)
    path.chmod(mode | stat.S_IWUSR)
    try:
        path.write_bytes(source.replace(original, patched, 1))
    finally:
        path.chmod(mode)
PY
