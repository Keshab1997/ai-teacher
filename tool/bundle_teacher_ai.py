#!/usr/bin/env python3
"""bundle_teacher_ai.py - flatten teacher-ai into the single body we deploy.

Supabase's connector cannot ship a multi-file function, so the live `teacher-ai`
body is one file: grounding.ts, then handler.ts, then index.ts, concatenated in
that order with the module seams removed.

  * grounding.ts and handler.ts: a leading `export ` is stripped from
    `function` / `const` / `interface` / `type` / `class` / `async function`
    declarations, so their symbols simply become file-scope declarations.
  * handler.ts and index.ts: every import statement that points at a sibling
    module (`./….ts`) is dropped — those symbols are already inlined above.
    Code imports (`npm:…`) are kept verbatim, including multi-line statements.

Deterministic, no arguments, no network:

    python3 tool/bundle_teacher_ai.py && deno check build/teacher-ai-bundle.ts

Writes build/teacher-ai-bundle.ts (git-ignored; regenerated on every deploy) and
prints its path and byte length.
"""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "supabase" / "functions" / "teacher-ai"
OUT = ROOT / "build" / "teacher-ai-bundle.ts"

# The order the deployed body expects: helpers first, wiring last.
SOURCES = ("grounding.ts", "handler.ts", "index.ts")

EXPORT_PREFIX = re.compile(
    r"^export\s+(?=(?:async\s+)?(?:function|const|let|var|interface|type|class)\b)"
)


def strip_export(source: str) -> str:
    """Turn `export function f()` into `function f()`."""
    lines = []
    for line in source.splitlines():
        lines.append(EXPORT_PREFIX.sub("", line, count=1))
    return "\n".join(lines)


def is_relative_import(specifier: str) -> bool:
    return specifier.startswith(".") or specifier.startswith("/")


def drop_relative_imports(source: str) -> tuple[str, list[str]]:
    """Remove import statements whose specifier is a sibling module.

    Handles the multi-line `import {\\n a,\\n b,\\n} from './x.ts';` shape: a
    statement is buffered until its terminating line, then kept (npm:/jsr:) or
    dropped (./) as a unit.
    """
    out: list[str] = []
    dropped: list[str] = []
    buffer: list[str] = []
    in_import = False

    for line in source.splitlines():
        stripped = line.strip()
        if not in_import:
            if stripped.startswith("import ") or stripped.startswith("import{"):
                buffer = [line]
                in_import = not stripped.endswith(";")
                if not in_import:
                    out, dropped = _settle(buffer, out, dropped)
                    buffer = []
                continue
            out.append(line)
            continue

        buffer.append(line)
        if stripped.endswith(";"):
            in_import = False
            out, dropped = _settle(buffer, out, dropped)
            buffer = []

    if buffer:  # an unterminated import at EOF: keep it, nothing to decide
        out.extend(buffer)
    return "\n".join(out), dropped


def _settle(buffer: list[str], out: list[str], dropped: list[str]) -> tuple[list[str], list[str]]:
    statement = "\n".join(buffer)
    specifier = re.search(r"""from\s+['"]([^'"]+)['"]""", statement)
    if specifier and is_relative_import(specifier.group(1)):
        dropped.append(specifier.group(1))
        return out, dropped
    out.extend(buffer)
    return out, dropped


def build() -> str:
    chunks: list[str] = []
    missing = [name for name in SOURCES if not (SRC / name).is_file()]
    if missing:
        raise SystemExit(f"bundle_teacher_ai: missing source file(s): {', '.join(missing)}")

    for name in SOURCES:
        source = (SRC / name).read_text(encoding="utf-8").rstrip()
        if name != "index.ts":
            source = strip_export(source)
        source, _ = drop_relative_imports(source)
        chunks.append(source)
    return "\n\n".join(chunks).rstrip() + "\n"


def main() -> int:
    bundle = build()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(bundle, encoding="utf-8")
    size = len(bundle.encode("utf-8"))
    print(f"{OUT.relative_to(ROOT)}  ({size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
