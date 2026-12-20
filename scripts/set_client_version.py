#!/usr/bin/env python3
"""Set the Windows/Linux clients' version (Cargo.toml, Cargo.lock, MSI scripts) to argv[1]."""


import re
import sys
from pathlib import Path

v = sys.argv[1]
root = Path(__file__).resolve().parent.parent / "clients"
edits = {
    root / "Cargo.toml": [(r'(?m)^version = "[^"]+"', f'version = "{v}"', 1)],
    # only our own crates: name = "freefall-..." followed by its version line, never registry packages
    root / "Cargo.lock": [(r'(name = "freefall-[^"]+"\nversion = )"[^"]+"(?!\nsource)', rf'\1"{v}"', 0)],
    root / "windows/packaging/build-msi.ps1": [(r'(\[string\] \$Version = )"[^"]+"', rf'\1"{v}"', 1)],
    root / "windows/packaging/check-msi.ps1": [(r"Freefall-[0-9.]+-x64\.msi", f"Freefall-{v}-x64.msi", 0)],
}
for path, subs in edits.items():
    text = path.read_text(encoding="utf-8")
    for pattern, repl, count in subs:
        text, n = re.subn(pattern, repl, text, count=count)
        if not n:
            sys.exit(f"no version found in {path}")
    path.write_text(text, encoding="utf-8")
