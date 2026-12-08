# Observed Experimental Results

This ledger records every empirical check executed across all five repositories in the `mac-relocatable-nix` series, separating directly observed host measurements from untested gaps.

## Verified Test Environment

- **Host:** Apple Silicon (`arm64`), **macOS 27.2.1** (`Darwin 27.2.0`, kernel `xnu-13432.41.4`, build `26B131`), System Integrity Protection enabled (`csrutil status: enabled`).
- **Nix installation:** `nix (Nix) 2.31.6` with local `/nix/store` closures for `jq-1.8.1-bin` (3 store paths: `jq`, `libjq.1.dylib`, `libonig.5.dylib`) and `bash-interactive-5.3p3` (4 store paths: `bash`, `libreadline`, `libhistory`, `libncursesw`, `libiconv`, `libcharset`, plus 28 `libiconv/lib/i18n/*.dylib` plugins).
- **Real-Nix isolation oracle:** Every real-closure check ran under `sandbox-exec` (the macOS Seatbelt sandbox CLI) with the profile below, denying both file reads and process execution under `/nix/store`, paired with `DYLD_PRINT_LIBRARIES=1` asserting zero image loads from `/nix/store/`.

```scheme
(version 1)(allow default)
(deny file-read* (subpath "/nix/store"))
(deny process-exec* (subpath "/nix/store"))
```

Reading: an earlier iteration denied only `file-read*`, which allowed XNU `execve()` to execute `/nix/store/.../bin/bash` via `process-exec*` whenever `DYLD_LIBRARY_PATH` supplied its libraries. Adding `(deny process-exec* (subpath "/nix/store"))` closed that gap across all five repositories.

---

## Experiment 1: `mac-relocatable-nix-macho-rpath`

- **Baseline failure:** Unpatched synthetic binary aborted (`exit=134`) after deleting the original store. Unpatched copied `jq` aborted (`exit=134`) under Seatbelt blocking `/nix/store`.
- **Direct `@loader_path` and `@rpath`:** Both direct `@loader_path/../../<hash>-dep/lib/...` and `@rpath/<lib>` plus `LC_RPATH=@loader_path/../../<hash>-dep/lib` exited `0` and preserved every 32-character Nix store hash in `otool -L` and `otool -l`.
- **Ad-hoc code signing behavior:** Running `install_name_tool` without an explicit `codesign` step still exited `0` because Apple's `install_name_tool` on macOS 27.2.1 regenerated an ad-hoc signature (`flags=0x20002(adhoc,linker-signed)`). Running `codesign --remove-signature` caused immediate kernel termination (`Killed: 9`, `exit=137`).
- **Real Nix closures:** Rewrote all 44 store-prefixed Mach-O executables and `.dylib` files across `jq` and `bash`. Both ran under Seatbelt with `real_nix_store_loads=0`.
- **Verified boundaries:** Baked data path remained broken (`baked_data_exists: no`). Shebang scripts failed (`exit=126` synthetic; `exit=71` under Seatbelt).

## Experiment 2: `mac-relocatable-nix-launcher`

- **Launcher footprint:** Single 34,528-byte (about 34 KB) compiled Mach-O launcher (`reloc-launcher`) paired with adjacent `.reloc` sidecar files; zero Mach-O edits to target binaries.
- **Synthetic and double move:** Unpatched `app` (whose `otool -L` still pointed to the deleted original store) and `#!` script both exited `0` via `DYLD_LIBRARY_PATH` and continued working after a second relocation (`mv moved moved-again`).
- **Real Nix closures:** Linked 57 `.dylib` entries into `.reloc-libs/` and wrapped 11 entrypoints (`jq`, `bash`, `bashbug`, `demo.sh`, `ncurses` binaries, and `iconv`). Unpatched `jq` ran under Seatbelt with `real_nix_store_loads=0`. Wrapped `demo.sh` invoked wrapped `bash` and piped into wrapped `jq` (`{"mode":"launcher","bash":"5.3.3(1)-release"}`).
- **SIP boundary:** `/bin/sh` stripped `DYLD_LIBRARY_PATH` (`DYLD=STRIPPED`), but invoking the wrapped `jq` launcher from inside `/bin/sh` re-injected `DYLD_LIBRARY_PATH` and printed `survived`.
- **Recursive `#!` bypass:** A nested `#!` script (`caller.sh` -> `#!demo.sh` -> `bash`) exited `0` because `demo.sh` was replaced by a real Mach-O binary.

## Experiment 3: `mac-relocatable-nix-dyld-interpose`

