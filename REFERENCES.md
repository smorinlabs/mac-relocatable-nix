# References

Curated index of Farid Zakaria's (`fzakaria`) relocatable-Nix work, upstream kernel and Nixpkgs contributions, TacoSprint 2026 collaborator experiments, press coverage, community threads, and related terminology.

## 1. Farid Zakaria's Blog Posts & Write-Ups

- [**Relocatable Derivations**](https://fzakaria.com/2026/06/08/relocatable-derivations) (Jun 8, 2026) — Generalizes [`guix-transfer`](https://github.com/fzakaria/guix-transfer) (after a suggestion from `@tomberek`) to rewrite `.drv` build graphs across store prefixes/realms (plan-based deployment).
- [**Nix needs relocatable binaries**](https://fzakaria.com/2026/06/21/nix-needs-relocatable-binaries) (Jun 21, 2026) — TacoSprint 2026 problem statement and proposal: why changing Nix's store prefix without mount namespaces breaks `cache.nixos.org`, how `$ORIGIN` works in `RUNPATH`, and why `PT_INTERP` and `#!` shebangs are the kernel blockers.
- [**Hijacking ELF entry points for NixOS compatibility or WTF is wrap-buddy?**](https://fzakaria.com/2026/06/22/hijacking-elf-entry-points-for-nixos-compatibility-or-wtf-is-wrap-buddy) (Jun 22, 2026) — Mid-sprint progress update linking his LKML RFC, `NixOS/nixpkgs#534339`, his 2022 Discourse `$ORIGIN` comment, and dissecting Mic92's [`wrap-buddy`](https://github.com/Mic92/wrap-buddy).
- [**A TacoSprint 2026 Retrospective**](https://fzakaria.com/2026/06/29/a-tacosprint-2026-retrospective) (Jun 29, 2026) & trip-report PDF [**Attention, Nix and Tacos Is All You Need**](https://fzakaria.com/assets/pdfs/Attention_Nix_and_Tacos_is_All_You_Need.pdf) (co-authored with Alan Urmancheev).
- [**Linux kernel will support `$ORIGIN`, sort of**](https://fzakaria.com/2026/07/20/linux-kernel-will-support-origin-sort-of) (Jul 20, 2026) — Details the LKML collaboration with Linux VFS maintainer Christian Brauner (and John Ericson) leading to BPF-backed `binfmt_misc` and the `L` loader-substitution flag.
- [**DEFCON34 wrap-up**](https://fzakaria.com/2026/08/16/defcon34-wrap-up) (Aug 16, 2026) — Recap of his three Nix Vegas @ DEFCON 34 talks.
- [**One store, two frontends**](https://fzakaria.com/2026/10/17/one-store-two-frontends) (Oct 17, 2026) — Proof of concept shipping relocatable Nix GCC closures as Buck2 tree artifacts to a Linux 7.3 NativeLink remote worker (with no `/nix/store` GCC) and substituting outputs back into Nix by REAPI content digest.

## 2. Talk & Slides

- **Relocatable Nix Binaries** (Nix Vegas @ DEFCON 34, Aug 2026):
  - [YouTube Video](https://www.youtube.com/watch?v=jeLJ5ObNKDg)
  - [Slides PDF](https://fzakaria.com/assets/pdfs/Relocatable_Nix_Binaries.pdf)
  - [Event Page](https://cfp.nix.vegas/2026/talk/SRRBTB/)
  - [All Talks & Publications (`fzakaria.com/talks`)](https://fzakaria.com/talks)

## 3. Upstream Linux Kernel, Nixpkgs, systemd, & Code

### Linux Kernel (Merged in Linux 7.3)
- Farid's initial VFS `$ORIGIN` RFC (Jun 22, 2026): [lore.kernel.org thread](https://lore.kernel.org/all/20260622043934.179879-1-farid.m.zakaria@gmail.com/) and [John Ericson's reply](https://lore.kernel.org/all/24420045-a6eb-4999-ab19-1e344eaba8a4@app.fastmail.com/)
- Christian Brauner's BPF `binfmt_misc` series:
  - [v2 series](https://lore.kernel.org/linux-fsdevel/20260711-binfmt-misc-bpf-v2-v2-0-d6591ceaf207@gmail.com/) ([Nix `$ORIGIN` example](https://lore.kernel.org/linux-fsdevel/20260711-binfmt-misc-bpf-v2-v2-5-d6591ceaf207@gmail.com/))
  - [Follow-up thread](https://lore.kernel.org/linux-fsdevel/20260716-wacholderbeere-zahlt-beraten-e872c3a4f59b@brauner/T/#ma8bbf0640f3154d76e1fd4607c61507b72609c6a)
  - [`PT_INTERP` loader substitution (`L`) & transparent (`T`) series](https://lore.kernel.org/linux-fsdevel/20260720-work-bpf-binfmt_misc-ptinterp-v1-0-ddb76c9a508e@kernel.org/T/#m5c7c7cbf4e19d2f045a69f5a1284220d6c35d88c)
- Official kernel documentation: [binfmt_misc — BPF-backed handlers](https://docs.kernel.org/admin-guide/binfmt-misc.html#bpf-backed-handlers)

### Nixpkgs & systemd Pull Requests (by `fzakaria`)
- Build half: [`NixOS/nixpkgs#534339`](https://github.com/NixOS/nixpkgs/pull/534339) — *auto-patchelf & patchelf: add options to generate relative RPATHs (`$ORIGIN`)* (opened Jun 22, 2026)
- Runtime half: [`NixOS/nixpkgs#587965`](https://github.com/NixOS/nixpkgs/pull/587965) — *nixos/binfmt: add relocatable executable support* (opened Nov 14, 2026)
- systemd plumbing: [`systemd/systemd#44830`](https://github.com/systemd/systemd/pull/44830) — *binfmt: register BPF handlers from binfmt.d* (opened Nov 15, 2026)

### Gists & Related Repositories
- [`shebang_origin.bpf.c`](https://gist.github.com/fzakaria/2e1e1c44fa488a951674f8761c672366) — eBPF `$ORIGIN` shebang handler
- [`qemu_aarch64_filter.bpf.c`](https://gist.github.com/fzakaria/bef27d2e21b0e36ffccda1cbf417b636) — eBPF `binfmt_misc` QEMU registration example
- [Kernel + eBPF selftest `flake.nix`](https://gist.github.com/fzakaria/0155e11a0882bd3d6e63f4070e7fac0c)
- [`fzakaria/guix-transfer`](https://github.com/fzakaria/guix-transfer) — Derivation prefix relocation
- Earlier ELF/linking groundwork: [`fzakaria/shrinkwrap`](https://github.com/fzakaria/shrinkwrap), [`fzakaria/nix-harden-needed`](https://github.com/fzakaria/nix-harden-needed), [`fzakaria/storeld`](https://github.com/fzakaria/storeld)
- [`Mic92/wrap-buddy`](https://github.com/Mic92/wrap-buddy) — Linux ELF entry-point stub loader

## 4. TacoSprint 2026 Collaborator Work

- Alan Urmancheev (`@alurm`):
  - [TacoSprint 2026: making Nix more relocatable, fixing shebangs and sending my first kernel patch](https://alurm.github.io/blog/2026-06-26-tacosprint.html) (Jun 26, 2026)
  - [`alurm/relocatable-shebangs`](https://github.com/alurm/relocatable-shebangs) — Linux kernel `#!${ORIGIN}/` patch + modified `patch-shebangs.sh`
  - [`alurm/relocatable-nix`](https://github.com/alurm/relocatable-nix) — Userspace self-locating launcher + `relocatableHook` nixpkgs overlay
  - [XNU `bsd/kern/kern_exec.c` recursive-shebang reference](https://github.com/apple/darwin-xnu/blob/2ff845c2e033bd0ff64b5b6aa6063a1f8f65aa32/bsd/kern/kern_exec.c#L559)

## 5. Coverage & Community Discussions

- **LWN.net:**
  - [binfmt_misc: transparent interpreters and PT_INTERP loader substitution](https://lwn.net/Articles/1083739/)
  - [Bringing BPF to binfmt_misc](https://lwn.net/Articles/1086947/)
- **Linux 7.3 Changelog & Press:**
  - [KernelNewbies — Linux 7.3 §1.6: More powerful binfmt_misc for sophisticated distros](https://kernelnewbies.org/Linux_7.3#More_powerful_binfmt_misc_for_sophisticated_distros)
  - [Phoronix: Linux 7.3 binfmt_misc](https://www.phoronix.com/news/Linux-7.3-binfmt-misc)
- **NixOS Discourse:**
  - [Making RUNPATH redundant for Nix — comment #12](https://discourse.nixos.org/t/making-runpath-redundant-for-nix/21631/12) (Nov 2022)
  - [Linux 7.3 brings 'More powerful binfmt_misc for sophisticated distros' (eg NixOS)](https://discourse.nixos.org/t/linux-7-3-brings-more-powerful-binfmt-misc-for-sophisticated-distros-eg-nixos/80623) (Oct 2026)
  - [Designing relocatable shebangs](https://discourse.nixos.org/t/designing-relocatable-shebangs/80755) (Oct–Nov 2026)
- **Upstream Nix Issues:**
  - [`NixOS/nix#9549`](https://github.com/NixOS/nix/issues/9549) — *Relocatable store objects*
- **Hacker News & Reddit:**
  - HN: [Linux kernel will support `$ORIGIN`, sort of](https://news.ycombinator.com/item?id=48988793), [Nix Needs Relocatable Binaries](https://news.ycombinator.com/item?id=48621786), [One [Nix] store, two front ends](https://news.ycombinator.com/item?id=50139109)
  - Reddit: [r/programming](https://www.reddit.com/r/programming/comments/1v2bwax/linux_kernel_will_support_origin_sort_of/), [r/NixOS](https://www.reddit.com/r/NixOS/comments/1vzap7t/is_it_possible_to_make_nix_entirely_portable/)

## 6. Terminology & Synonyms

Related terms used across Farid's writings and the broader packaging community:
- *Relocatable binaries / executables / derivations / shebangs / store objects*
- *Prefix-independent / location-independent / location-relative / position-independent packages*
- *Rootless Nix / alternate store prefix*
- *Self-locating launchers / portable closures / hermetic closure tree artifacts*
- *Programmable interpreter / `PT_INTERP` loader substitution*
- **False friend:** *"ELF relocations"* in Farid's 2024–2026 dynamic-linking papers (`MatR`, [`storeld`](https://github.com/fzakaria/storeld)) refers to load-time symbol/address fixups, not moving packages across directories.
