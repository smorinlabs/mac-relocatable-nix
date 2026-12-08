# Observed Experimental Results

Environment used for all runs:
- **Host:** Apple Silicon (`arm64`), **macOS 27.2.1** (`Darwin 27.2.0`, `xnu-13432.41.4`), SIP enabled (`csrutil status: enabled`)
- **Nix:** `nix (Nix) 2.31.6`, local `/nix/store` containing `jq-1.8.1-bin` (transitive closure: `libjq.1.dylib`, `libonig.5.dylib`) and `bash-interactive-5.3p3` (transitive closure: `libreadline`, `libhistory`, `libncursesw`, `libiconv`, `libcharset`, plus 28 `libiconv/lib/i18n/*.dylib` plugins)
- **Isolation oracle for real `/nix/store` runs:**
  ```scheme
  (version 1)(allow default)
  (deny file-read* (subpath "/nix/store"))
  (deny process-exec* (subpath "/nix/store"))
  ```
  combined with `DYLD_PRINT_LIBRARIES=1` asserting zero image loads from `/nix/store/`.

---

## Experiment 1: `mac-relocatable-nix-macho-rpath`

- **Baseline failure:** Unpatched synthetic binary aborted (`exit=134`) after deleting original store; unpatched copied `jq` aborted (`exit=134`) under Seatbelt blocking `/nix/store`.
- **`@loader_path` & `@rpath`:** Both direct `@loader_path/../../<hash>-dep/lib/...` and `@rpath/<lib>` + `LC_RPATH=@loader_path/../../<hash>-dep/lib` succeeded (`exit=0`) and preserved every 32-char Nix store hash in `otool -L` / `otool -l`.
- **Code signing nuance discovered empirically:** Apple's modern `install_name_tool` on macOS 27.2.1 automatically regenerated an ad-hoc signature (`flags=0x20002(adhoc,linker-signed)`). Explicitly stripping the signature (`codesign --remove-signature`) caused immediate kernel termination (`Killed: 9`, `exit=137`).
- **Real Nix closures:** Rewrote **44 Mach-O files** across `jq` + `bash` closures. Both `jq` and `bash` ran cleanly under Seatbelt with **`real_nix_store_loads=0`**.
- **Boundaries confirmed:** Baked data path remained broken (`baked_data_exists: no`); `#!` scripts failed (`exit=126` synthetic, `exit=71` under Seatbelt).

## Experiment 2: `mac-relocatable-nix-launcher`

- **Launcher footprint:** Single **34,528-byte** compiled Mach-O launcher (`reloc-launcher`) copied across entrypoints with tiny `.reloc` sidecar configs; zero target binary patching.
- **Synthetic + double move:** Unpatched `app` (still referencing deleted original store in `otool -L`) and `#!` script both ran (`exit=0`) via `DYLD_LIBRARY_PATH`, and continued working after a second `mv moved moved-again`.
- **Real Nix closures:** Linked **57 `.dylib` entries** into `.reloc-libs/` and wrapped **11 entrypoints** (`jq`, `bash`, `bashbug`, `demo.sh`, `ncurses` utils, `iconv`). Unpatched `jq` ran under Seatbelt with **`real_nix_store_loads=0`**; wrapped `demo.sh` invoked wrapped `jq` cleanly (`{"mode":"launcher","bash":"5.3.3(1)-release"}`).
- **SIP boundary:** `/bin/sh` stripped `DYLD_LIBRARY_PATH` (`DYLD=STRIPPED`), but invoking wrapped `jq` from inside `/bin/sh` re-injected `DYLD_LIBRARY_PATH` and succeeded (`survived`).
- **Bonus XNU win:** A nested `#!` script (`caller.sh -> #!demo.sh`) succeeded (`exit=0`) because `demo.sh` was replaced by a Mach-O launcher binary, bypassing XNU's prohibition on recursive `#!`.

## Experiment 3: `mac-relocatable-nix-dyld-interpose`

