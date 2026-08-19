# nixcfg — multi-host NixOS security research lab

## What this is

A single flake managing four machines for phone/device security research:

- **hub** (flake attr `"phone-lab"`, `networking.hostName = "phone-lab"`) —
  bare-metal Hyprland GUI desktop on a **30G internal disk**. Also the
  libvirt/QEMU host for the three guests below. Disk space is chronically
  tight here — see "Disk discipline" below before adding packages.
- **frpbox** — MediaTek flashing/recovery. Text-based, no desktop.
- **iosbox** — iOS device analysis. Text-based.
- **forensicsbox** — disk/file forensics. Text-based.

frpbox/iosbox/forensicsbox run as **libvirt VMs on hub**, each with a
*physical* external USB sdcard passed straight through as a block device
and bind-mounted onto `/nix/store` inside the guest (see
`modules/sdcard-store.nix`). This keeps their package closures off hub's
internal disk entirely. hub itself currently has no sdcard-store — it's
still fighting for space on the internal 30G, which is a known open
problem, not a design choice.

## Repo layout

```
flake.nix                  nixosConfigurations, one per host
modules/
  common.nix                every host: nix settings, gc, locale, base hardening
  sdcard-store.nix           the bind-mount pattern; parameterized by sdcardStore.uuid
  hyprland-desktop.nix        GUI stack, hub only
  libvirt-host.nix             libvirtd/virt-manager, hub only
  mtkclient.nix                vendored MediaTek toolchain (bkerler/mtkclient), frpbox only
hosts/<name>/
  configuration.nix            what's unique to that machine
  hardware-configuration.nix    machine-specific, NEVER hand-write, see below
docs/vm-setup.md               virt-install / USB+disk passthrough walkthrough
secrets/<name>.hash            password hashes, gitignored, generated per "Secrets" below
```

## Non-negotiable convention

**The flake attribute name in `flake.nix` MUST exactly equal that host's
`networking.hostName`.** The `rebuild`/`update` aliases in `common.nix`
build `--flake .#$(hostname)`. If these two drift apart, that alias
silently points at a flake attribute that doesn't exist and every rebuild
fails with a confusing "flake does not provide attribute" error listing
three candidate paths. This has already happened twice in this project's
history (hub was briefly `hub` vs hostname `phone-lab`; frp/ios/forensics
were briefly `frp`/`ios`/`forensics` vs hostnames `frpbox`/`iosbox`/
`forensicsbox`). Check both match before debugging anything else if a
rebuild claims a missing attribute.

## Operational lessons (read before touching this repo)

- **This repo is a git checkout at `/etc/nixos` on each real machine.**
  Flakes evaluate the **git index**, not the working directory. Any edit —
  yours, a script's, a `sed`, a `tee` — must be followed by
  `git -C /etc/nixos add -A` before a rebuild will see it. `git status`
  showing files under "not staged" means the rebuild is building something
  other than what's currently on disk. Always run `git status` after
  editing and before rebuilding; it should say "nothing to commit, working
  tree clean" (post-`add`) before you proceed.
- **Verify every edit actually landed before moving on.** A `sed -i` with
  a pattern that doesn't match the file silently does nothing — no error,
  no warning, just no-op. This cost significant time twice in this
  project (an `opencode` package-list edit that silently never applied,
  and stray flake-parts-experiment fragments that survived a supposed
  overwrite). After any edit: `grep` for what you just added/removed and
  confirm the output looks right before rebuilding.
- **Verify every "successful" rebuild by actually testing the thing.**
  Scrollback that looks clean isn't proof. After a rebuild that's meant to
  add or fix a command: `which <cmd>` and `<cmd> --version`, not just
  eyeballing the build log. Exit codes matter: check `echo $?` after a
  rebuild if the output is ambiguous — `137` means OOM-killed (SIGKILL),
  not a config error, and needs a completely different fix (memory/swap),
  not more config debugging.
- **Non-nixpkgs flake inputs need `inputs.nixpkgs.follows = "nixpkgs";`
  set explicitly**, or they drag in a second full copy of nixpkgs to
  evaluate, which is expensive enough to OOM-kill a rebuild on a
  memory-constrained host. This is what happened adding the `opencode`
  input — fixed by pinning it to follow the flake's own nixpkgs.
- **nixpkgs 26.05 replaced `nixpkgs.config.allowBroken` with a per-package
  `problems.handlers` mechanism.** `allowBroken = true` no longer exists as
  a blanket toggle. Broken-package errors name the exact handler needed;
  add it to `nixpkgs.config.problems.handlers` in `common.nix`, keyed by
  the package's `pname` (not its full store name).
