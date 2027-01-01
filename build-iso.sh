#!/bin/sh
# build-iso.sh: turn the clean system in /occam into a bootable ISO.
# Needs: squashfs-tools libisoburn mtools grub
R=${R:-/occam}                               # the clean system
V=${V:-7.3.9}
K=${K:-/sources/iso/linux-$V}                # the built general kernel
FW=${FW:-/sources/linux-firmware}            # where firmware is kept
B=${B:-/sources/iso/work}                    # scratch space
OUT=${OUT:-/sources/iso/occam-$(date +%Y.%m.%d)-x86_64.iso}
REPOS=${REPOS:-/var/repos}                    # recipes to ship: occam and community
TOOLS=${TOOLS:-/usr/bin}                     # where occam and occam-fit live
HERE=$(cd "$(dirname "$0")" && pwd)
die() { echo "build-iso: $*" >&2; exit 1; }
say() { echo "==> $*"; }

[ "$(id -u)" = 0 ] || die "run this as root"
for c in mksquashfs xorriso mformat grub-mkrescue gzip tar; do
  command -v $c > /dev/null || die "$c is missing. Run: kiss b squashfs-tools libisoburn mtools"
done
grep -q " $R/" /proc/mounts && die "you are still inside $R (type exit there first), or something is mounted in it: $(grep -o " $R/[^ ]*" /proc/mounts | head -1)"
[ -f "$R/usr/lib/modules/$V-iso/modules.alias" ] || die "the general kernel's drivers are not in $R"
miss=
for c in sfdisk:util-linux mkfs.vfat:dosfstools mkfs.ext4:e2fsprogs grub-install:grub dhcpcd:dhcpcd \
  wpa_supplicant:wpa_supplicant doas:opendoas git:git curl:curl occam-fit:occam-fit; do
  [ -e "$R/usr/bin/${c%:*}" ] || miss="$miss ${c#*:}"
done
[ -e "$R/usr/include/gelf.h" ] || miss="$miss libelf"
[ -e "$R/usr/lib/occam/mkucode" ] || miss="$miss microcode"
[ -e "$R/usr/share/zoneinfo/UTC" ] || miss="$miss tzdata"
[ "$miss" ] && die "the clean system needs a few more packages. Enter it with  $R/usr/bin/kiss-chroot $R  then run: kiss b$miss"
if [ -d "$R/usr/lib/grub/i386-pc" ]; then # some GRUB builds cannot install themselves on BIOS
  chroot "$R" grub-mkimage -O i386-pc -o /tmp/grubtest -p /boot/grub biosdisk || die "the clean system's grub is broken for BIOS. Rebuild it there with the grub recipe in repo/"
  rm -f "$R/tmp/grubtest"
fi
[ -f "$K/arch/x86/boot/bzImage" ] || die "no general kernel in $K"
for o in SQUASHFS SQUASHFS_ZSTD OVERLAY_FS ISO9660_FS VMD BLK_DEV_LOOP BLK_DEV_INITRD RD_GZIP USB_STORAGE; do
  grep -q "^CONFIG_$o=y" "$K/.config" || die "the general kernel lacks $o, needed to boot from a stick"
done
[ -x "$K/usr/gen_init_cpio" ] || die "$K/usr/gen_init_cpio is missing"
# The recipes on the ISO must match what is installed on it, or the first "kiss u" could go back to an older version.
g() { git -c safe.directory='*' -C "$REPOS/occam" "$@"; }
[ "$(g status --porcelain)" ] && die "$REPOS/occam has changes that are not committed. Commit them first (see them with: git status)"
[ "$(g log --oneline '@{u}..' 2>/dev/null)" ] && echo "    note: $REPOS/occam has commits that are not on GitHub yet. Push them before you publish this ISO."
old=
for m in "$R"/var/db/kiss/installed/*/version; do
  p=${m%/version}; p=${p##*/}
  for r in occam/occam occam/core occam/extra occam/wayland community/community; do # same order as KISS_PATH
    f=$REPOS/$r/$p/version; [ -f "$f" ] || continue
    [ "$(cat "$m")" = "$(cat "$f")" ] || old="$old
  $p: installed $(cat "$m"), recipe $(cat "$f")"
    break
  done
