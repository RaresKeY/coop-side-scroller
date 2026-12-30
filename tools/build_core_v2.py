#!/usr/bin/env python3
"""Explicit dependency-free build for Ember Core v2 (ec_v2_*)."""
import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--check", action="store_true")
args = parser.parse_args()

OUT = ROOT / "build/native"
WASM = ROOT / "build/wasm"
receipt = ROOT / "build/core-v2-build.json"

if not args.check:
    (ROOT / "build").mkdir(exist_ok=True)
try:
    build_lock = (ROOT / "build/core-v2-build.lock").open("r" if args.check else "a")
except FileNotFoundError:
    raise SystemExit("Portable core v2 missing or stale. Run: python3 tools/build_core_v2.py")
fcntl.flock(build_lock, fcntl.LOCK_SH if args.check else fcntl.LOCK_EX)


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


source_paths = sorted(
    [
        ROOT / "core/include/ember_core_v2.h",
        ROOT / "core/src/ember_core_v2.cpp",
        ROOT / "core/src/wasm_memory.cpp",
        ROOT / "core/tests/v2_tests.cpp",
        ROOT / "adapters/godot/native_extension_v2.cpp",
        ROOT / "tools/build_core_v2.py",
        ROOT / "vendored/dependencies.json",
        ROOT / "vendored/godot/gdextension_interface.h",
    ]
)


def source_state():
    return {str(p.relative_to(ROOT)): digest(p) for p in source_paths}


def compiler_state():
    result = {}
    for name in ["g++", "clang++", "wasm-ld"]:
        binary = shutil.which(name)
        if not binary:
            raise SystemExit(f"Missing build tool: {name}")
        path = Path(binary).resolve()
        stat = path.stat()
        result[name] = {"path": str(path), "size": stat.st_size, "mtime_ns": stat.st_mtime_ns}
    return result


def read_wasm_imports(wasm_path: Path):
    data = wasm_path.read_bytes()
    if data[:4] != b"\x00asm":
        raise SystemExit(f"Invalid Wasm magic in {wasm_path}")

    def read_uleb(pos):
        val = 0
        shift = 0
        while True:
            b = data[pos]
            pos += 1
            val |= (b & 0x7F) << shift
            if (b & 0x80) == 0:
                return val, pos
            shift += 7

    pos = 8
    imports = []
    while pos < len(data):
        sec_id = data[pos]
        pos += 1
        sec_size, pos = read_uleb(pos)
        end = pos + sec_size
        if sec_id == 2:  # Import section
            count, cur = read_uleb(pos)
            for _ in range(count):
                mlen, cur = read_uleb(cur)
                mod = data[cur : cur + mlen].decode("utf-8", errors="replace")
                cur += mlen
                nlen, cur = read_uleb(cur)
                name = data[cur : cur + nlen].decode("utf-8", errors="replace")
                cur += nlen
                kind = data[cur]
                cur += 1
                imports.append((mod, name, kind))
                if kind == 0:
                    _, cur = read_uleb(cur)
                elif kind == 1:
                    cur += 1
                    flags, cur = read_uleb(cur)
                    _, cur = read_uleb(cur)
                    if flags & 1:
                        _, cur = read_uleb(cur)
                elif kind == 2:
                    flags, cur = read_uleb(cur)
                    _, cur = read_uleb(cur)
                    if flags & 1:
                        _, cur = read_uleb(cur)
                elif kind == 3:
                    cur += 2
        pos = end
    return imports


outputs = [
    "build/native/libember_core_v2.so",
    "build/native/libember_godot_v2.so",
    "build/native/ember_v2.gdextension",
    "build/native/v2_tests",
    "build/wasm/ember_core_v2.wasm",
]

if args.check:
    try:
        data = json.loads(receipt.read_text())
        current = (
            data["sources"] == source_state()
            and data["compilers"] == compiler_state()
            and all((ROOT / p).is_file() and digest(ROOT / p) == data["outputs"][p] for p in outputs)
        )
    except (OSError, KeyError, ValueError):
        current = False
    if not current:
        raise SystemExit("Portable core v2 missing or stale. Run: python3 tools/build_core_v2.py")
    raise SystemExit(0)