- **`boot.initrd.systemd.enable` is default `true` as of 26.05** (used to
  require opting in). `sdcard-store.nix` still sets it explicitly — that's
  intentional belt-and-suspenders, not a bug, in case the default changes
  again.
- **Password hashes: always pipe, never type into a redirect.** The
  correct pattern is:
  ```bash
  nix run nixpkgs#openssl -- passwd -6 | tail -1 > secrets/<name>.hash
  chmod 600 secrets/<name>.hash
  ```
  Typing a password directly at a `read -s` prompt that then gets written
  "as the hash" has actually happened in this project and produced a
  plaintext password in the hash file — silent, no error, breaks login.
  Always `cat` the resulting file after and confirm it starts with `$6$`.
- **Never let `secrets/` files end up tracked in git.** At one point
  `secrets/sakura.hash` was committed. Because Nix copies the flake source
  from the git index, a root-owned `chmod 600` hash inside the index made
  **every** flake eval fail as a non-root user with a baffling
  `error: opening file '/etc/nixos/secrets/sakura.hash': Permission denied`
  — even `nix eval .#description` (a static string). If that error ever
  reappears, check `git ls-files | grep secrets` first. There's now a
  `.gitignore` covering `secrets/`; never `git add -f` anything under it.
- **libvirt's `default` storage pool and `default` network do NOT
  auto-initialize on NixOS** the way they might on other distros, even
  with `virtualisation.libvirtd.enable = true`. One-time setup per hub
  install:
  ```bash
  sudo virsh --connect qemu:///system pool-define-as default dir --target /var/lib/libvirt/images
  sudo virsh --connect qemu:///system pool-autostart default
  sudo virsh --connect qemu:///system pool-start default
  sudo virsh --connect qemu:///system net-start default
  sudo virsh --connect qemu:///system net-autostart default
  ```
  Always use `sudo virsh --connect qemu:///system ...` explicitly — a bare
  `virsh` can default to the session (`qemu:///session`) instance, a
  completely separate namespace, making a correctly-created pool/network
  look like it doesn't exist.
- **`virt-install` defaults to legacy BIOS.** Every guest here uses
  `systemd-boot`, which needs UEFI. If a VM hangs at "Booting from Hard
  Disk..." after install, or its `systemd-boot` menu is empty, the fix is
  `sudo virt-xml --connect qemu:///system <name> --edit --boot firmware=efi`
  — if this is done *after* an install already ran under BIOS, the ESP
  needs re-populating: remount the guest's existing partitions (don't
  reformat) and re-run `nixos-install` under the now-correct firmware.
- **Identify passthrough devices with certainty before wiring them into
  `virt-install`.** `lsblk -o NAME,MOUNTPOINT,SIZE,TRAN,RM,MODEL` plus
  `findmnt /` first, every time. hub's own internal disk is
  `mmcblk0`/`mmcblk0p1`(`/boot`)/`mmcblk0p2`(`/`) — an eMMC device, which
  looks superficially similar to an SD card and must never be passed to a
  guest. The actual external USB sdcard shows up as `sda`/`by-id/usb-*`.
  Confirm the UUID matches what's already in the target host's
  `sdcardStore.uuid` before trusting a device name.
- **QEMU/KVM guest creation needs real memory headroom on hub at launch
  time**, or `virt-install` fails with "cannot set up guest memory...
  Cannot allocate memory" even when `free -h` looks fine. hub has 2G of
  swap for exactly this (`swapDevices` in `hosts/hub/configuration.nix`).
  If a guest's own in-VM install hangs (not hub's launch, the guest's
  `nixos-install` itself), that's usually the *guest's* RAM being too
  small for flake evaluation — bump `--memory` for the install, then
  scale back down afterward for a text-based guest's normal footprint.
- **Live installer ISOs don't have flakes enabled by default.** Run
  `export NIX_CONFIG="experimental-features = nix-command flakes"` first
  thing in any installer shell before other `nix` commands.
- **Live installer ISOs also usually lack `sqlite3`, `openssl`, etc.** Use
  `nix run nixpkgs#<pkg> -- ...` to grab a tool for one command rather
  than assuming it's present.
- **`init=` parameter is required on the kernel cmdline** for NixOS direct
  kernel boot. `initrd-find-nixos-closure.service` parses `/proc/cmdline`
  for `init=` to determine which NixOS closure to boot into. Without it,
  initrd drops to emergency mode. The full boot entry:
  `console=ttyS0,115200n8 root=fstab loglevel=4 lsm=landlock,yama,bpf init=<closure>/init`