done
[ "$old" ] && die "these do not match their recipes:$old
Update the recipes (git pull in $REPOS/occam) or the packages (kiss u in $R), then run this again."
cmp -s "$HERE/occam-fit" "$R/usr/bin/occam-fit" || die "occam-fit here and in the clean system are different"
case $B in /*/*) ;; *) die "odd scratch folder: $B";; esac
S=$B/root I=$B/iso
rm -rf "$B"; mkdir -p "$S" "$I/occam" "$I/boot/grub" || exit 1

say "Copying the clean system"
(cd "$R" && tar cf - --one-file-system \
  --exclude=./proc/* --exclude=./sys/* --exclude=./dev/* --exclude=./run/* --exclude=./tmp/* \
  --exclude=./var/tmp/* --exclude=./var/log/* --exclude=./var/cache/* --exclude=./root/* --exclude=./root/.[!.]* \
  --exclude=./home/* --exclude=./var/repos/grepo --exclude=./var/repos/local --exclude=./sources .) |
  tar xpf - -C "$S" || die "copy failed"

say "Copying the package recipes"
for r in occam community; do
  [ -d "$REPOS/$r/.git" ] || die "no $r recipes in $REPOS"
  rm -rf "$S/var/repos/$r"; mkdir -p "$S/var/repos"
  cp -R "$REPOS/$r" "$S/var/repos/" && chown -R 0:0 "$S/var/repos/$r" || die "copying $r failed"
done

say "Removing anything personal"
rm -f "$S"/etc/resolv.conf "$S"/etc/machine-id "$S"/etc/passwd- "$S"/etc/shadow- "$S"/etc/group- "$S"/etc/ssh/ssh_host_* "$S"/etc/wpa_supplicant*.conf
rm -rf "$S/etc/wpa_supplicant" "$S/var/lib/dhcpcd" "$S/var/lib/occam-fit" "$S/var/lib/init"
awk -F: '$3 < 1000 || $3 == 65534' "$S/etc/passwd" > "$B/passwd" && cat "$B/passwd" > "$S/etc/passwd"
sed 's/^\([^:]*\):.*/\1:!:20000::::::/' "$B/passwd" > "$S/etc/shadow"; chmod 600 "$S/etc/shadow"
: > "$S/etc/resolv.conf"

say "Adding Occam's own files"
cp -R "$HERE/root/." "$S/" && chown -R 0:0 "$S/etc/rc.d" "$S/etc/profile.d" "$S/etc/sv/wpa_supplicant" "$S/etc/sv/dhcpcd" "$S/etc/sv/ntpd" "$S/etc/ntp.conf"
cp "$TOOLS/occam" "$S/usr/bin/" || die "occam is not in $TOOLS"
chmod 755 "$S"/usr/bin/occam* "$S/usr/bin/wifi" "$S/etc/sv/wpa_supplicant/run" "$S/etc/sv/dhcpcd/run" "$S/etc/sv/ntpd/run"; chown 0:0 "$S"/usr/bin/occam* "$S/usr/bin/wifi"
chmod 600 "$S/etc/wpa_supplicant.conf"
printf '%s\n' 'NAME="Occam"' 'PRETTY_NAME="Occam"' 'ID=occam' "VERSION_ID=$(date +%Y.%m)" > "$S/etc/os-release"
echo occam > "$S/etc/hostname"; echo 'Occam \r (\l)' > "$S/etc/issue"
printf '127.0.0.1 localhost occam\n::1 localhost\n' > "$S/etc/hosts"
printf 'permit persist keepenv :wheel\n' > "$S/etc/doas.conf"; chmod 600 "$S/etc/doas.conf"
[ -f "$S/usr/bin/doas" ] && chown 0:0 "$S/usr/bin/doas" && chmod 4755 "$S/usr/bin/doas"
sed -i 's/Welcome to KISS!*/Welcome to Occam!/' "$S/usr/lib/init/rc.boot"
grep -q '@modprobe' "$S/etc/mdev.conf" || sed -i '1i -$MODALIAS=.* root:root 660 @modprobe -bq "$MODALIAS"' "$S/etc/mdev.conf"
[ -f "$S/usr/bin/libudev-zero-helper" ] || sed -i '/libudev-zero-helper/d' "$S/etc/mdev.conf"
mkdir -p "$S/var/service"
for s in mdev dhcpcd wpa_supplicant ntpd; do [ -d "$S/etc/sv/$s" ] && ln -sfn "/etc/sv/$s" "$S/var/service/$s"; done
"$S/usr/lib/occam/shave" tree "$S"; echo "    $(du -sm "$S" | cut -f1) MB after leaving out what nobody needs"
rm -f "$S"/boot/vmlinuz*; cp "$K/arch/x86/boot/bzImage" "$S/boot/vmlinuz-iso"; cp "$K/.config" "$S/boot/config-iso"
rm -f "$S/usr/lib/modules/$V-iso/build" "$S/usr/lib/modules/$V-iso/source"