- **Synthetic baked paths:** Unmodified binary calling `access`, `stat`, `fopen`, `dlopen`, and `execv` on deleted original store paths failed all three without interposition and passed all three (`secret_setting=relocated-ok`, `loaded-via-interposed-dlopen`, `child_helper=ok`) with `DYLD_INSERT_LIBRARIES`.
- **Load-order boundary:** `DYLD_INSERT_LIBRARIES` alone (without `DYLD_LIBRARY_PATH` or `@loader_path`) failed on real `jq` (`exit=134`) because `dyld` resolves `LC_LOAD_DYLIB` before `__DATA,__interpose` hooks run.
- **Real Nix closures:** Paired with `DYLD_LIBRARY_PATH` under Seatbelt, unmodified `bash` read hardcoded `/nix/store/<jq>/reloc-marker.txt` and executed hardcoded `/nix/store/<jq>/bin/jq`, printing `{"marker":"hello-from-relocated-data-file"}`.
- **SIP and `#!` boundaries:** `/bin/sh` stripped both `DYLD_INSERT_LIBRARIES` and `DYLD_LIBRARY_PATH` (`INSERT=STRIPPED LIB=STRIPPED`). Raw interposed `execve` failed on `#!` scripts (`exit=126`, `Operation not permitted` in XNU's kernel `#!` parser). Enabling userspace `#!` rewriting (`NIX_RELOC_INTERPOSE_SHEBANG=1`) succeeded (`shebang-worked`, `exit=0`) when invoked from inside an interposed parent.

## Experiment 4: `mac-relocatable-nix-wrap-buddy`

- **Probe 4A (`LC_LOAD_DYLINKER` removal):** Immediately killed by XNU (`Killed: 9`, `exit=137`), proving `arm64` macOS refuses to bypass `/usr/lib/dyld`.
- **Probe 4B (`mprotect` on `__TEXT`):** Both `mprotect(__TEXT, RWX)` and `mprotect(__TEXT, RW)` returned `rc=-1 errno=13 (Permission denied)`, ruling out Linux `wrap-buddy`'s runtime `_start` restoration.
- **Probe 4C (non-self-modifying `LC_MAIN` trampoline):** Redirected `LC_MAIN.entryoff` (`0x840` to `0x440`) through an injected ARM64 branch trampoline into `main` (`exit=0`), though `dyld` still evaluates `LC_LOAD_DYLIB` before `LC_MAIN` executes.
- **Probe 4D (`LC_DYLD_ENVIRONMENT` injection):** Real Nix `jq` had 1,216 bytes and `bash` had 1,312 bytes of free Mach-O header padding. Injecting a 64-byte `LC_DYLD_ENVIRONMENT` load command (`DYLD_LIBRARY_PATH=@loader_path/../../.reloc-libs`, about 5 percent of free padding) into only those 2 top-level executables (0 of 42 `.dylib`s edited; `LC_LOAD_DYLIB` untouched) ran both under Seatbelt with `real_nix_store_loads=0`, preserved exact `argv[0]` and `_NSGetExecutablePath()`, and survived invocation from SIP `/bin/sh` (`from_sip_bin_sh=bypassed-cleanly`).

## Experiment 5: `mac-relocatable-nix-xnu-probes`

- **Probe 5A (`#!` token expansion):** `$ORIGIN`, `${ORIGIN}`, `@loader_path`, and `@executable_path` all failed raw `execve()` with `errno=2 (No such file or directory)`. Bare relative `#!` exited `0` only from the matching CWD and failed with `errno=2` from another CWD.
- **Probe 5B (recursive `#!`):** Single-level `#!` exited `0`; two-level `#!` failed raw `execve()` with `errno=8 (Exec format error)` (`ENOEXEC`).
- **Probe 5C (alternate `LC_LOAD_DYLINKER`):** `@loader_path/dyld` and `/tmp/fake_dyld` both died with `signaled=9 (Killed: 9)`.
- **Probe 5D and 5E (kernel surfaces):** No `/proc/sys/fs/binfmt_misc`, SIP enabled, unprivileged `chroot` returned `Operation not permitted`, `/etc/synthetic.conf` contained `nix` (system-wide, root-only), and Endpoint Security requires root plus an Apple entitlement and cannot rewrite interpreters.
- **Probe 5F and Real Nix matrix:** Raw `#!/nix/store/.../bin/bash` failed (`errno=1 Operation not permitted` under Seatbelt); `#!$ORIGIN/...` failed (`errno=2 ENOENT`); a two-line pure-text `#!/bin/sh` relative trampoline calling `@loader_path`-relocated Nix `bash` and `jq` passed (`{"xnu_workaround":"sh-trampoline","bash":"5.3.3(1)-release"}`) from any CWD and across moves, while still failing recursive `#!` with `errno=8 (Exec format error)`.

## Unified Sweep Result

Running `./run_all_experiments.sh` from the meta-repository verified all five repositories in sequence:

```text
[PASS] mac-relocatable-nix-macho-rpath
[PASS] mac-relocatable-nix-launcher
[PASS] mac-relocatable-nix-dyld-interpose
[PASS] mac-relocatable-nix-wrap-buddy
[PASS] mac-relocatable-nix-xnu-probes
Summary: PASS=5 FAIL=0
```

Reading: every synthetic fixture and every real `/nix/store` Seatbelt-isolated check passed with zero failures on the tested host.
