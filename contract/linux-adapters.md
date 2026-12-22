# Linux image adapters: engine requirements

Staging draft (step 3 of the ISO customizers plan), revision 2. What the
engine's image adapters must do with the `linux` part of `build.json`. From
Linny's review of the real ISO menus. Validation rules are in `errors.md`;
this file is about what a valid file makes the engine do. **Verified** means
read in the real ISOs or the upstream source; **Inferred** means expected but
not yet tested, and the H1 live test (Hyper-V Gen2 installs from rebuilt
ISOs) decides.

## Which stock entry is copied

- The adapter copies the stock **"Install"** entry (entry 0), never the stock
  default. AlmaLinux's default is entry 1, the media check (it adds
  `rd.live.check`), which must not be copied.
- **Debian:** the rewritten entry uses the **text installer**
  (`/install.amd/vmlinuz` and `/install.amd/initrd.gz` on netinst), and the
  preseed goes into **that** initrd. The graphical installer's initrd
  (`/install.amd/gtk/initrd.gz`) is not changed.
- **Debian BIOS menu:** "waits for Enter" (no `timeoutSeconds`) means the
  rewritten ISOLINUX menu leaves out `menu.cfg`'s speech-synthesis timeout
  and the `spkgtk` parts, which would otherwise start the speech-enabled
  installer after a delay.

## The kernel line

Order, for every rewritten entry:

1. the stock entry's arguments, kept as they are (append-only: the engine
   never removes or edits a stock word);
2. the engine's own arguments: `inst.ks=file:/ks.cfg` (AlmaLinux), then
   `publicKey.installerArg` when a key is passed;
3. `installerArgs`, in order;
4. Debian only: `---`, then `targetArgs` (default `["quiet"]`).

Because stock words stay, a build counters them by adding later words:

- AlmaLinux `quiet`: add for example `loglevel=7 rd.info
  systemd.show_status=1` (Inferred: later words win for these).
- Debian `vga=788`: add a later `vga=` word, such as `vga=normal`
  (Inferred: not yet tested which `vga=` the boot loader and kernel honour
  when there are two).

IPv6 `ip=` lines need `[` and `]`, which kernel words allow
(`ip=[2001:db8::3]::[2001:db8::1]:64:::none`; dracut, the NetworkManager
initrd parser and GRUB's command-line parser, Verified by Linny from
source).

## Answer file in the initrd

- **Debian:** `/preseed.cfg` in the initrd is read by debian-installer at
  start-up with **no** boot argument (Inferred, gating H1).
- **AlmaLinux:** `inst.ks=file:/ks.cfg` loads `/ks.cfg` from the initrd
  (Inferred, gating H1).
- If the Debian live test fails, the adapter adds `preseed/file=/preseed.cfg`
  to the kernel line; `preseed/file` is already a reserved word
  (`BJ-RESERVED-ARG`), so no build can collide with it.

## AlmaLinux volume ID

Every stock AlmaLinux menu hard-codes the source ISO's volume label, in
GRUB's `search -l` and in `inst.stage2=hd:LABEL=` (Verified by Linny). So
when `volumeId` differs from the source label, the engine replaces the old
label in **all three** `grub.cfg` files (BIOS, the ISO tree's
`/EFI/BOOT/grub.cfg`, and the copy in the appended EFI partition), whether
`boot` lists that menu or not: a stock menu left with the old label would no
longer find its own ISO. **Decided** in the revision 1 reviews (Linny's finding).

Debian images find the ISO by `.disk/id`, not by label, and are unaffected.

## Source releases that move

- **AlmaLinux:** an exact old release (say `10.1` once `10.3` is out) moves
  from the main mirrors to `vault.almalinux.org` (Inferred). A build pinned
  to an old `release` therefore needs `mirror` pointing at the vault, or the
  `sha256` form with an operator-supplied ISO.
- **Debian netboot-mini:** the mini ISO's kernel must match the kernel
  modules on the mirror. A pinned or old mini ISO (`sha256` form) stops
  installing after the next point release; the download form always fetches
  the suite's current one.

## Timeout

`timeoutSeconds` is at most 3599 for every build: ISOLINUX counts tenths of
a second up to 35996 (Linny). One limit for every `boot` list keeps the rule
independent of the firmware. **Decided** by DeBrA in revision 2 (the review
offered 3599 with `bios` only, or 3599 overall).