# last line of defence: stop if a password or token slipped through
bad=$(grep -rlIE 'psk="?[^ ]|gh[pousr]_[A-Za-z0-9]{20}|github_pat_|\$(5|6|y)\$[^ ]{8}' "$S/etc" "$S/root" "$S/home" "$S"/var/repos/*/.git/config 2>/dev/null)
[ "$bad" ] && die "these look like they hold a password or token: $bad"

say "Adding firmware for the drivers we ship"
if [ ! -f "$FW/WHENCE" ]; then
  U=https://cdn.kernel.org/pub/linux/kernel/firmware
  f=$(curl -fsSL $U/sha256sums.asc | grep -o 'linux-firmware-[0-9]*\.tar\.xz' | sort | tail -1)
  [ "$f" ] || die "could not find the firmware download"
  say "Downloading $f (large, only needed once)"
  mkdir -p "$FW" && curl -fL -o "$FW.tar.xz" "$U/$f" || die "firmware download failed"
  want=$(curl -fsSL $U/sha256sums.asc | awk -v f="$f" '$2 == f { print $1 }')
  [ "$(sha256sum "$FW.tar.xz" | cut -d' ' -f1)" = "$want" ] || die "firmware checksum does not match"
  tar xf "$FW.tar.xz" -C "$FW" --strip-components=1 || die "could not unpack the firmware"
  rm -f "$FW.tar.xz"
fi
{ find "$S/usr/lib/modules/$V-iso" -name '*.ko' -exec cat {} +; cat "$S/usr/lib/modules/$V-iso/modules.builtin.modinfo"; } |
  tr '\0' '\n' | LC_ALL=C grep -a -o 'firmware=[A-Za-z0-9_./*?+-]*$' | sed 's/^firmware=//' |
  grep -v -E '^(amdgpu|radeon|nvidia|xe|i915/.*_(guc|huc|gsc)_)' | sort -u > "$B/fw.want"
sed -n 's/^Link: *\(.*[^ ]\) *-> *\(.*\)$/\1|\2/p' "$FW/WHENCE" | tr -d '\\' > "$B/fw.links"
fwcopy() { # one file, following WHENCE links
  f=$1; hops=0
  while [ ! -f "$FW/$f" ]; do
    t=$(awk -F'|' -v f="$f" '$1 == f { print $2; exit }' "$B/fw.links")
    [ "$t" ] && [ $hops -lt 5 ] || return 1
    mkdir -p "$S/usr/lib/firmware/$(dirname "$f")"; ln -sf "$t" "$S/usr/lib/firmware/$f"
    f=$(dirname "$f")/$t; hops=$((hops + 1))
    while :; do case $f in ./*) f=${f#./};; */../*) f=$(echo "$f" | sed 's#[^/]*/\.\./##');; *) break;; esac; done
  done
  mkdir -p "$S/usr/lib/firmware/$(dirname "$f")"; cp "$FW/$f" "$S/usr/lib/firmware/$f"
}
older() { # Intel Wi-Fi drivers name the newest version they know, but also take the ones before it
  case $1 in iwlwifi-*-[0-9]*.ucode) ;; *) return 1;; esac
  max=${1##*-}; { ls "$FW"; cut -d'|' -f1 "$B/fw.links"; } |
    awk -v b="${1%-*}-" -v max="${max%.ucode}" 'index($0, b) == 1 { n = substr($0, length(b) + 1)
      if (n ~ /^[0-9]+\.ucode$/ && n + 0 <= max + 0 && n + 0 > best + 0) best = n } END { if (best) print b best; else exit 1 }'
}
got=0 no=0
while read -r w; do
  case $w in
    *[*?]*) for g in "$FW"/$w; do [ -f "$g" ] && fwcopy "${g#"$FW"/}" && got=$((got + 1)); done;;
    *) if fwcopy "$w" || { o=$(older "$w") && fwcopy "$o"; }; then got=$((got + 1)); else no=$((no + 1)); echo "$w" >> "$B/fw.missing"; fi;;
  esac
done < "$B/fw.want"
if [ ! -f "$FW/regulatory.db" ]; then # which Wi-Fi channels each country allows
  U=https://cdn.kernel.org/pub/software/network/wireless-regdb
  set -- $(curl -fsSL $U/sha256sums.asc | grep -E ' wireless-regdb-[0-9.]*\.tar\.xz$' | sort -k2 | tail -1)
  if [ "$2" ] && curl -fsSL -o "$B/regdb" "$U/$2" && [ "$(sha256sum "$B/regdb" | cut -d' ' -f1)" = "$1" ]; then
    mkdir -p "$B/reg" && tar xf "$B/regdb" -C "$B/reg" --strip-components=1 && cp "$B"/reg/regulatory.db "$B"/reg/regulatory.db.p7s "$FW/"
  fi
  [ -f "$FW/regulatory.db" ] || echo "    note: no Wi-Fi region file, some 5 GHz channels may be off"