OUT.mkdir(parents=True, exist_ok=True)
WASM.mkdir(exist_ok=True)
(ROOT / "build/.gdignore").touch()

header = ROOT / "vendored/godot/gdextension_interface.h"
lock = json.loads((ROOT / "vendored/dependencies.json").read_text())
if digest(header) != lock["godot_interface"]["sha256"]:
    raise SystemExit("Pinned Godot interface header hash mismatch")

flags = [
    "-std=c++17",
    "-O2",
    "-fno-exceptions",
    "-fno-rtti",
    "-fvisibility=hidden",
    "-Wall",
    "-Wextra",
    "-Werror",
    "-I",
    str(ROOT / "core/include"),
]


def run(command):
    subprocess.run(command, cwd=ROOT, check=True)


sources_before = source_state()
compilers = compiler_state()

with tempfile.TemporaryDirectory(prefix=".core-v2-build-", dir=ROOT / "build") as temporary:
    stage = Path(temporary)
    core_sources = ["core/src/ember_core_v2.cpp"]

    run(["g++", *flags, "-Wl,--as-needed", "-fPIC", "-shared", "-DEMBER_V2_BUILD", *core_sources, "-o", str(stage / "libember_core_v2.so")])
    run(
        [
            "g++",
            *flags,
            "-Wl,--as-needed",
            "-fPIC",
            "-shared",
            "-I",
            str(header.parent),
            "adapters/godot/native_extension_v2.cpp",
            "-L",
            str(stage),
            "-lember_core_v2",
            "-Wl,-rpath,$ORIGIN",
            "-o",
            str(stage / "libember_godot_v2.so"),
        ]
    )
    (stage / "ember_v2.gdextension").write_text(
        '[configuration]\nentry_symbol="ember_core_v2_extension_init"\ncompatibility_minimum="4.4"\nreloadable=false\n'
        '[libraries]\nlinux.x86_64="res://build/native/libember_godot_v2.so"\n'
    )
    run(
        [
            "g++",
            "-std=c++17",
            "-O2",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-I",
            str(ROOT / "core/include"),
            "-Wl,--as-needed",
            "core/tests/v2_tests.cpp",
            "-L",
            str(stage),
            "-lember_core_v2",
            "-Wl,-rpath,$ORIGIN",
            "-o",
            str(stage / "v2_tests"),
        ]
    )
    header_text = (ROOT / "core/include/ember_core_v2.h").read_text()
    exports = re.findall(r"EC2_API\s+[^;]+?\b(ec_v2_\w+)\s*\(", header_text)
    wasm_out = stage / "ember_core_v2.wasm"
    run(
        [
            "clang++",
            "--target=wasm32",
            *flags,
            "-ffreestanding",
            "-nostdlib",
            "-fno-builtin",
            *core_sources,
            "core/src/wasm_memory.cpp",
            "-Wl,--no-entry",
            "-Wl,--export-memory",
            "-Wl,--export=__heap_base",
            "-Wl,--initial-memory=2097152",
            "-Wl,--max-memory=2097152",
            *[f"-Wl,--export={name}" for name in exports],
            "-o",
            str(wasm_out),
        ]
    )
    imports = read_wasm_imports(wasm_out)
    if imports:
        raise SystemExit(f"Wasm module must have zero imports, found: {imports}")

    if source_state() != sources_before or compiler_state() != compilers:
        raise SystemExit("Sources or compilers changed during compilation; retry build")

    versions = {name: subprocess.check_output([name, "--version"], text=True).splitlines()[0] for name in compilers}
    data = {
        "schema": 1,
        "sources": sources_before,
        "compilers": compilers,
        "versions": versions,
        "wasm_imports": 0,
        "exports": exports,
        "outputs": {path: digest(stage / Path(path).name) for path in outputs},
    }
    staged_receipt = stage / "core-v2-build.json"
    staged_receipt.write_text(json.dumps(data, indent=2) + "\n")
    for path in outputs:
        os.replace(stage / Path(path).name, ROOT / path)
    os.replace(staged_receipt, receipt)

print(f"Built ec_v2 native C ABI, Godot bridge, v2_tests, and zero-import 2 MiB wasm32 ({len(exports)} exports).")