- **Synthetic baked paths:** Unmodified binary calling `access`/`stat`/`fopen`, `dlopen`, and `execv` on deleted original store paths failed all three without interposition and passed all three (`secret_setting=relocated-ok`, `loaded-via-interposed-dlopen`, `child_helper=ok`) with `DYLD_INSERT_LIBRARIES`.
- **Order-of-operations finding:** `DYLD_INSERT_LIBRARIES` **alone** (without `DYLD_LIBRARY_PATH` or `@loader_path`) failed on real `jq` (`exit=134`) because `dyld` loads `LC_LOAD_DYLIB` before `__DATA,__interpose` runs.
- **Real Nix closures:** Paired with `DYLD_LIBRARY_PATH` under Seatbelt denying `/nix/store` reads and execs, unmodified `bash` read hardcoded `/nix/store/<jq>/reloc-marker.txt` and executed hardcoded `/nix/store/<jq>/bin/jq`, outputting `{"marker":"hello-from-relocated-data-file"}`.
- **SIP & `#!` boundaries:** `/bin/sh` wiped both `DYLD_INSERT_LIBRARIES` and `DYLD_LIBRARY_PATH` (`INSERT=STRIPPED LIB=STRIPPED`). Raw interposed `execve` failed on `#!` scripts (`errno=1 / exit=126`, XNU kernel `#!` parser); enabling userspace `#!` rewrite (`NIX_RELOC_INTERPOSE_SHEBANG=1`) inside interposed `execve` succeeded (`shebang-worked`, `exit=0`) from inside an interposed parent.

## Experiment 4: `mac-relocatable-nix-wrap-buddy`

- **Probe 4A (`LC_LOAD_DYLINKER` removal):** Immediately terminated by XNU (`Killed: 9`, `exit=137`) — bypassing `/usr/lib/dyld` is blocked on `arm64` macOS.
- **Probe 4B (`mprotect` on `__TEXT`):** Both `mprotect(__TEXT, RWX)` and `mprotect(__TEXT, RW)` failed with `rc=-1 errno=13 (Permission denied)` — ruling out Linux `wrap-buddy`'s runtime `_start` restoration.
- **Probe 4C (non-self-modifying `LC_MAIN` trampoline):** Redirected `LC_MAIN.entryoff` (`0x840 -> 0x440`) through an injected ARM64 branch trampoline to `main` cleanly (`exit=0`), but `dyld` still evaluates `LC_LOAD_DYLIB` prior to `LC_MAIN`.
- **Probe 4D (`LC_DYLD_ENVIRONMENT` header injection):** Real Nix `jq` had **1,216B** and `bash` had **1,312B** of free Mach-O header pad (`-headerpad_max_install_names`). Injecting a **64-byte `LC_DYLD_ENVIRONMENT`** (`DYLD_LIBRARY_PATH=@loader_path/../../.reloc-libs`) into only those 2 executables (leaving all `LC_LOAD_DYLIB` entries and all `.dylib`s completely untouched) ran both under Seatbelt with **`real_nix_store_loads=0`**, preserved exact `argv[0]` and `_NSGetExecutablePath()`, and **survived invocation from SIP `/bin/sh`** (`from_sip_bin_sh=bypassed-cleanly`).

## Experiment 5: `mac-relocatable-nix-xnu-probes`

- **Probe 5A (`#!` token expansion):** `$ORIGIN`, `${ORIGIN}`, `@loader_path`, and `@executable_path` all failed raw `execve()` with `errno=2 (No such file or directory)`. Bare relative `#!` was strictly CWD-relative (`exited=0` from matching CWD, `errno=2` from another CWD).
- **Probe 5B (recursive `#!`):** 1-level `#!` exited `0`; 2-level `#!` failed raw `execve()` with `errno=8 (Exec format error)` (`ENOEXEC`).
- **Probe 5C (alternate `LC_LOAD_DYLINKER`):** `@loader_path/dyld` and `/tmp/fake_dyld` both terminated with `signaled=9 (Killed: 9)`.
- **Probe 5D & 5E (kernel surfaces):** No `/proc/sys/fs/binfmt_misc`, SIP enabled, unprivileged `chroot` -> `Operation not permitted`, `/etc/synthetic.conf` contains `nix` (root + system-wide only), Endpoint Security requires root + Apple entitlement and cannot rewrite interpreters.
- **Probe 5F & Real Nix matrix:** Raw `#!/nix/store/.../bin/bash` failed (`errno=1 Operation not permitted` under Seatbelt); `#!$ORIGIN/...` failed (`errno=2 ENOENT`); a 2-line pure-text `#!/bin/sh` relative trampoline calling `@loader_path`-relocated Nix `bash` + `jq` **passed** (`{"xnu_workaround":"sh-trampoline","bash":"5.3.3(1)-release"}`) from any CWD and across moves (while still failing recursive `#!` with `errno=8 ENOEXEC`).