fi
for f in regulatory.db regulatory.db.p7s; do [ -f "$FW/$f" ] && cp "$FW/$f" "$S/usr/lib/firmware/"; done
cp "$FW/WHENCE" "$S/usr/lib/firmware/"; cp "$FW"/LICEN[CS]E* "$S/usr/lib/firmware/" 2>/dev/null
[ -d "$FW/LICENSES" ] && cp -R "$FW/LICENSES" "$S/usr/lib/firmware/"
echo "    $got files, $(du -sh "$S/usr/lib/firmware" | cut -f1) ($no not published, that is normal)"

say "Packing processor updates"
# Intel's come from the same download as the microcode recipe, checked the same way. AMD's are part of the firmware.
u=$(awk '/\/intel\// { print $1; exit }' "$REPOS/occam/occam/microcode/sources")
want=$(head -1 "$REPOS/occam/occam/microcode/checksums"); f=${FW%/*}/${u##*/}
[ -f "$f" ] || { curl -fL -o "$f.part" "$u" && mv "$f.part" "$f"; } || die "microcode download failed"
[ "$(b3sum -l 33 "$f" | cut -d' ' -f1)" = "$want" ] || die "microcode checksum does not match, delete $f and run this again"
mkdir -p "$B/intel" && tar xzf "$f" -C "$B/intel" --strip-components=1 || die "could not unpack the microcode"
"$S/usr/lib/occam/mkucode" all "$B/intel/intel-ucode" "$FW/amd-ucode" "$I/boot/ucode.img" || die "packing the microcode failed"
rm -f "$S/boot/ucode.img" # that one is only for the computer we build on. occam-install makes the right one
echo "    $(wc -l < "$I/boot/ucode.img.idx") processors, $(du -sm "$I/boot/ucode.img" | cut -f1) MB"

say "Building the live boot"
{ echo 'dir /bin 755 0 0'; for d in proc sys dev tmp; do echo "dir /$d 755 0 0"; done
  echo 'nod /dev/console 600 0 0 c 5 1'
  echo "file /init $HERE/live/init 755 0 0"
  echo "file /bin/busybox $R/usr/bin/busybox 755 0 0"
  "$R/usr/bin/busybox" --list | sed '/^busybox$/d; s#.*#slink /bin/& busybox 777 0 0#'
} > "$B/initrd.list"
"$K/usr/gen_init_cpio" "$B/initrd.list" > "$B/initrd" && gzip -9 < "$B/initrd" > "$I/boot/initrd" || die "live boot failed"

say "Compressing the system (a few minutes)"
mksquashfs "$S" "$I/occam/root.sfs" -comp zstd -Xcompression-level 19 -b 1M -noappend -quiet -no-progress || die "mksquashfs failed"

say "Making the ISO"
cp "$K/arch/x86/boot/bzImage" "$I/boot/vmlinuz"
cat > "$I/boot/grub/grub.cfg" <<'G'
set default=0
set timeout=3
insmod all_video
set gfxpayload=keep
menuentry "Occam (live and install)" {
  linux /boot/vmlinuz loglevel=3
  initrd /boot/ucode.img /boot/initrd
}
menuentry "Occam (basic graphics, if the screen goes black)" {
  linux /boot/vmlinuz loglevel=3 nomodeset
  initrd /boot/ucode.img /boot/initrd
}
G
bios=1
if [ ! -d /usr/lib/grub/i386-pc ]; then
  if [ -d "$R/usr/lib/grub/i386-pc" ] && [ "$(grub-mkrescue --version | grep -o '[0-9.]*$')" = "$(chroot "$R" grub-mkrescue --version | grep -o '[0-9.]*$')" ]; then
    mkdir -p /usr/lib/grub/i386-pc && cp -R "$R/usr/lib/grub/i386-pc/." /usr/lib/grub/i386-pc/
  else bios=; echo "    note: no BIOS boot files, this ISO will be UEFI only"; fi
fi
# the tiny font only draws a label for Macs; grub insists on having one
grub-mkrescue --label-font="$HERE/live/label.pf2" -o "$OUT" "$I" -- -volid OCCAM > "$B/grub.log" 2>&1 || { tail -5 "$B/grub.log"; die "grub-mkrescue failed"; }
(cd "$(dirname "$OUT")" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256")
echo; ls -lh "$OUT"; cat "$OUT.sha256"
echo "Boots on: UEFI${bios:+ and BIOS}"
