# mac-relocatable-nix

Can Farid Zakaria's 2026 relocatable-Nix approaches for Linux ELF and Linux 7.3 be reproduced on **macOS (Apple Silicon `arm64` / Mach-O / XNU)**?

This meta-repository documents the Linux/Nix inspiration, overall experiment design, methodology, curated references, and observed empirical results across **five standalone experiment repositories** under `smorinlabs`.

## Background & Motivation

Nix achieves reproducibility by hardcoding absolute `/nix/store/<hash>-<name>` paths into executables, shared libraries, `#!` scripts, and data files. Changing the store prefix without mount namespaces alters derivation hashes and invalidates `cache.nixos.org`.

In 2026—starting at **TacoSprint 2026**—Farid Zakaria (`fzakaria`) and collaborators explored making Nix closures **relocatable** ("a layout, not a location") so packages can run rootlessly or inside remote build executors like **Buck2** and **Bazel**:

- Relative `$ORIGIN` `RUNPATH` in Nixpkgs ([`NixOS/nixpkgs#534339`](https://github.com/NixOS/nixpkgs/pull/534339))
- Linux 7.3 BPF-backed `binfmt_misc` + `PT_INTERP` loader substitution (`L` flag) with Christian Brauner ([`NixOS/nixpkgs#587965`](https://github.com/NixOS/nixpkgs/pull/587965), [`systemd/systemd#44830`](https://github.com/systemd/systemd/pull/44830))
- Direct kernel VFS `$ORIGIN` proposals ([LKML RFC](https://lore.kernel.org/all/20260622043934.179879-1-farid.m.zakaria@gmail.com/), [`alurm/relocatable-shebangs`](https://github.com/alurm/relocatable-shebangs))
- Userspace self-locating launchers ([`alurm/relocatable-nix`](https://github.com/alurm/relocatable-nix))
- In-place ELF entry-point hijacking ([Mic92's `wrap-buddy`](https://github.com/Mic92/wrap-buddy))

This project tests **both** the top three most viable macOS relocation strategies (**Option A**) and the macOS equivalents/boundaries of the three newest Linux proposals (**Option B**)—yielding five distinct standalone experiments.

## Why macOS Differs Fundamentally from Linux

| Dimension | Linux (ELF) | macOS (Apple Silicon `arm64` / Mach-O / XNU) |
|---|---|---|
| Dynamic linker (`PT_INTERP` vs `LC_LOAD_DYLINKER`) | Nix-owned `/nix/store/.../ld-linux.so` (major relocation blocker) | Fixed system `/usr/lib/dyld` (**already location-independent**; XNU kills alternate dylinkers) |
| Relative shared-library search | `DT_RUNPATH` with `$ORIGIN` | `LC_LOAD_DYLIB` / `LC_RPATH` with `@loader_path` (natively supported by `dyld`) |
| Embedded loader env vars | Not built into ELF | **`LC_DYLD_ENVIRONMENT` (`0x27`)** lets a Mach-O header set `DYLD_LIBRARY_PATH=@loader_path/...` |
| Code signing & W^X | Optional | **Mandatory ad-hoc signing on `arm64`** (`SIGKILL` if unsigned) and W^X blocks `mprotect(__TEXT, RW/RWX)` |
| Kernel exec hooks (`binfmt_misc`, eBPF) | Linux 7.3 BPF `binfmt_misc` (`B`, `L`, `T`) | **None** (closed XNU, SIP enabled, Endpoint Security is observe/auth-only + root/entitlement) |
| Unprivileged mount namespaces | `CLONE_NEWUSER` + `CLONE_NEWNS` | **None** (`/etc/synthetic.conf` is root + system-wide only) |
| `#!` shebangs | No `$ORIGIN` (without 7.3 BPF); allows 5-level recursion | No `$ORIGIN` / `@loader_path`; **forbids recursive `#!`** (`ENOEXEC`) |

## Experiment Repositories

Each experiment lives in its own standalone repository containing:
1. A **minimal synthetic store fixture** (C binary + shared `.dylib` + `#!` script in a mock `nix/store/<hash>-name` tree, deleting the original store before execution—runs on any Mac with Xcode Command Line Tools).
2. A **real copied `/nix/store` closure test** (`jq-1.8.1-bin` + transitive `libjq`/`libonig` dylibs and `bash-interactive-5.3p3` + `readline`/`ncurses`/`libiconv` dylibs, executed under macOS Seatbelt `sandbox-exec` denying **both** `file-read*` and `process-exec*` on `/nix/store`, verified with `DYLD_PRINT_LIBRARIES=1`).

| # | Repository | Track | Linux / Nix Inspiration | Verdict on macOS `arm64` |
|---|---|---|---|---|
| 1 | [`smorinlabs/mac-relocatable-nix-macho-rpath`](https://github.com/smorinlabs/mac-relocatable-nix-macho-rpath) | Option A | Farid's `$ORIGIN` `RUNPATH` (`NixOS/nixpkgs#534339`) | **Works cleanly for all Mach-O binaries & dylibs** (44 real files relocated, 0 `/nix/store` loads); does not fix `#!` scripts or baked data paths. |
| 2 | [`smorinlabs/mac-relocatable-nix-launcher`](https://github.com/smorinlabs/mac-relocatable-nix-launcher) | Option A | TacoSprint `alurm/relocatable-nix` self-locating launchers | **Works for both unpatched binaries AND `#!` scripts** (and even bypasses XNU's recursive-`#!` ban); flat symlink farm risks soname collisions and `DYLD_LIBRARY_PATH` leaks to non-SIP children. |
| 3 | [`smorinlabs/mac-relocatable-nix-dyld-interpose`](https://github.com/smorinlabs/mac-relocatable-nix-dyld-interpose) | Option A | Linux namespace / `PRoot` path virtualization analog | **Works for hardcoded `/nix/store` data files, `dlopen`, and `execve`** inside non-SIP processes; needs `DYLD_LIBRARY_PATH` or `@loader_path` for initial `LC_LOAD_DYLIB`, stripped by SIP binaries (`/bin/sh`). |
| 4 | [`smorinlabs/mac-relocatable-nix-wrap-buddy`](https://github.com/smorinlabs/mac-relocatable-nix-wrap-buddy) | Option A & B | Mic92's `wrap-buddy` & Farid's ELF entry-point analysis | **Literal Linux `wrap-buddy` blocked** (`LC_LOAD_DYLINKER` strip -> `SIGKILL`; `mprotect(__TEXT)` -> `EACCES`), **but Mach-O `LC_DYLD_ENVIRONMENT` injection succeeds** on unmodified real `jq`/`bash`, surviving SIP `/bin/sh` parents with zero `LC_LOAD_DYLIB` edits. |
| 5 | [`smorinlabs/mac-relocatable-nix-xnu-probes`](https://github.com/smorinlabs/mac-relocatable-nix-xnu-probes) | Option B | Linux 7.3 BPF `binfmt_misc` & direct kernel `$ORIGIN` proposals | **Hard kernel wall on XNU** (`$ORIGIN`/`@loader_path` in `#!` -> `ENOENT`; recursive `#!` -> `ENOEXEC`; alternate `dyld` -> `SIGKILL`; no `binfmt_misc`/BPF); **pure-text `#!/bin/sh` trampoline works** as a stock-XNU `#!` workaround. |

## Comparative Results Matrix

All measurements were captured on **macOS 27.2.1** (`Darwin 27.2.0`, Apple Silicon `arm64`, SIP enabled, `Nix 2.31.6`). See [`RESULTS.md`](./RESULTS.md) for detailed probe outputs.

| Capability | Exp 1: `@loader_path` / `@rpath` | Exp 2: Mach-O Launcher | Exp 3: `DYLD_INSERT_LIBRARIES` | Exp 4: `LC_DYLD_ENVIRONMENT` | Exp 5: `#!/bin/sh` Trampoline (+ Exp 1) |
|---|---|---|---|---|---|
| Works on stock SIP-enabled macOS (no root) | Yes | Yes | Yes | Yes | Yes |
| Relocates real `jq` + `bash` under Seatbelt blocking `/nix/store` | **Pass** (0 store loads) | **Pass** (0 store loads) | **Pass** (with `DYLD_LIBRARY_PATH`) | **Pass** (0 store loads) | **Pass** (0 store loads) |
| Zero edits to `LC_LOAD_DYLIB` / transitive `.dylib`s | No (rewrote 44 Mach-O files) | **Yes** (0 Mach-O edits) | **Yes** (0 Mach-O edits) | **Yes** (patched 2 executables only) | No (uses Exp 1 for binaries) |
| Avoids flat `.dylib` soname collisions | **Yes** | No (flat `.reloc-libs`) | No (if using flat farm) | No (flat `.reloc-libs`) | **Yes** |
| Preserves 32-char Nix store hashes for GC/scanning | **Yes** | **Yes** | **Yes** | **Yes** | **Yes** |
| Preserves exact `_NSGetExecutablePath()` & `argv[0]` | **Yes** | `argv[0]` yes; exe is `.foo.real` | **Yes** | **Yes** | **Yes** (for binaries) |
| Relocates `#!` scripts | No (`ENOENT` / `EPERM`) | **Yes** | Only from interposed parent (`NIX_RELOC_INTERPOSE_SHEBANG=1`) | No | **Yes** |
| Allows recursive `#!` pointing at relocated script | No | **Yes** (Mach-O launcher) | No | No | No (`ENOEXEC`) |
| Fixes hardcoded `/nix/store` data / `dlopen` / `execve` | No | No | **Yes** (non-SIP, `libSystem` calls) | No | No |
| Survives SIP parent (`/bin/sh` calling relocated binary) | **Yes** | **Yes** (launcher re-sets env) | **No** (SIP strips env) | **Yes** (header-embedded) | **Yes** |

## Synthesis: Recommended Practical Architecture on macOS

The experiments point to a clear hybrid architecture for relocatable Nix closures on macOS—requiring **zero kernel changes, zero root privileges, and zero SIP modifications**:

1. **Mach-O binaries & `.dylib`s:** Use **Experiment 1 (`@loader_path`)** at build/fixup time (a macOS `fixupPhase` analog to Farid's `NixOS/nixpkgs#534339`). Because `/usr/lib/dyld` is already fixed on macOS, `@loader_path` completely solves dynamic linking with zero soname collisions, clean `_NSGetExecutablePath()`, preserved 32-char store hashes, and automatic ad-hoc signature regeneration by Apple's `install_name_tool`.
   *(If patching third-party binaries whose `LC_LOAD_DYLIB` table cannot be touched, Experiment 4's 64-byte `LC_DYLD_ENVIRONMENT` injection is a viable fallback.)*
2. **`#!` scripts:** Use **Experiment 2's compiled Mach-O launcher (`--scripts-only --no-lib-farm`)** when scripts may themselves be used as `#!` interpreters (bypassing XNU's recursive-shebang ban), or **Experiment 5's 2-line `#!/bin/sh` relative trampoline** for pure-text leaf scripts.
3. **Hardcoded `/nix/store` data/config strings:** Patch packages to resolve relative to `_NSGetExecutablePath()` / `$(dirname "$0")` / Python `__file__` (matching Farid's `relocatable = true` fixup check), or layer **Experiment 3 (`DYLD_INSERT_LIBRARIES`)** selectively for legacy non-SIP binaries.

## Running All Experiments

If all five sibling repositories are checked out alongside this meta-repository under the same parent directory:

```bash
./run_all_experiments.sh
```

## References

See [`REFERENCES.md`](./REFERENCES.md) for the complete annotated index of Farid Zakaria's blog posts, DEFCON 34 / Nix Vegas talk and slides, TacoSprint 2026 paper, Linux 7.3 kernel mailing list threads, Nixpkgs and systemd PRs, LWN/KernelNewbies coverage, Discourse discussions, and related terminology.
