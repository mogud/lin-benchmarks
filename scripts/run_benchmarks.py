#!/usr/bin/env python3
"""Cross-platform benchmark runner for lin-benchmarks (Lin, Cangjie, cjcj, Go, Rust, C# NativeAOT).

Discovers installed toolchains automatically via CLI flags, environment variables,
or PATH (zero hardcoded local paths), builds each benchmark with documented release
flags into a temporary build directory (leaving source trees clean of bin/obj/target),
verifies exit code == 0 and anti-DCE checksums, measures elapsed time and peak RSS
across interleaved rounds, and emits a Markdown summary table plus JSON details.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
IS_WINDOWS = os.name == "nt"
IS_MACOS = sys.platform == "darwin"
EXE_SUFFIX = ".exe" if IS_WINDOWS else ""

CORE_BENCHMARKS = [
    "fib",
    "sieve",
    "matmul",
    "binary_trees",
    "gc_churn",
    "gc_graph",
    "file_io",
    "tcp_echo",
    "fannkuch",
    "nbody",
    "chan_ring",
    "sched_contention",
    "map_str",
    "json",
    "crypto",
]

NOGC_BENCHMARKS = {
    "fib": "fib_nogc",
    "sieve": "sieve_nogc",
    "matmul": "matmul_nogc",
    "binary_trees": "binary_trees_nogc",
    "fannkuch": "fannkuch_nogc",
    "nbody": "nbody_nogc",
    "chan_ring": "chan_ring_nogc",
}

RUST_CARGO_BENCHMARKS = {"json", "crypto"}

ALL_LANGS = ["lin", "lin_nogc", "cangjie", "cjcj", "go", "rust", "csharp_aot"]

TOLERATE_FAILURE_LANGS = {"cjcj"}

RUN_TIMEOUT_SECONDS = 180

ANSI_ESCAPE_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


if IS_WINDOWS:
    class _ProcessMemoryCounters(ctypes.Structure):
        _fields_ = [
            ("cb", ctypes.c_uint32),
            ("PageFaultCount", ctypes.c_uint32),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    _psapi = ctypes.WinDLL("psapi")
    _psapi.GetProcessMemoryInfo.argtypes = [
        ctypes.c_void_p,
        ctypes.POINTER(_ProcessMemoryCounters),
        ctypes.c_uint32,
    ]
    _psapi.GetProcessMemoryInfo.restype = ctypes.c_int


def _which_candidate(explicit: str | None, env_var: str | None, exe_name: str) -> Path | None:
    if explicit:
        p = Path(os.path.abspath(os.path.expanduser(explicit)))
        if p.is_file():
            return p
        if p.is_dir():
            cand = p / "bin" / f"{exe_name}{EXE_SUFFIX}"
            if cand.is_file():
                return cand
        found = shutil.which(explicit)
        return Path(os.path.abspath(found)) if found else None
    if env_var:
        val = os.environ.get(env_var, "").strip()
        if val:
            p = Path(os.path.abspath(os.path.expanduser(val)))
            if p.is_file():
                return p
            cand = p / "bin" / f"{exe_name}{EXE_SUFFIX}"
            if cand.is_file():
                return cand
    found = shutil.which(exe_name)
    return Path(os.path.abspath(found)) if found else None


def _which_cjcj(explicit: str | None) -> Path | None:
    """Discover optional cjcj compiler via --cjcj, $CJCJ_HOME, or `cjcj` on PATH.

    Never falls back to `cjc` on PATH so it cannot collide with standard Cangjie.
    """
    candidates: list[str] = []
    if explicit:
        candidates.append(explicit)
    else:
        env_val = os.environ.get("CJCJ_HOME", "").strip()
        if env_val:
            candidates.append(env_val)

    for raw in candidates:
        p = Path(os.path.abspath(os.path.expanduser(raw)))
        if p.is_file():
            return p
        if p.is_dir():
            for exe_name in ("cjcj", "cjc"):
                cand = p / "bin" / f"{exe_name}{EXE_SUFFIX}"
                if cand.is_file():
                    return cand
        found = shutil.which(raw)
        if found:
            return Path(os.path.abspath(found))

    if not explicit and not os.environ.get("CJCJ_HOME", "").strip():
        found = shutil.which("cjcj")
        if found:
            return Path(os.path.abspath(found))
    return None


def _run_stdout(cmd: list[str], env: dict[str, str] | None = None) -> str:
    try:
        cp = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
            timeout=15,
        )
        return cp.stdout
    except Exception:
        return ""


def _run_version(cmd: list[str], env: dict[str, str] | None = None) -> str:
    out = _run_stdout(cmd, env=env)
    lines = [ln.strip() for ln in out.splitlines() if ln.strip()]
    return lines[0] if lines else "unknown"


def _is_under_dir(entry: str, root: Path) -> bool:
    if not entry:
        return False
    try:
        ep = Path(os.path.abspath(os.path.expanduser(entry))).resolve()
        rp = root.resolve()
        return ep == rp or rp in ep.parents
    except Exception:
        return False


def _filter_path_list(raw: str, exclude_roots: list[Path]) -> list[str]:
    items = [x for x in raw.split(os.pathsep) if x]
    if not exclude_roots:
        return items
    return [x for x in items if not any(_is_under_dir(x, r) for r in exclude_roots)]


def _resolve_cj_home(cjc_path: Path, home_env_var: str) -> Path:
    derived_home = cjc_path.resolve().parent.parent
    env_home_raw = os.environ.get(home_env_var, "").strip()
    if (derived_home / "runtime").is_dir() or (derived_home / "bin").is_dir():
        return derived_home
    if env_home_raw:
        return Path(env_home_raw).expanduser().resolve()
    return derived_home


def _cangjie_env(
    cjc_path: Path,
    home_env_var: str = "CANGJIE_HOME",
    other_home_env_vars: tuple[str, ...] = ("CJCJ_HOME",),
    exclude_homes: list[Path] | None = None,
) -> dict[str, str]:
    env = os.environ.copy()
    cj_home = _resolve_cj_home(cjc_path, home_env_var)

    if cj_home.is_dir():
        env["CANGJIE_HOME"] = str(cj_home)

    exclude_roots: list[Path] = []
    for raw_root in (exclude_homes or []):
        rp = raw_root.resolve()
        if rp.is_dir() and rp != cj_home and rp not in exclude_roots:
            exclude_roots.append(rp)
    for other_var in other_home_env_vars:
        other_raw = os.environ.get(other_var, "").strip()
        if not other_raw:
            continue
        other_p = Path(os.path.abspath(os.path.expanduser(other_raw))).resolve()
        if other_p.is_file():
            other_p = other_p.parent.parent
        if other_p.is_dir() and other_p != cj_home and other_p not in exclude_roots:
            exclude_roots.append(other_p)

    lib_dirs: list[str] = []
    for sub in ("runtime/lib", "lib"):
        sub_root = cj_home / sub
        if sub_root.is_dir():
            for child in sorted(sub_root.iterdir()):
                if child.is_dir():
                    lib_dirs.append(str(child))
    for extra in (
        cj_home / "bin",
        cj_home / "tools" / "bin",
        cj_home / "tools" / "lib",
        cj_home / "third_party" / "llvm" / "bin",
    ):
        if extra.is_dir():
            lib_dirs.append(str(extra))
    if lib_dirs:
        if IS_WINDOWS:
            existing = _filter_path_list(env.get("PATH", ""), exclude_roots)
            env["PATH"] = os.pathsep.join(lib_dirs + existing)
        elif IS_MACOS:
            existing_path = _filter_path_list(env.get("PATH", ""), exclude_roots)
            env["PATH"] = os.pathsep.join([str(cj_home / "bin")] + existing_path)
            existing_lib = _filter_path_list(env.get("DYLD_LIBRARY_PATH", ""), exclude_roots)
            env["DYLD_LIBRARY_PATH"] = os.pathsep.join(lib_dirs + existing_lib)
        else:
            existing_path = _filter_path_list(env.get("PATH", ""), exclude_roots)
            env["PATH"] = os.pathsep.join([str(cj_home / "bin")] + existing_path)
            existing_lib = _filter_path_list(env.get("LD_LIBRARY_PATH", ""), exclude_roots)
            env["LD_LIBRARY_PATH"] = os.pathsep.join(lib_dirs + existing_lib)
    return env


def _probe_cjcj_flags(cjcj_path: Path, env: dict[str, str]) -> list[str]:
    """Probe the strongest optimization flag combination supported by this cjcj build."""
    candidates: list[list[str]] = [
        ["-O2", "--experimental", "--target-cpu", "native"],
        ["-O2", "--target-cpu", "native"],
        ["-O2", "--experimental"],
        ["-O2"],
        [],
    ]
    with tempfile.TemporaryDirectory(prefix="lin_bench_cjcj_probe_") as tmp:
        tmp_dir = Path(tmp)
        src = tmp_dir / "probe.cj"
        out = tmp_dir / f"probe{EXE_SUFFIX}"
        src.write_text("main(): Int64 {\n    return 0\n}\n", encoding="utf-8", newline="\n")
        for flags in candidates:
            if out.exists():
                out.unlink()
            try:
                cp = subprocess.run(
                    [str(cjcj_path), *flags, str(src), "-o", str(out)],
                    env=env,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    timeout=30,
                )
            except Exception:
                continue
            if cp.returncode == 0 and out.is_file():
                return flags
    return []


def _go_env() -> dict[str, str]:
    env = os.environ.copy()
    arch = platform.machine().lower()
    if arch in ("x86_64", "amd64") and "GOAMD64" not in env:
        env["GOAMD64"] = "v3"
    return env


def _lin_cpu_profile(lin_path: Path, requested: str) -> str:
    if requested != "native":
        return requested
    full_help = _run_stdout([str(lin_path), "build", "--help"])
    if re.search(r"--cpu[^\n]*\bnative\b", full_help):
        return "native"
    arch = platform.machine().lower()
    if arch in ("x86_64", "amd64"):
        return "x86-64-v3"
    return "baseline"


def _dotnet_rid(dotnet_path: Path) -> str:
    info = _run_stdout([str(dotnet_path), "--info"])
    m = re.search(r"^\s*RID:\s*([A-Za-z0-9._-]+)\s*$", info, re.MULTILINE)
    if m:
        return m.group(1)
    arch = platform.machine().lower()
    arch_tag = "arm64" if arch in ("arm64", "aarch64") else "x64"
    if IS_WINDOWS:
        return f"win-{arch_tag}"
    if IS_MACOS:
        return f"osx-{arch_tag}"
    return f"linux-{arch_tag}"


def _discover_toolchains(args: argparse.Namespace) -> dict[str, dict[str, Any]]:
    toolchains: dict[str, dict[str, Any]] = {}

    lin_path = _which_candidate(args.lin, "LIN_BIN", "lin")
    if lin_path:
        ver = _run_version([str(lin_path), "--version"])
        lin_cpu = _lin_cpu_profile(lin_path, args.lin_cpu)
        lin_env = os.environ.copy()
        if (
            "LIN_TOOLCHAIN" not in lin_env
            and lin_path.parent.name == "bin"
            and lin_path.parent.parent.name == ".lin"
            and (lin_path.parent.parent.parent / "std").is_dir()
        ):
            lin_env["LIN_TOOLCHAIN"] = "local"
        toolchains["lin"] = {
            "bin": lin_path,
            "version": ver,
            "cpu": lin_cpu,
            "flags": f"--opt speed --cpu {lin_cpu}",
            "env": lin_env,
        }
        if args.include_nogc:
            toolchains["lin_nogc"] = {
                "bin": lin_path,
                "version": ver,
                "cpu": lin_cpu,
                "flags": f"--opt speed --cpu {lin_cpu} (@NoGc)",
                "env": lin_env,
            }

    cjc_path = _which_candidate(args.cjc, "CANGJIE_HOME", "cjc")
    cjcj_path = _which_cjcj(args.cjcj)
    cjc_home = _resolve_cj_home(cjc_path, "CANGJIE_HOME") if cjc_path else None
    cjcj_home = _resolve_cj_home(cjcj_path, "CJCJ_HOME") if cjcj_path else None

    if cjc_path:
        cj_env = _cangjie_env(
            cjc_path,
            home_env_var="CANGJIE_HOME",
            other_home_env_vars=("CJCJ_HOME",),
            exclude_homes=[cjcj_home] if cjcj_home else None,
        )
        toolchains["cangjie"] = {
            "bin": cjc_path,
            "version": _run_version([str(cjc_path), "--version"], env=cj_env),
            "flags": "-O2 --experimental --target-cpu native",
            "env": cj_env,
        }

    if cjcj_path:
        cjcj_env = _cangjie_env(
            cjcj_path,
            home_env_var="CJCJ_HOME",
            other_home_env_vars=("CANGJIE_HOME",),
            exclude_homes=[cjc_home] if cjc_home else None,
        )
        cjcj_flag_list = _probe_cjcj_flags(cjcj_path, cjcj_env)
        toolchains["cjcj"] = {
            "bin": cjcj_path,
            "version": _run_version([str(cjcj_path), "--version"], env=cjcj_env),
            "flag_list": cjcj_flag_list,
            "flags": " ".join(cjcj_flag_list) if cjcj_flag_list else "(default)",
            "env": cjcj_env,
        }

    go_path = _which_candidate(args.go, None, "go")
    if go_path:
        go_env = _go_env()
        go_flag_note = f"GOAMD64={go_env['GOAMD64']}" if "GOAMD64" in go_env else "default"
        toolchains["go"] = {
            "bin": go_path,
            "version": _run_version([str(go_path), "version"], env=go_env),
            "flags": go_flag_note,
            "env": go_env,
        }

    rustc_path = _which_candidate(args.rustc, None, "rustc")
    if rustc_path:
        cargo_path = _which_candidate(args.cargo, None, "cargo")
        if not cargo_path:
            sib = rustc_path.parent / f"cargo{EXE_SUFFIX}"
            if sib.is_file():
                cargo_path = sib
        toolchains["rust"] = {
            "bin": rustc_path,
            "cargo": cargo_path,
            "version": _run_version([str(rustc_path), "--version"]),
            "flags": "-C opt-level=3 -C target-cpu=native -C codegen-units=1",
            "env": os.environ.copy(),
        }

    dotnet_path = _which_candidate(args.dotnet, None, "dotnet")
    if dotnet_path:
        ver = _run_version([str(dotnet_path), "--version"])
        rid = args.dotnet_rid or _dotnet_rid(dotnet_path)
        toolchains["csharp_aot"] = {
            "bin": dotnet_path,
            "rid": rid,
            "version": f".NET {ver} NativeAOT ({rid})",
            "flags": "PublishAot=true OptimizationPreference=Speed IlcInstructionSet=native",
            "env": os.environ.copy(),
        }

    return toolchains


def _source_for(lang: str, bench: str) -> Path | None:
    if lang == "lin":
        p = REPO_ROOT / "lin" / f"{bench}.lin"
    elif lang == "lin_nogc":
        nogc_name = NOGC_BENCHMARKS.get(bench)
        if not nogc_name:
            return None
        p = REPO_ROOT / "lin" / f"{nogc_name}.lin"
    elif lang in ("cangjie", "cjcj"):
        p = REPO_ROOT / "cangjie" / f"{bench}.cj"
    elif lang == "go":
        p = REPO_ROOT / "go" / f"{bench}.go"
    elif lang == "rust":
        p = REPO_ROOT / "rust" / f"{bench}.rs"
    elif lang == "csharp_aot":
        p = REPO_ROOT / "csharp" / bench / f"{bench}.csproj"
    else:
        return None
    return p if p.is_file() else None


def _build_binary(
    lang: str,
    bench: str,
    src: Path,
    tc: dict[str, Any],
    build_dir: Path,
) -> Path:
    out_dir = build_dir / lang
    out_dir.mkdir(parents=True, exist_ok=True)
    out_exe = out_dir / f"{bench}{EXE_SUFFIX}"
    bin_path = str(tc["bin"])
    env = tc["env"]
    cwd = REPO_ROOT

    if lang in ("lin", "lin_nogc"):
        cmd = [
            bin_path,
            "build",
            "--opt",
            "speed",
            "--cpu",
            tc["cpu"],
            "--no-cache",
            "-o",
            str(out_exe),
            str(src),
        ]
    elif lang == "cangjie":
        cmd = [
            bin_path,
            "-O2",
            "--experimental",
            "--target-cpu",
            "native",
            str(src),
            "-o",
            str(out_exe),
        ]
    elif lang == "cjcj":
        cmd = [
            bin_path,
            *tc["flag_list"],
            str(src),
            "-o",
            str(out_exe),
        ]
    elif lang == "go":
        cwd = REPO_ROOT / "go"
        cmd = [bin_path, "build", "-o", str(out_exe), src.name]
    elif lang == "rust":
        if bench in RUST_CARGO_BENCHMARKS:
            cargo_bin = tc.get("cargo")
            manifest = REPO_ROOT / "rust" / "crates_bench" / "Cargo.toml"
            if not cargo_bin or not manifest.is_file():
                raise RuntimeError(
                    f"Rust crate benchmark '{bench}' requires cargo and rust/crates_bench/Cargo.toml"
                )
            cargo_target = build_dir / "rust_cargo_target"
            env = tc["env"].copy()
            prev_flags = env.get("RUSTFLAGS", "").strip()
            env["RUSTFLAGS"] = (prev_flags + " -C target-cpu=native").strip()
            cmd = [
                str(cargo_bin),
                "build",
                "--release",
                "--manifest-path",
                str(manifest),
                "--bin",
                bench,
                "--target-dir",
                str(cargo_target),
            ]
            out_exe = cargo_target / "release" / f"{bench}{EXE_SUFFIX}"
        else:
            cmd = [
                bin_path,
                "-C",
                "opt-level=3",
                "-C",
                "target-cpu=native",
                "-C",
                "codegen-units=1",
                str(src),
                "-o",
                str(out_exe),
            ]
    elif lang == "csharp_aot":
        pub_dir = build_dir / "csharp_pub" / bench
        obj_dir = build_dir / "csharp_obj" / bench
        bin_dir = build_dir / "csharp_bin" / bench
        pub_dir.mkdir(parents=True, exist_ok=True)
        obj_dir.mkdir(parents=True, exist_ok=True)
        bin_dir.mkdir(parents=True, exist_ok=True)
        obj_prop = obj_dir.as_posix().rstrip("/") + "/"
        bin_prop = bin_dir.as_posix().rstrip("/") + "/"
        cmd = [
            bin_path,
            "publish",
            str(src),
            "-c",
            "Release",
            "-r",
            tc["rid"],
            "-o",
            str(pub_dir),
            f"-p:BaseIntermediateOutputPath={obj_prop}",
            f"-p:BaseOutputPath={bin_prop}",
        ]
        out_exe = pub_dir / f"{bench}{EXE_SUFFIX}"
    else:
        raise ValueError(f"Unsupported language: {lang}")

    cp = subprocess.run(
        cmd,
        cwd=str(cwd),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if cp.returncode != 0 or not out_exe.is_file():
        raise RuntimeError(
            f"Build failed for {lang}/{bench} (rc={cp.returncode}):\n"
            f"cmd: {' '.join(cmd)}\n{cp.stdout}"
        )
    return out_exe


def _expected_worksteal_sum(n_procs: int, waves: int = 128, batch: int = 48) -> int:
    mask64 = (1 << 64) - 1
    sign_bit = 1 << 63
    total = 0
    for w in range(waves):
        w_base = w * 10000
        for p in range(n_procs):
            base = w_base + p * batch
            for j in range(batch):
                seed = base + j
                x_u = (seed * 6364136223846793005 + 1442695040888963407) & mask64
                x_s = x_u - (1 << 64) if (x_u & sign_bit) else x_u
                x_s ^= x_s >> 17
                total += (x_s & 0xFFFF) + 1
    return total


def _verify_output(bench: str, out: str) -> None:
    if bench == "fib":
        if not re.search(r"\bresult=102334155\b", out):
            raise RuntimeError(f"fib checksum mismatch: {out.strip()}")
    elif bench == "sieve":
        if not (
            re.search(r"\bprimes=148933\b", out)
            and re.search(r"\bsum=142913828922\b", out)
        ):
            raise RuntimeError(f"sieve checksum mismatch: {out.strip()}")
    elif bench == "matmul":
        ms = re.search(r"\bsum_scalar=([0-9]+(?:\.[0-9]+)?)", out)
        mv = re.search(r"\bsum_simd=([0-9]+(?:\.[0-9]+)?)", out)
        if not ms or not mv:
            raise RuntimeError(f"matmul missing checksums: {out.strip()}")
        vs = float(ms.group(1))
        vv = float(mv.group(1))
        if abs(vs - 122730577.92) > 0.05 or abs(vs - vv) > 0.01:
            raise RuntimeError(
                f"matmul checksum mismatch (scalar={vs}, simd={vv}): {out.strip()}"
            )
    elif bench == "binary_trees":
        has_stretch = bool(
            re.search(r"(?:stretch tree of depth 17\s+check:\s*262143|\bstretch=262143\b)", out)
        )
        has_long = bool(
            re.search(r"(?:long lived tree of depth 16\s+check:\s*131071|\blong=131071\b)", out)
        )
        if not (has_stretch and has_long):
            raise RuntimeError(f"binary_trees checksum mismatch: {out.strip()}")
    elif bench == "gc_churn":
        if not re.search(r"\bchecksum=2001789982848\b", out):
            raise RuntimeError(f"gc_churn checksum mismatch: {out.strip()}")
    elif bench == "gc_graph":
        if not (
            re.search(r"\bgraph_checksum=307162080\b", out)
            and re.search(r"\btemp_checksum=125447649056\b", out)
            and re.search(r"\berrors=0\b", out)
        ):
            raise RuntimeError(f"gc_graph checksum mismatch: {out.strip()}")
    elif bench == "file_io":
        if not (
            re.search(r"\bbytes=67108864\b", out)
            and re.search(r"\bwrite_checksum=8556445696\b", out)
            and re.search(r"\bread_checksum=8556445696\b", out)
        ):
            raise RuntimeError(f"file_io checksum mismatch: {out.strip()}")
    elif bench == "tcp_echo":
        if not (
            re.search(r"\btotal_bytes=20480000\b", out)
            and re.search(r"\bserver_bytes=20480000\b", out)
            and re.search(r"\bchecksum=2613977680\b", out)
        ):
            raise RuntimeError(f"tcp_echo checksum mismatch: {out.strip()}")
    elif bench == "fannkuch":
        if not (
            re.search(r"\bchecksum=73196\b", out)
            and re.search(r"\bmax_flips=38\b", out)
        ):
            raise RuntimeError(f"fannkuch checksum mismatch: {out.strip()}")
    elif bench == "nbody":
        m0 = re.search(r"\be0=([+-]?[0-9]+(?:\.[0-9]+)?)", out)
        m1 = re.search(r"\be1=([+-]?[0-9]+(?:\.[0-9]+)?)", out)
        if not m0 or not m1:
            raise RuntimeError(f"nbody missing energies: {out.strip()}")
        e0 = float(m0.group(1))
        e1 = float(m1.group(1))
        if abs(e0 - (-0.169075163828524)) > 1e-11 or abs(e1 - (-0.169083133978919)) > 1e-11:
            raise RuntimeError(f"nbody energy mismatch (e0={e0}, e1={e1}): {out.strip()}")
    elif bench == "chan_ring":
        if not (
            re.search(r"\bnodes=100\b", out)
            and re.search(r"\bhops=100000\b", out)
            and re.search(r"\bfinal=0\b", out)
        ):
            raise RuntimeError(f"chan_ring checksum mismatch: {out.strip()}")
    elif bench == "sched_contention":
        mp = re.search(r"\bprocs=(\d+)\s+worksteal_ms=\d+\s+sum=(\d+)", out)
        mpp = re.search(r"\bchan_pingpong_ms=\d+\s+sum=(\d+)", out)
        my = re.search(r"\byield_storm_ms=\d+\s+sum=(\d+)", out)
        if not mp or not mpp or not my:
            raise RuntimeError(f"sched_contention missing phase lines: {out.strip()}")
        n_procs = int(mp.group(1))
        fan_sum = int(mp.group(2))
        pp_sum = int(mpp.group(1))
        yld_sum = int(my.group(1))
        exp_fan = _expected_worksteal_sum(n_procs)
        exp_pp = n_procs * (24000 * 23999 + 24000) + n_procs * (n_procs - 1) * 24000
        exp_yld = (n_procs * 4) * 25000 * 7 // 2
        if fan_sum != exp_fan or pp_sum != exp_pp or yld_sum != exp_yld:
            raise RuntimeError(
                f"sched_contention checksum mismatch (procs={n_procs}, "
                f"fan={fan_sum}/{exp_fan}, pp={pp_sum}/{exp_pp}, yld={yld_sum}/{exp_yld})"
            )
    elif bench == "map_str":
        if not re.search(r"\bchecksum=59957699496\b", out):
            raise RuntimeError(f"map_str checksum mismatch: {out.strip()}")
    elif bench == "json":
        if not re.search(r"\bchecksum=1745113832\b", out):
            raise RuntimeError(f"json checksum mismatch: {out.strip()}")
    elif bench == "crypto":
        expected = [
            r"\bdigest=245e4be432961dc68bda4234abed2f922aff97629469db646108ef964b651491\b",
            r"\btag=065f3b51cd8a0fd09d53b4221d93cbfa\b",
            r"\btag=c4a4d20dad9e18f2ab46e1ecd0742adc\b",
            r"\btag=53293565f11fd3725d96832b2a9fcb88\b",
        ]
        for pat in expected:
            if not re.search(pat, out):
                raise RuntimeError(f"crypto digest/tag mismatch ({pat}): {out.strip()}")


def _summarize_error(phase: str, err_text: str) -> str:
    clean = ANSI_ESCAPE_RE.sub("", err_text)
    m_to = re.search(r"timed out after (\d+)s", clean, re.IGNORECASE)
    if m_to:
        return f"{phase}: timeout (>{m_to.group(1)}s)"

    lines = [ln.strip() for ln in clean.splitlines() if ln.strip()]
    picked = ""
    if phase == "build":
        for ln in lines:
            low = ln.lower()
            if low.startswith("error:") or ": error:" in low or "undefined reference" in low or "fatal error" in low:
                picked = ln
                break
        if not picked:
            for ln in lines:
                if not ln.startswith("Build failed") and not ln.startswith("cmd:"):
                    picked = ln
                    break
    elif phase == "run":
        for i, ln in enumerate(lines):
            low = ln.lower()
            if low in ("an exception has occurred:", "stdout:", "stderr:") or low.startswith("execution failed for "):
                continue
            if (
                "exception" in low
                or "panic" in low
                or "checksum" in low
                or "mismatch" in low
                or "missing " in low
                or "error" in low
                or (i > 0 and lines[i - 1].lower() == "an exception has occurred:")
            ):
                picked = ln
                break
        if not picked:
            for ln in lines:
                if not ln.startswith("Execution failed for ") and ln.lower() not in ("stdout:", "stderr:"):
                    picked = ln
                    break
    if not picked:
        picked = lines[0] if lines else "unknown error"
    picked = re.sub(r"\s+", " ", picked).replace("|", "/")
    if len(picked) > 56:
        picked = picked[:53].rstrip() + "..."
    return f"{phase}: {picked}"


def _run_once(
    bench: str,
    exe: Path,
    env: dict[str, str],
    timeout_s: int = RUN_TIMEOUT_SECONDS,
) -> dict[str, Any]:
    rss_bytes = 0
    if IS_WINDOWS:
        proc = subprocess.Popen(
            [str(exe)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
        )
        try:
            out, err = proc.communicate(timeout=timeout_s)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.communicate()
            raise RuntimeError(f"Execution timed out after {timeout_s}s for {bench}")
        rc = proc.returncode
        pmc = _ProcessMemoryCounters()
        pmc.cb = ctypes.sizeof(_ProcessMemoryCounters)
        if _psapi.GetProcessMemoryInfo(int(proc._handle), ctypes.byref(pmc), pmc.cb):
            rss_bytes = int(pmc.PeakWorkingSetSize)
    else:
        proc = subprocess.Popen(
            [str(exe)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            env=env,
        )
        assert proc.stdout is not None and proc.stderr is not None
        out = proc.stdout.read()
        err = proc.stderr.read()
        _, status, rusage = os.wait4(proc.pid, 0)
        rc = os.waitstatus_to_exitcode(status)
        proc.returncode = rc
        rss_bytes = int(rusage.ru_maxrss) if IS_MACOS else int(rusage.ru_maxrss) * 1024

    if rc != 0:
        raise RuntimeError(f"Execution failed for {exe} (rc={rc}):\nstdout:\n{out}\nstderr:\n{err}")

    _verify_output(bench, out)

    m_ms = re.search(r"\belapsed_ms=(\d+)\b", out)
    m_us = re.search(r"\belapsed_us=(\d+)\b", out)
    if not m_ms and not m_us:
        raise RuntimeError(f"Missing elapsed_ms/elapsed_us in output of {exe}:\n{out}")

    rec: dict[str, Any] = {
        "peak_rss_mib": round(rss_bytes / (1024.0 * 1024.0), 2),
    }
    if m_ms:
        rec["elapsed_ms"] = int(m_ms.group(1))
    else:
        us = int(m_us.group(1))
        rec["elapsed_us"] = us
        rec["elapsed_ms"] = round(us / 1000.0, 3)
    if m_us and "elapsed_us" not in rec:
        rec["elapsed_us"] = int(m_us.group(1))

    for key in (
        "scalar_ms",
        "simd_ms",
        "write_ms",
        "read_ms",
        "worksteal_ms",
        "chan_pingpong_ms",
        "yield_storm_ms",
        "bulk_ms",
        "short_ms",
        "str_ms",
        "parse_giant_ms",
        "stringify_giant_ms",
        "parse_esc_ms",
        "short_keys_ms",
        "gc_cycles",
    ):
        mk = re.search(rf"\b{key}=(\d+)\b", out)
        if mk:
            rec[key] = int(mk.group(1))
    if bench == "crypto":
        m_sha = re.search(r"sha256_32mib\s+ms=(\d+)", out)
        m_a128 = re.search(r"aes128_gcm_32mib\s+seal_ms=(\d+).*?\bopen_ms=(\d+)", out)
        m_a256 = re.search(r"aes256_gcm_32mib\s+seal_ms=(\d+).*?\bopen_ms=(\d+)", out)
        m_cc = re.search(r"chacha20_poly1305_32mib\s+seal_ms=(\d+).*?\bopen_ms=(\d+)", out)
        if m_sha:
            rec["sha256_ms"] = int(m_sha.group(1))
        if m_a128:
            rec["aes128_ms"] = int(m_a128.group(1)) + int(m_a128.group(2))
        if m_a256:
            rec["aes256_ms"] = int(m_a256.group(1)) + int(m_a256.group(2))
        if m_cc:
            rec["chacha_ms"] = int(m_cc.group(1)) + int(m_cc.group(2))
    return rec


def _format_cell(
    bench: str,
    runs: list[dict[str, Any]] | None,
    failure: dict[str, str] | None = None,
) -> str:
    if failure:
        return f"N/A ({failure['reason']})"
    if not runs:
        return "—"
    med_rss = statistics.median([r["peak_rss_mib"] for r in runs])
    if all("elapsed_us" in r for r in runs):
        med_us = int(round(statistics.median([r["elapsed_us"] for r in runs])))
        if med_us < 1000:
            return f"{med_us} us / {med_rss:.1f} MiB"
    med_ms = int(round(statistics.median([r["elapsed_ms"] for r in runs])))
    extra = ""
    if bench == "matmul" and all("scalar_ms" in r and "simd_ms" in r for r in runs):
        s_ms = int(round(statistics.median([r["scalar_ms"] for r in runs])))
        v_ms = int(round(statistics.median([r["simd_ms"] for r in runs])))
        extra = f" (s={s_ms}/v={v_ms})"
    elif bench == "file_io" and all("write_ms" in r and "read_ms" in r for r in runs):
        w_ms = int(round(statistics.median([r["write_ms"] for r in runs])))
        r_ms = int(round(statistics.median([r["read_ms"] for r in runs])))
        extra = f" (w={w_ms}/r={r_ms})"
    return f"{med_ms} ms{extra} / {med_rss:.1f} MiB"


def _render_markdown(
    active_langs: list[str],
    toolchains: dict[str, dict[str, Any]],
    benchmarks: list[str],
    results: dict[str, dict[str, list[dict[str, Any]]]],
    failures: dict[str, dict[str, dict[str, str]]],
    runs: int,
    warmup: int,
) -> str:
    lines: list[str] = []
    lines.append("### Environment & Toolchains")
    lines.append("")
    lines.append(
        f"- **Host**: `{platform.system()} {platform.release()} ({platform.machine()})`, "
        f"`runs={runs}`, `warmup={warmup}` (interleaved median)"
    )
    for lang in active_langs:
        tc = toolchains[lang]
        lines.append(f"- **{lang}**: `{tc['version']}` | flags: `{tc['flags']}`")
    lines.append("")
    lines.append("### Benchmark Results (Median `elapsed_ms` / `Peak RSS`)")
    lines.append("")
    header = "| Benchmark | " + " | ".join(active_langs) + " |"
    sep = "|---|" + "|".join(["---:" for _ in active_langs]) + "|"
    lines.append(header)
    lines.append(sep)
    for b in benchmarks:
        row = [b] + [
            _format_cell(b, results.get(b, {}).get(lang), failures.get(b, {}).get(lang))
            for lang in active_langs
        ]
        lines.append("| " + " | ".join(row) + " |")
    return "\n".join(lines)


def parse_args(argv: list[str]) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="Build, verify, and benchmark Lin / Cangjie / cjcj / Go / Rust / C# NativeAOT."
    )
    p.add_argument("--lin", default=None, help="Path to lin compiler executable (default: $LIN_BIN or PATH)")
    p.add_argument("--lin-cpu", default="native", help="Lin --cpu profile (default: native, auto-fallbacks on older lin)")
    p.add_argument("--cjc", default=None, help="Path to cjc compiler executable (default: $CANGJIE_HOME/bin/cjc or PATH)")
    p.add_argument(
        "--cjcj",
        default=None,
        help="Path to optional cjcj compiler executable or SDK home (default: $CJCJ_HOME; auto-skipped if unset)",
    )
    p.add_argument("--go", default=None, help="Path to go executable (default: PATH)")
    p.add_argument("--rustc", default=None, help="Path to rustc executable (default: PATH)")
    p.add_argument("--cargo", default=None, help="Path to cargo executable (default: PATH or alongside rustc)")
    p.add_argument("--dotnet", default=None, help="Path to dotnet SDK executable (default: PATH)")
    p.add_argument("--dotnet-rid", default=None, help="Override .NET publish RID (default: auto-detected from dotnet --info)")
    p.add_argument(
        "--langs",
        default=None,
        help="Comma-separated subset of languages (lin,lin_nogc,cangjie,cjcj,go,rust,csharp_aot)",
    )
    p.add_argument(
        "--only",
        default=None,
        help="Comma-separated subset of benchmarks (e.g. fib,sieve,matmul,json,crypto)",
    )
    p.add_argument("--runs", type=int, default=5, help="Measured interleaved rounds per benchmark (default: 5)")
    p.add_argument("--warmup", type=int, default=1, help="Warmup runs per binary before timing (default: 1)")
    p.add_argument(
        "--include-nogc",
        action="store_true",
        help="Also run all 7 Lin @NoGc variants (fib/sieve/matmul/binary_trees/fannkuch/nbody/chan_ring)",
    )
    p.add_argument(
        "--json",
        default=str(REPO_ROOT / "out" / "results.json"),
        help="Path to write detailed JSON results (default: out/results.json; pass 'none' to skip)",
    )
    p.add_argument(
        "--run-timeout",
        type=int,
        default=RUN_TIMEOUT_SECONDS,
        help=f"Per-run execution timeout in seconds (default: {RUN_TIMEOUT_SECONDS})",
    )
    p.add_argument(
        "--keep-build",
        action="store_true",
        help="Keep compiled binaries in build/ after completion",
    )
    return p.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    if args.runs < 1:
        print("error: --runs must be >= 1", file=sys.stderr)
        return 2
    if args.warmup < 0:
        print("error: --warmup must be >= 0", file=sys.stderr)
        return 2

    if args.only:
        benchmarks = [x.strip() for x in args.only.split(",") if x.strip()]
        unknown = [b for b in benchmarks if b not in CORE_BENCHMARKS]
        if unknown:
            print(f"error: unknown benchmark(s): {', '.join(unknown)}", file=sys.stderr)
            return 2
    else:
        benchmarks = list(CORE_BENCHMARKS)

    if args.langs:
        requested_langs = [x.strip() for x in args.langs.split(",") if x.strip()]
        if "lin_nogc" in requested_langs:
            args.include_nogc = True
    else:
        requested_langs = [l for l in ALL_LANGS if l != "lin_nogc" or args.include_nogc]

    toolchains = _discover_toolchains(args)
    active_langs: list[str] = []
    skipped_langs: list[str] = []
    for lang in requested_langs:
        if lang in toolchains:
            active_langs.append(lang)
        else:
            skipped_langs.append(lang)

    if skipped_langs:
        print(f"[info] Skipping unavailable toolchain(s): {', '.join(skipped_langs)}", flush=True)
    if not active_langs:
        print("error: no supported toolchains found on PATH or via CLI flags", file=sys.stderr)
        return 1

    build_dir = REPO_ROOT / "build"
    results: dict[str, dict[str, list[dict[str, Any]]]] = {}
    failures: dict[str, dict[str, dict[str, str]]] = {}

    try:
        for bench in benchmarks:
            compiled: dict[str, Path] = {}
            for lang in active_langs:
                src = _source_for(lang, bench)
                if src is None:
                    continue
                print(f"[build] {lang:10s} {bench} ...", flush=True)
                try:
                    compiled[lang] = _build_binary(lang, bench, src, toolchains[lang], build_dir)
                except Exception as exc:
                    if lang not in TOLERATE_FAILURE_LANGS:
                        raise
                    reason = _summarize_error("build", str(exc))
                    failures.setdefault(bench, {})[lang] = {
                        "phase": "build",
                        "reason": reason,
                        "detail": ANSI_ESCAPE_RE.sub("", str(exc)),
                    }
                    print(f"[warn]  {lang:10s} {bench} -> N/A ({reason})", flush=True)

            results[bench] = {lang: [] for lang in compiled}

            for _ in range(args.warmup):
                for lang in list(compiled.keys()):
                    exe = compiled[lang]
                    try:
                        _ = _run_once(bench, exe, toolchains[lang]["env"], timeout_s=args.run_timeout)
                    except Exception as exc:
                        if lang not in TOLERATE_FAILURE_LANGS:
                            raise
                        reason = _summarize_error("run", str(exc))
                        failures.setdefault(bench, {})[lang] = {
                            "phase": "run",
                            "reason": reason,
                            "detail": ANSI_ESCAPE_RE.sub("", str(exc)),
                        }
                        results[bench].pop(lang, None)
                        compiled.pop(lang, None)
                        print(f"[warn]  {lang:10s} {bench} -> N/A ({reason})", flush=True)

            for _ in range(args.runs):
                for lang in list(compiled.keys()):
                    exe = compiled[lang]
                    try:
                        rec = _run_once(bench, exe, toolchains[lang]["env"], timeout_s=args.run_timeout)
                        results[bench][lang].append(rec)
                    except Exception as exc:
                        if lang not in TOLERATE_FAILURE_LANGS:
                            raise
                        reason = _summarize_error("run", str(exc))
                        failures.setdefault(bench, {})[lang] = {
                            "phase": "run",
                            "reason": reason,
                            "detail": ANSI_ESCAPE_RE.sub("", str(exc)),
                        }
                        results[bench].pop(lang, None)
                        compiled.pop(lang, None)
                        print(f"[warn]  {lang:10s} {bench} -> N/A ({reason})", flush=True)

        md = _render_markdown(active_langs, toolchains, benchmarks, results, failures, args.runs, args.warmup)
        print()
        print(md, flush=True)

        if args.json and args.json.lower() != "none":
            json_path = Path(args.json)
            json_path.parent.mkdir(parents=True, exist_ok=True)
            payload: dict[str, Any] = {
                "timestamp_utc": datetime.now(timezone.utc).isoformat(),
                "host": {
                    "system": platform.system(),
                    "release": platform.release(),
                    "machine": platform.machine(),
                    "python": platform.python_version(),
                },
                "runs": args.runs,
                "warmup": args.warmup,
                "toolchains": {
                    lang: {"version": toolchains[lang]["version"], "flags": toolchains[lang]["flags"]}
                    for lang in active_langs
                },
                "benchmarks": results,
            }
            if failures:
                payload["failures"] = failures
            json_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")
            print(f"\n[info] Wrote JSON report: {json_path}", flush=True)
    finally:
        if not args.keep_build and build_dir.exists():
            shutil.rmtree(build_dir, ignore_errors=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
