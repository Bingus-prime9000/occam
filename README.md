# Occam

Only Core Components, Add More.

A Kiss Linux fork designed to be easier to get de-bloated.

Occam is a small Linux system: glibc, BusyBox, the KISS package manager, and
nothing you didn't ask for. The ISO is console only. You add the rest.

## Install

1. Write the ISO to a USB stick and boot it (UEFI or BIOS, 64-bit, Secure Boot off).
2. `wifi` lists networks, `wifi "Name"` connects. Wired just works.
3. `occam-install` puts Occam on a drive. **It erases that whole drive.**
4. After the reboot, run `doas occam fit` to build a kernel for your computer only.

## Graphics

Only Intel graphics have their own driver (`i915`). AMD, NVIDIA and the newest Intel
chips (Arc B-series, Core Ultra 200V and later) get basic graphics: one screen, one
resolution, no acceleration.

## Build the ISO

`build-iso.sh`, run as root on an Occam system, turns the clean system in `/occam`
into an ISO. The settings are at the top of the script. `iso.frag` is added to the
kernel's x86_64 defconfig to make the general kernel.

| File | What it does |
| --- | --- |
| `build-iso.sh` | builds the ISO and strips anything personal |
| `live/init` | finds the USB stick and starts the live system |
| `root/` | files added on top of the clean system |
| `repo/grub` | GRUB recipe that works on BIOS computers |
| `occam-fit` | builds a kernel for the computer it runs on |

Kernel source: https://cdn.kernel.org. Firmware: linux-firmware, licences in
`/usr/lib/firmware`.