- **mtkclient binary is named `mtk`, not `mtkclient`**. Available at
  `/run/current-system/sw/bin/mtk`. The `dontCheckRuntimeDeps = true`
  override is needed (removes pyside6/shiboken6/mfusepy runtime checks).
- **Direct kernel boot is more reliable than OVMF for initial VM bring-up.**
  OVMF's fresh NVRAM template lacks boot entries and can get stuck at the
  TianoCore splash. Use QEMU directly with `-kernel`, `-initrd`, `-append`
  to bypass UEFI. Libvirt can then run the same kernel+initrd with
  `--kernel`/`--initrd`/`--append` in the domain XML.
- **NBD devices can develop qcow2 cluster corruption.** If partition reads
  via `/dev/nbd0p1` or `/dev/nbd1p1` fail with I/O errors, the qcow2
  cluster mapping for that region is damaged. Use `qemu-img dd` to read/write
  at the qcow2 layer instead. NBD module unload may also fail (`rmmod nbd:
  Module nbd is in use`).
- **Libvirt PTY serial console doesn't forward data.** Even though QEMU
  receives the PTY assignment, no bytes reach the slave side. Verified with
  Python `select()` + raw termios — 0 bytes. SSH works as workaround for
  interactive access. `-serial file:` works for log capture. Consider
  `<serial type="unix">` or `<serial type="file">` for libvirt domains.

## Disk discipline (hub specifically)

hub's 30G internal disk has run out of space multiple times during this
project's development — this is an ongoing constraint, not a solved
problem. Before adding anything to `hosts/hub/configuration.nix`'s
`environment.systemPackages`:

- Prefer the existing `pentest-shell` pattern (`nix shell nixpkgs#...`,
  defined in `hosts/hub/configuration.nix`'s `interactiveShellInit`) for
  tools used occasionally rather than daily — these don't sit permanently
  in the closure.
- Check `df -h /` and `du -sh /nix/store` before and after any large
  addition.
- `sudo nix-collect-garbage -d` clears old generations; Docker images are
  NOT touched by this and are usually the actual biggest consumer —
  `docker system df` / `docker system prune -af --volumes`.
- Giving hub its own external sdcard-store (like the three VM guests
  already have) would solve this properly and has been discussed but not
  yet implemented — worth prioritizing if disk pressure keeps recurring.

## Current state (update this section as things change)

- **hub**: fully installed and working. Hyprland, libvirt, Docker,
  opencode (via `dan-online/opencode-nix` overlay), full Android RE
  toolchain (`apktool`/`jadx`/`frida-tools`/`androguard`/etc.), MTK udev
  rule for direct USB device access.
- **frpbox**: fully operational. UEFI configured (`firmware="efi"` in domain
  XML, OVMF TianoCore initializes but firmware handoff uses the direct kernel
  boot path with `init=<closure>/init` on the kernel cmdline as fallback). VM
  `frp` on hub (4G/2vCPU), sdcard (`e104fce5`) passed through as `vdb` with
  `/nix/store` and `/mnt/sdcard` bind-mounted. SSH works
  (`frp@192.168.122.181`), `mtk` command available (binary name is `mtk`,
  not `mtkclient`), `/nix/store` 7.5G used. Root password set,
  `boot.initrd.systemd.emergencyAccess = true`. UEFI/systemd-boot: OVMF
  initializes but firmware handoff falls back to direct kernel boot; the
  `init=` parameter on the kernel cmdline is required for NixOS to find the
  correct closure. Libvirt PTY serial console doesn't forward data (SSH works
  as interactive access). NBD devices (nbd0, nbd1) have I/O errors — only
  `qemu-img dd` can read the qcow2.
- **iosbox / forensicsbox**: defined in the flake, no VM created yet.
  `docs/vm-setup.md` has the walkthrough, updated with the lessons above.

## Verification checklist before considering any change "done"

1. `grep` for the specific thing you changed — confirm it's actually there.
2. `git -C /etc/nixos add -A && git -C /etc/nixos status` — must be clean.
3. `sudo nixos-rebuild switch --flake /etc/nixos#<host>` — let it finish,
   check `echo $?` if the output is ambiguous.
4. Actually exercise the thing that changed (`which`, `--version`, launch
   it, check `df -h` on the relevant mount, whatever's appropriate) —
   don't infer success from build output alone.
