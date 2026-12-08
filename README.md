# mac-relocatable-nix

**Outcome:** Relocatable Nix closures work today on stock, SIP-enabled Apple Silicon macOS with zero kernel changes and zero root privileges—even though macOS blocks every Linux 7.3 kernel exec-hook mechanism. Across five standalone experiments testing both a synthetic fixture and real copied `/nix/store` closures (`jq` and `bash`) under a macOS kernel sandbox blocking `/nix/store`, the **most promising architecture** is a hybrid: **Experiment 1 (`@loader_path` Mach-O relocation for binaries and `.dylib` libraries) paired with Experiment 2's scripts-only Mach-O launcher (or Experiment 5's two-line `#!/bin/sh` trampoline) for `#!` scripts**.

This meta-repository synthesizes the inspiration, experimental design, comparative findings, and curated references for all five experiment repositories under `smorinlabs`.

## Problem and Linux Inspiration

Nix guarantees reproducible builds by baking absolute `/nix/store/<hash>-<name>` paths into executables, shared libraries, `#!` scripts, and data files. Moving a closure to another directory breaks those references, while changing the store prefix at evaluation time alters every derivation hash and invalidates public binary caches such as `cache.nixos.org`.

In 2026—starting at TacoSprint 2026—Farid Zakaria (`fzakaria`) and collaborators pursued relocatable Nix closures ("a layout, not a location") so Nix packages can run rootlessly or serve directly as remote-execution toolchains in Buck2 and Bazel:

- **Relative `RUNPATH` in Nixpkgs:** [`NixOS/nixpkgs#534339`](https://github.com/NixOS/nixpkgs/pull/534339), adding `$ORIGIN`-relative `RUNPATH` generation to `patchelf` and `autoPatchelfHook`.
- **Linux 7.3 BPF `binfmt_misc` and `PT_INTERP` loader substitution:** Collaboration with Linux VFS maintainer Christian Brauner enabling `$ORIGIN` resolution in ELF `PT_INTERP` (the dynamic linker header) and `#!` shebangs, plumbed in [`NixOS/nixpkgs#587965`](https://github.com/NixOS/nixpkgs/pull/587965) and [`systemd/systemd#44830`](https://github.com/systemd/systemd/pull/44830).
- **Direct kernel VFS `$ORIGIN` proposals:** Farid Zakaria's [June 22, 2026 LKML RFC](https://lore.kernel.org/all/20260622043934.179879-1-farid.m.zakaria@gmail.com/) and Alan Urmancheev's [`alurm/relocatable-shebangs`](https://github.com/alurm/relocatable-shebangs).
- **Userspace self-locating launchers:** Alan Urmancheev's [`alurm/relocatable-nix`](https://github.com/alurm/relocatable-nix).
- **In-place ELF entry-point stubbing:** Mic92's [`wrap-buddy`](https://github.com/Mic92/wrap-buddy), analyzed by Farid Zakaria in [June 2026](https://fzakaria.com/2026/06/22/hijacking-elf-entry-points-for-nixos-compatibility-or-wtf-is-wrap-buddy).
- **Cross-build-system closure sharing:** [*One store, two frontends*](https://fzakaria.com/2026/10/17/one-store-two-frontends) (October 17, 2026), shipping a relocatable Nix GCC closure as a Buck2 tree artifact to a Linux 7.3 NativeLink worker and substituting outputs back into Nix by REAPI (Remote Execution API) content digest.

This series tests two tracks on Apple Silicon macOS: the **three most viable macOS relocation mechanisms** (Experiments 1, 2, and 3) and the **macOS equivalents or kernel boundaries of the three newest Linux proposals** (Experiments 4 and 5).

## Why macOS Differs Fundamentally from Linux

The table below answers why macOS makes dynamic binaries easier to relocate than Linux ELF, yet blocks every kernel-level exec-hook and namespace approach.

| Platform dimension | Linux (ELF) | macOS (Apple Silicon `arm64`, Mach-O, XNU) |
|---|---|---|
| Dynamic linker (`PT_INTERP` versus `LC_LOAD_DYLINKER`) | Nix-owned `/nix/store/.../ld-linux.so`, which blocks relocation unless the kernel or a wrapper intervenes. | Fixed system `/usr/lib/dyld`, which is already location-independent on every host. XNU (the macOS kernel) kills binaries that change `LC_LOAD_DYLINKER`. |
| Relative library search | `DT_RUNPATH` with `$ORIGIN` (executable directory token). | `LC_LOAD_DYLIB` and `LC_RPATH` with `@loader_path` (loading image directory token), supported natively by `dyld`. |
| Header-embedded loader environment | No built-in ELF equivalent. | `LC_DYLD_ENVIRONMENT` (load command `0x27`) lets a Mach-O header set `DYLD_LIBRARY_PATH=@loader_path/...` before `dyld` loads libraries. |
| Code signing and W^X enforcement | Optional on standard distributions. | Mandatory ad-hoc signing on `arm64` (`SIGKILL` if unsigned) and strict W^X blocking `mprotect` on signed `__TEXT` code pages. |
| Kernel exec hooks (`binfmt_misc`, eBPF) | Linux 7.3 BPF-backed `binfmt_misc` (`B`, `L`, and `T` flags). | None. XNU is closed, SIP (System Integrity Protection) is enabled, and Endpoint Security requires root plus an Apple entitlement and cannot rewrite interpreters. |
| Unprivileged mount namespaces | `CLONE_NEWUSER` and `CLONE_NEWNS` bind mounts. | None. `/etc/synthetic.conf` (which Nix uses to create `/nix`) is root-only and system-wide. |
| `#!` shebang behavior | No native `$ORIGIN` (solved via Linux 7.3 BPF); allows 5 levels of `#!` recursion. | No `$ORIGIN` or `@loader_path` expansion (`ENOENT`); XNU forbids recursive `#!` (`ENOEXEC`). |

Reading: macOS eliminates Linux's hardest binary problem (`PT_INTERP`), leaving `#!` scripts and hardcoded `/nix/store` data strings as the only remaining gaps.

## Experiment Repositories and Verification Method

Every experiment repository is self-contained and runs two test tiers on this host (`macOS 27.2.1`, `Darwin 27.2.0`, Apple Silicon `arm64`, SIP enabled, `Nix 2.31.6`):

1. **Synthetic fixture (`synthetic/run_synthetic.sh`):** Builds a small C executable, shared `.dylib`, and `#!` script in a temporary store tree, moves them, and deletes the original store before running. Requires only Xcode Command Line Tools.
2. **Real `/nix/store` closure fixture (`real-nix/run_real_nix.sh`):** Copies real `jq-1.8.1-bin` (with transitive `libjq.1.dylib` and `libonig.5.dylib`) and `bash-interactive-5.3p3` (with `libreadline`, `libhistory`, `libncursesw`, `libiconv`, `libcharset`, and 28 `libiconv/lib/i18n` plugins) out of `/nix/store`. Every check runs inside `sandbox-exec` (the macOS Seatbelt sandbox CLI) denying both `file-read*` and `process-exec*` on `/nix/store`, and checks `DYLD_PRINT_LIBRARIES=1` to assert `real_nix_store_loads=0`.

The table below lists all five repositories, what Linux proposal each investigates, and its observed verdict on macOS.

| # | Repository | Evaluation track | Linux and Nix inspiration | Observed verdict on macOS `arm64` |
|---|---|---|---|---|
| 1 | [`smorinlabs/mac-relocatable-nix-macho-rpath`](https://github.com/smorinlabs/mac-relocatable-nix-macho-rpath) | Viable macOS mechanism | Farid's `$ORIGIN` `RUNPATH` (`NixOS/nixpkgs#534339`) | **Pass for all Mach-O binaries and `.dylib`s** (all 44 real Mach-O files relocated; `0` `/nix/store` loads). Does not fix `#!` scripts or hardcoded data strings. |
| 2 | [`smorinlabs/mac-relocatable-nix-launcher`](https://github.com/smorinlabs/mac-relocatable-nix-launcher) | Viable macOS mechanism | TacoSprint `alurm/relocatable-nix` launchers | **Pass for unpatched binaries and `#!` scripts** (11 entrypoints wrapped; `0` `/nix/store` loads; restores recursive `#!` on XNU). Flat `.reloc-libs` symlink farm risks soname collisions and leaks `DYLD_LIBRARY_PATH` to non-SIP children. |
| 3 | [`smorinlabs/mac-relocatable-nix-dyld-interpose`](https://github.com/smorinlabs/mac-relocatable-nix-dyld-interpose) | Viable macOS mechanism | Linux namespace and `PRoot` virtualization analog | **Pass for hardcoded `/nix/store` data files, `dlopen`, and `execve`** inside non-SIP processes. Cannot handle initial `LC_LOAD_DYLIB` alone and is stripped by SIP binaries such as `/bin/sh`. |
| 4 | [`smorinlabs/mac-relocatable-nix-wrap-buddy`](https://github.com/smorinlabs/mac-relocatable-nix-wrap-buddy) | Both tracks (Linux proposal tested on macOS) | Mic92's `wrap-buddy` and Farid's ELF entry-point analysis | **Literal Linux `wrap-buddy` blocked** (`LC_LOAD_DYLINKER` strip gives `SIGKILL`; `mprotect` on `__TEXT` gives `EACCES`). **Mach-O `LC_DYLD_ENVIRONMENT` injection passes** on unmodified real `jq` and `bash` (2 executables patched, 0 `.dylib`s touched, survives SIP `/bin/sh` parents). |
| 5 | [`smorinlabs/mac-relocatable-nix-xnu-probes`](https://github.com/smorinlabs/mac-relocatable-nix-xnu-probes) | Newest Linux proposals tested on macOS | Linux 7.3 BPF `binfmt_misc` and direct kernel `$ORIGIN` RFCs | **Hard kernel wall on XNU** (`ENOENT` on `#!$ORIGIN`, `ENOEXEC` on recursive `#!`, `SIGKILL` on alternate `dyld`, no `binfmt_misc`/BPF). **Two-line `#!/bin/sh` trampoline passes** as a pure-text stock-XNU workaround for `#!` scripts. |

Reading: all five repositories exit `0` when verified together (`PASS=5 FAIL=0`), proving both which mechanisms succeed on stock macOS and exactly where XNU and Apple Silicon enforce hard walls.

## Comparative Results Matrix

The matrix below answers how each working macOS mechanism compares across the requirements of Farid Zakaria's newest proposal (*One store, two frontends*: a self-contained, hash-preserving closure tree that runs without host setup or environment variables). Detailed logs live in [`RESULTS.md`](./RESULTS.md).

| Requirement | Exp 1: `@loader_path` / `@rpath` | Exp 2: Mach-O Launcher (full) | Exp 3: `DYLD_INSERT_LIBRARIES` | Exp 4: `LC_DYLD_ENVIRONMENT` | Exp 5: `#!/bin/sh` Trampoline (with Exp 1) |
|---|---|---|---|---|---|
| Works on stock SIP-enabled macOS without root | Yes | Yes | Yes | Yes | Yes |
| Real `jq` and `bash` pass with `/nix/store` blocked by Seatbelt | Pass (`0` store loads) | Pass (`0` store loads) | Pass (requires `DYLD_LIBRARY_PATH`) | Pass (`0` store loads) | Pass (`0` store loads) |
| Zero edits to `LC_LOAD_DYLIB` and transitive `.dylib`s | No (44 files rewritten) | Yes (`0` Mach-O edits) | Yes (`0` Mach-O edits) | Yes (2 executables edited) | No (uses Exp 1 for binaries) |
| Avoids flat `.dylib` filename collisions | Yes | No (flat `.reloc-libs`) | No (if paired with flat farm) | No (flat `.reloc-libs`) | Yes |
| Preserves 32-character Nix store hashes | Yes | Yes | Yes | Yes | Yes |
| Exact `_NSGetExecutablePath()` and `argv[0]` | Yes | `argv[0]` yes; exe is `.foo.real` | Yes | Yes | Yes (for binaries) |
| Relocates `#!` scripts | No (`ENOENT` or `EPERM`) | Yes | Only inside interposed subtree | No | Yes |
| Supports recursive `#!` pointing at relocated script | No | Yes (Mach-O binary) | No | No | No (`ENOEXEC`) |
| Fixes hardcoded `/nix/store` data, `dlopen`, and `execve` | No | No | Yes (non-SIP, `libSystem` only) | No | No |
| Survives SIP parent (`/bin/sh` calling relocated binary) | Yes | Yes (launcher re-sets env) | No (SIP strips env) | Yes (header-embedded) | Yes |
| Fits Farid's *One store, two frontends* (pure self-contained shape) | **Best for binaries** | **Best for scripts (`--scripts-only --no-lib-farm`)** | No (requires env vars) | Partial (needs farm unless per-dep rpaths listed) | **Good for leaf scripts** |

Reading: no single mechanism covers every row, but combining Experiment 1 for Mach-O binaries with Experiment 2 (`--scripts-only --no-lib-farm`) for `#!` scripts satisfies every requirement for a pure, self-contained relocatable Nix closure on stock macOS.

## What Seems Most Promising on macOS

The architecture diagram below shows the most promising macOS design distilled from all five experiments—and why it matches Farid Zakaria's *One store, two frontends* vision on stock macOS without waiting for any OS kernel changes.

```text
<any-root>/nix/store/   (host /nix/store, ~/store, or Buck2/Bazel remote worker tree)
├── <hash>-libonig/lib/libonig.5.dylib            [Exp 1: LC_ID_DYLIB = @loader_path/libonig.5.dylib]
├── <hash>-jq/lib/libjq.1.dylib                   [Exp 1: dep = @loader_path/../../<hash>-libonig/lib/libonig.5.dylib]
├── <hash>-jq-bin/bin/jq                          [Exp 1: deps = @loader_path/../../<hash>-{jq,libonig}/lib/...]
├── <hash>-bash/bin/bash                          [Exp 1: deps = @loader_path/../../<hash>-{readline,ncurses,iconv}/lib/...]
└── <hash>-tool/bin/
    ├── my-script                                 [Exp 2 (--scripts-only --no-lib-farm): 34 KB Mach-O launcher]
    ├── .my-script.reloc                          [mode=script, target=.my-script.real, interp=../../<hash>-bash/bin/bash]
    └── .my-script.real                           [original script body; no DYLD_* env vars required]
```

Reading:

1. **Compiled binaries and `.dylib`s use Experiment 1 (`@loader_path`):** Because `/usr/lib/dyld` is already fixed on macOS, `@loader_path` achieves the full equivalent of Linux's `$ORIGIN` `RUNPATH` plus Linux 7.3 BPF `PT_INTERP` substitution on stock macOS today. It avoids `.dylib` filename collisions, keeps `_NSGetExecutablePath()` and `argv[0]` exact, survives SIP parents, preserves every 32-character Nix store hash for garbage collection and REAPI digests, and benefits from Apple's `install_name_tool` automatically regenerating ad-hoc `arm64` signatures.
2. **`#!` scripts use Experiment 2 (`--scripts-only --no-lib-farm`) or Experiment 5's `#!/bin/sh` trampoline:** Using a compiled Mach-O launcher only for `#!` scripts eliminates both `DYLD_LIBRARY_PATH` and the flat `.reloc-libs` symlink farm, while restoring recursive `#!` support that XNU otherwise blocks with `ENOEXEC`. For simple leaf scripts that are never used as `#!` interpreters, Experiment 5's two-line `#!/bin/sh` trampoline needs zero compiled wrappers.
3. **Hardcoded `/nix/store` data strings:** Follow Farid's `relocatable = true` roadmap by patching packages to look up data relative to `_NSGetExecutablePath()`, `$(dirname "$0")`, or Python `__file__`. Keep **Experiment 3 (`DYLD_INSERT_LIBRARIES`)** only as an escape hatch for legacy non-SIP binaries that cannot be patched, and **Experiment 4 (`LC_DYLD_ENVIRONMENT`)** only when patching precompiled binaries whose `LC_LOAD_DYLIB` entries cannot be rewritten.

## Scope Limits and What Was Not Tested

- **Closure scale:** Real-Nix runs covered the `jq-1.8.1-bin` and `bash-interactive-5.3p3` closures (44 Mach-O files total). Larger closures such as Python, LLVM/Clang, Rust, or Nix's Darwin `cc-wrapper` were not tested and are the natural next validation step.
- **Host architecture and signing:** All measurements ran on Apple Silicon (`arm64`, `macOS 27.2.1`, SIP enabled). Intel (`x86_64`) macOS, Developer ID signed apps with Hardened Runtime, and raw-syscall Go binaries under `DYLD_INSERT_LIBRARIES` were not tested.
- **Buck2/Bazel end-to-end worker:** This series proved closure relocation under Seatbelt isolation on macOS; wiring a relocated macOS closure into a live Buck2 or NativeLink remote worker remains future work.

## Reproducing All Five Experiments

Prerequisites: clone all five sibling repositories beside this meta-repository under the same parent directory on an Apple Silicon Mac with Xcode Command Line Tools (and Nix with `jq` and `bash-interactive` in `/nix/store` for the real-closure tier).

Run the unified verification sweep:

```bash
./run_all_experiments.sh
```

How success is observed: each repository prints `[PASS] <repo-name>`, and the final line reports `Summary: PASS=5 FAIL=0` with exit status `0`.

## References

See [`REFERENCES.md`](./REFERENCES.md) for the complete annotated index of Farid Zakaria's blog posts, DEFCON 34 / Nix Vegas talk and slides, TacoSprint 2026 retrospective and paper, Linux 7.3 mailing list threads, Nixpkgs and systemd PRs, LWN and KernelNewbies coverage, Discourse discussions, and related terminology.
