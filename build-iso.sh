#!/usr/bin/env bash
# ==============================================================================
# Well ROXX OS — Production Bootable Linux ISO Builder (x86_64 UEFI + BIOS)
# Base: Debian 12 (Bookworm) | Desktop: XFCE4 Dark | Installer: Calamares
# ==============================================================================
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# --- Configuration ------------------------------------------------------------
OS_NAME="Well ROXX OS"
OS_ID="well-roxx-os"
OS_VERSION="1.0"
OS_CODENAME="bookworm"
OS_HOSTNAME="well-roxx-os"
LIVE_USER="wellroxx"
LIVE_PASS="wellroxx"
ISO_VOLUME_ID="WELL_ROXX_OS"
ISO_FILENAME="Well-ROXX-OS.iso"

ROOT_DIR="$(pwd)"
WORK_DIR="${ROOT_DIR}/work"
CHROOT_DIR="${WORK_DIR}/chroot"
ISO_DIR="${WORK_DIR}/iso"
OUTPUT_DIR="${ROOT_DIR}/output"

if [ "${EUID}" -ne 0 ]; then
  echo "ERROR: Please run as root (sudo ./build-iso.sh)" >&2
  exit 1
fi

# --- Cleanup Trap for Chroot Virtual Filesystems ------------------------------
cleanup_mounts() {
  set +e
  if [ -d "${CHROOT_DIR}" ]; then
    umount -lf "${CHROOT_DIR}/dev/pts" 2>/dev/null || true
    umount -lf "${CHROOT_DIR}/dev" 2>/dev/null || true
    umount -lf "${CHROOT_DIR}/run" 2>/dev/null || true
    umount -lf "${CHROOT_DIR}/proc" 2>/dev/null || true
    umount -lf "${CHROOT_DIR}/sys" 2>/dev/null || true
  fi
}
trap cleanup_mounts EXIT

mount_chroot() {
  mount --bind /dev "${CHROOT_DIR}/dev"
  mount --bind /dev/pts "${CHROOT_DIR}/dev/pts"
  mount --bind /run "${CHROOT_DIR}/run"
  mount -t proc proc "${CHROOT_DIR}/proc"
  mount -t sysfs sysfs "${CHROOT_DIR}/sys"
}

echo "============================================================"
echo " Building ${OS_NAME} ${OS_VERSION} (${ISO_FILENAME})"
echo "============================================================"

rm -rf "${WORK_DIR}" "${OUTPUT_DIR}"
mkdir -p "${CHROOT_DIR}" "${ISO_DIR}/live" "${ISO_DIR}/isolinux" "${ISO_DIR}/boot/grub" "${ISO_DIR}/.disk" "${OUTPUT_DIR}"

# --- Stage 1: Bootstrap Minimal Debian 12 RootFS ------------------------------
echo "=== [1/6] Bootstrapping Debian 12 (Bookworm amd64) ==="
debootstrap \
  --arch=amd64 \
  --variant=minbase \
  --keyring=/usr/share/keyrings/debian-archive-keyring.gpg \
  "${OS_CODENAME}" \
  "${CHROOT_DIR}" \
  http://deb.debian.org/debian/

cat <<'EOF' > "${CHROOT_DIR}/etc/apt/sources.list"
deb http://deb.debian.org/debian/ bookworm main contrib non-free non-free-firmware
deb http://deb.debian.org/debian/ bookworm-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free non-free-firmware
EOF

cp /etc/resolv.conf "${CHROOT_DIR}/etc/resolv.conf"
echo "${OS_HOSTNAME}" > "${CHROOT_DIR}/etc/hostname"

cat <<EOF > "${CHROOT_DIR}/etc/hosts"
127.0.0.1 localhost
127.0.1.1 ${OS_HOSTNAME}
::1       localhost ip6-localhost ip6-loopback
EOF

# Prevent background services from attempting to start inside chroot
cat <<'EOF' > "${CHROOT_DIR}/usr/sbin/policy-rc.d"
#!/bin/sh
exit 101
EOF
chmod +x "${CHROOT_DIR}/usr/sbin/policy-rc.d"

# --- Stage 2: Install Kernel, Live-Boot, Drivers, XFCE4 & Apps ----------------
echo "=== [2/6] Installing Linux Kernel, Hardware Drivers, XFCE4 & Calamares ==="
mount_chroot

chroot "${CHROOT_DIR}" /usr/bin/env bash -euo pipefail <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
export LC_ALL=C
export HOME=/root

apt-get update

# Core systemd, live-boot, kernel, locales, bootloader & disk tools
apt-get install -y --no-install-recommends \
  systemd-sysv \
  dbus \
  dbus-x11 \
  locales \
  sudo \
  ca-certificates \
  curl \
  wget \
  gnupg \
  linux-image-amd64 \
  initramfs-tools \
  live-boot \
  live-config \
  live-config-systemd \
  grub-common \
  grub2-common \
  grub-pc-bin \
  grub-efi-amd64-bin \
  efibootmgr \
  os-prober \
  e2fsprogs \
  dosfstools \
  ntfs-3g \
  exfatprogs \
  parted \
  gdisk \
  polkitd \
  pkexec \
  plymouth \
  plymouth-themes

# Generate UTF-8 Locale
echo "en_US.UTF-8 UTF-8" > /etc/locale.gen
locale-gen
update-locale LANG=en_US.UTF-8

# Networking (Wi-Fi + Ethernet + Bluetooth) & Audio (PipeWire)
apt-get install -y --no-install-recommends \
  network-manager \
  network-manager-gnome \
  wpasupplicant \
  wireless-tools \
  bluez \
  blueman \
  pipewire \
  pipewire-audio \
  pipewire-pulse \
  wireplumber \
  libspa-0.2-bluetooth \
  alsa-utils \
  pavucontrol

# Display Server, GPU & Real PC Hardware Firmware (Intel/AMD/Wi-Fi)
apt-get install -y --no-install-recommends \
  xorg \
  xserver-xorg-video-all \
  xserver-xorg-input-all \
  mesa-utils \
  mesa-vulkan-drivers \
  firmware-linux-free \
  firmware-linux-nonfree \
  firmware-iwlwifi \
  firmware-realtek \
  firmware-atheros \
  firmware-misc-nonfree

# XFCE4 Desktop Environment + Dark Theme + Essential Applications
apt-get install -y --no-install-recommends \
  xfce4 \
  xfce4-whiskermenu-plugin \
  xfce4-pulseaudio-plugin \
  xfce4-power-manager \
  xfce4-notifyd \
  xfce4-screenshooter \
  xfce4-taskmanager \
  xfce4-terminal \
  thunar \
  thunar-archive-plugin \
  thunar-volman \
  gvfs \
  gvfs-backends \
  file-roller \
  mousepad \
  htop \
  firefox-esr \
  lightdm \
  lightdm-gtk-greeter \
  arc-theme \
  papirus-icon-theme \
  fonts-dejavu \
  fonts-liberation \
  fonts-noto-core \
  xdg-user-dirs \
  xdg-utils \
  desktop-file-utils

# Calamares Hard Disk GUI Installer (Dual-Boot & Full Disk)
apt-get install -y --no-install-recommends \
  calamares \
  calamares-settings-debian \
  squashfs-tools \
  rsync

# Ensure NetworkManager manages all Ethernet and Wi-Fi adapters
mkdir -p /etc/NetworkManager/conf.d
cat <<'NM_EOF' > /etc/NetworkManager/conf.d/10-globally-managed-devices.conf
[keyfile]
unmanaged-devices=none
NM_EOF

# Enable essential desktop services
systemctl enable NetworkManager
systemctl enable lightdm
systemctl enable bluetooth || true
CHROOT_EOF

# --- Stage 3: Custom Well ROXX OS Branding, Theme & XFCE Panel ----------------
echo "=== [3/6] Applying Well ROXX OS Branding, Dark Theme & Bottom Taskbar ==="

# Remove existing os-release symlinks first to avoid circular symlink loops
rm -f "${CHROOT_DIR}/etc/os-release" "${CHROOT_DIR}/usr/lib/os-release"
cat <<EOF > "${CHROOT_DIR}/usr/lib/os-release"
PRETTY_NAME="${OS_NAME} ${OS_VERSION} LTS"
NAME="${OS_NAME}"
VERSION_ID="${OS_VERSION}"
VERSION="${OS_VERSION} LTS"
VERSION_CODENAME=${OS_CODENAME}
ID=${OS_ID}
ID_LIKE=debian
HOME_URL="https://github.com"
EOF
ln -sf ../usr/lib/os-release "${CHROOT_DIR}/etc/os-release"

cat <<EOF > "${CHROOT_DIR}/etc/lsb-release"
DISTRIB_ID="${OS_NAME}"
DISTRIB_RELEASE="${OS_VERSION}"
DISTRIB_CODENAME="${OS_CODENAME}"
DISTRIB_DESCRIPTION="${OS_NAME} ${OS_VERSION} LTS"
EOF

cat <<EOF > "${CHROOT_DIR}/etc/issue"
${OS_NAME} ${OS_VERSION} LTS \n \l

EOF

# Enable Windows Dual-Boot detection in GRUB on installed PCs
mkdir -p "${CHROOT_DIR}/etc/default"
cat <<EOF > "${CHROOT_DIR}/etc/default/grub"
GRUB_DEFAULT=0
GRUB_TIMEOUT=5
GRUB_DISTRIBUTOR="${OS_NAME}"
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
GRUB_CMDLINE_LINUX=""
GRUB_DISABLE_OS_PROBER=false
EOF

# Configure Debian live-config so Live USB auto-creates wellroxx cleanly from /etc/skel
mkdir -p "${CHROOT_DIR}/etc/live/config.conf.d"
cat <<EOF > "${CHROOT_DIR}/etc/live/config.conf.d/10-well-roxx.conf"
LIVE_HOSTNAME="${OS_HOSTNAME}"
LIVE_USERNAME="${LIVE_USER}"
LIVE_USER_FULLNAME="${OS_NAME} Live"
LIVE_USER_DEFAULT_GROUPS="audio cdrom dip floppy video plugdev netdev powerdev scanner bluetooth sudo"
EOF

# Generate crisp 1920x1080 dark wallpaper and 128x128 emblem using ImageMagick
mkdir -p "${CHROOT_DIR}/usr/share/backgrounds/well-roxx" "${CHROOT_DIR}/usr/share/pixmaps"
convert -size 1920x1080 \
  radial-gradient:'#132A38-#070B12' \
  -gravity center \
  -font DejaVu-Sans-Bold -fill '#10B981' -pointsize 56 -annotate +0-20 'WELL ROXX OS' \
  -font DejaVu-Sans -fill '#94A3B8' -pointsize 22 -annotate +0+34 '64-Bit Desktop Operating System' \
  "${CHROOT_DIR}/usr/share/backgrounds/well-roxx/wallpaper.jpg"

convert -size 128x128 xc:'#0B121F' \
  -fill '#10B981' -draw 'roundrectangle 6,6 122,122 24,24' \
  -fill '#0B121F' -draw 'roundrectangle 11,11 117,117 20,20' \
  -gravity center -font DejaVu-Sans-Bold -fill '#10B981' -pointsize 44 -annotate +0+2 'WR' \
  "${CHROOT_DIR}/usr/share/pixmaps/well-roxx-logo.png"

# LightDM Login Screen Branding & Live Autologin
mkdir -p "${CHROOT_DIR}/etc/lightdm/lightdm.conf.d"
cat <<'EOF' > "${CHROOT_DIR}/etc/lightdm/lightdm-gtk-greeter.conf"
[greeter]
background=/usr/share/backgrounds/well-roxx/wallpaper.jpg
theme-name=Arc-Dark
icon-theme-name=Papirus-Dark
font-name=Sans 11
position=50%,center 50%,center
indicators=~host;~spacer;~clock;~spacer;~session;~power
clock-format=%a, %b %d  %H:%M
EOF

cat <<EOF > "${CHROOT_DIR}/etc/lightdm/lightdm.conf.d/50-well-roxx-live.conf"
[Seat:*]
autologin-user=${LIVE_USER}
autologin-user-timeout=0
user-session=xfce
EOF

# Configure XFCE4 Modern Dark Theme, Wallpaper & Single Windows-Style Bottom Panel
XFCONF_DIR="${CHROOT_DIR}/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml"
mkdir -p "${XFCONF_DIR}" "${CHROOT_DIR}/etc/skel/Desktop"

cat <<'EOF' > "${XFCONF_DIR}/xsettings.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Arc-Dark"/>
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="Noto Sans 10"/>
  </property>
</channel>
EOF

cat <<'EOF' > "${XFCONF_DIR}/xfwm4.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="theme" type="string" value="Arc-Dark"/>
    <property name="title_font" type="string" value="Noto Sans Bold 10"/>
    <property name="use_compositing" type="bool" value="true"/>
    <property name="show_frame_shadow" type="bool" value="true"/>
  </property>
</channel>
EOF

cat <<'EOF' > "${XFCONF_DIR}/xfce4-desktop.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="backdrop" type="empty">
    <property name="screen0" type="empty">
      <property name="monitor0" type="empty">
        <property name="workspace0" type="empty">
          <property name="image-style" type="int" value="5"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/well-roxx/wallpaper.jpg"/>
        </property>
      </property>
      <property name="monitorVirtual-1" type="empty">
        <property name="workspace0" type="empty">
          <property name="image-style" type="int" value="5"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/well-roxx/wallpaper.jpg"/>
        </property>
      </property>
    </property>
  </property>
</channel>
EOF

cat <<'EOF' > "${XFCONF_DIR}/xfce4-panel.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="dark-mode" type="bool" value="true"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=8;x=0;y=0"/>
      <property name="length" type="uint" value="100"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="44"/>
      <property name="icon-size" type="uint" value="24"/>
      <property name="plugin-ids" type="array">
        <value type="int" value="1"/>
        <value type="int" value="2"/>
        <value type="int" value="3"/>
        <value type="int" value="4"/>
        <value type="int" value="5"/>
        <value type="int" value="6"/>
        <value type="int" value="7"/>
      </property>
    </property>
  </property>
  <property name="plugins" type="empty">
    <property name="plugin-1" type="string" value="whiskermenu"/>
    <property name="plugin-2" type="string" value="tasklist">
      <property name="grouping" type="uint" value="1"/>
      <property name="show-labels" type="bool" value="true"/>
    </property>
    <property name="plugin-3" type="string" value="separator">
      <property name="expand" type="bool" value="true"/>
      <property name="style" type="uint" value="0"/>
    </property>
    <property name="plugin-4" type="string" value="systray"/>
    <property name="plugin-5" type="string" value="pulseaudio"/>
    <property name="plugin-6" type="string" value="power-manager-plugin"/>
    <property name="plugin-7" type="string" value="clock">
      <property name="digital-format" type="string" value="%H:%M  %d/%m/%Y"/>
    </property>
  </property>
</channel>
EOF

# --- Stage 4: Configure Calamares GUI Installer (Live + Dual-Boot Ready) ------
echo "=== [4/6] Configuring Calamares Installer & Live Session User ==="

mkdir -p "${CHROOT_DIR}/etc/calamares/modules" "${CHROOT_DIR}/etc/calamares/branding/well-roxx"

cat <<'EOF' > "${CHROOT_DIR}/etc/calamares/settings.conf"
modules-search: [ local ]

sequence:
- show:
  - welcome
  - locale
  - keyboard
  - partition
  - users
  - summary
- exec:
  - partition
  - mount
  - unpackfs
  - machineid
  - fstab
  - locale
  - keyboard
  - localecfg
  - users
  - displaymanager
  - networkcfg
  - hwclock
  - initramfscfg
  - initramfs
  - grubcfg
  - bootloader
  - shellprocess
  - umount
- show:
  - finished

branding: well-roxx
prompt-install: true
dont-chroot: false
oem-setup: false
disable-cancel: false
disable-cancel-during-exec: true
quit-at-end: false
EOF

cat <<EOF > "${CHROOT_DIR}/etc/calamares/branding/well-roxx/branding.desc"
componentName: well-roxx
welcomeStyleCalamares: false
welcomeExpandingLogo: true
windowExpanding: normal
windowSize: 960px,600px
windowPlacement: center

strings:
    productName:         "${OS_NAME}"
    shortProductName:    "${OS_NAME}"
    version:             "${OS_VERSION} LTS"
    shortVersion:        "${OS_VERSION}"
    versionedName:       "${OS_NAME} ${OS_VERSION} LTS"
    shortVersionedName:  "${OS_NAME} ${OS_VERSION}"
    bootloaderEntryName: "${OS_NAME}"
    productUrl:          "https://github.com"

images:
    productLogo:         "logo.png"
    productIcon:         "logo.png"
    productWelcome:      "welcome.jpg"

slideshow:               "show.qml"
slideshowAPI:            2

style:
   sidebarBackground:    "#0F172A"
   sidebarText:          "#E2E8F0"
   sidebarTextSelect:    "#FFFFFF"
   sidebarTextHighlight: "#10B981"
EOF

cp "${CHROOT_DIR}/usr/share/backgrounds/well-roxx/wallpaper.jpg" \
  "${CHROOT_DIR}/etc/calamares/branding/well-roxx/welcome.jpg"
cp "${CHROOT_DIR}/usr/share/pixmaps/well-roxx-logo.png" \
  "${CHROOT_DIR}/etc/calamares/branding/well-roxx/logo.png"

cat <<'EOF' > "${CHROOT_DIR}/etc/calamares/branding/well-roxx/show.qml"
import QtQuick 2.0
import calamares.slideshow 1.0

Presentation {
    id: presentation
    Slide {
        Rectangle {
            anchors.fill: parent
            color: "#0B0F17"
            Column {
                anchors.centerIn: parent
                spacing: 12
                Text {
                    text: "Installing Well ROXX OS"
                    color: "#F8FAFC"
                    font.pixelSize: 28
                    font.bold: true
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    text: "Fast x86_64 Desktop · UEFI & Legacy BIOS · Dual-Boot Ready"
                    color: "#10B981"
                    font.pixelSize: 15
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }
}
EOF

cat <<'EOF' > "${CHROOT_DIR}/etc/calamares/modules/unpackfs.conf"
unpack:
    -   source: "/run/live/medium/live/filesystem.squashfs"
        sourcefs: "squashfs"
        destination: ""
EOF

cat <<'EOF' > "${CHROOT_DIR}/etc/calamares/modules/partition.conf"
efiSystemPartition: "/boot/efi"
efiSystemPartitionSize: 512M
defaultFileSystemType: "ext4"
availableFileSystemTypes: ["ext4", "btrfs", "xfs"]
userSwapChoices:
    - none
    - small
    - file
initialPartitioningChoice: alongside
initialSwapChoice: file
EOF

cat <<'EOF' > "${CHROOT_DIR}/etc/calamares/modules/bootloader.conf"
efiBootLoader: "grub"
kernel: "/vmlinuz"
img: "/initrd.img"
fallback: "/initrd.img"
timeout: "5"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootMgr: "efibootmgr"
installEFIFallback: true
EOF

cat <<'EOF' > "${CHROOT_DIR}/etc/calamares/modules/displaymanager.conf"
displaymanagers:
  - lightdm
basicSetup: false
sysconfigSetup: false
EOF

cat <<EOF > "${CHROOT_DIR}/etc/calamares/modules/users.conf"
defaultGroups:
    - users
    - sudo
    - audio
    - video
    - plugdev
    - netdev
    - lpadmin
autologinGroup: autologin
doAutologin: false
sudoersGroup: sudo
setRootPassword: false
doReusePassword: true
allowWeakPasswords: true
userShell: /bin/bash
hostname:
  location: EtcFile
  writeHostsFile: true
  template: ${OS_HOSTNAME}
EOF

cat <<EOF > "${CHROOT_DIR}/etc/calamares/modules/shellprocess.conf"
dontChroot: false
timeout: 120
script:
    - "rm -f /etc/lightdm/lightdm.conf.d/50-well-roxx-live.conf"
    - "rm -f /etc/sudoers.d/99-live-user"
    - "rm -f /etc/live/config.conf.d/10-well-roxx.conf"
    - "rm -f /etc/skel/Desktop/install-well-roxx.desktop"
    - "rm -f /home/*/Desktop/install-well-roxx.desktop"
    - "userdel -r ${LIVE_USER} || true"
    - "DEBIAN_FRONTEND=noninteractive apt-get purge -y live-boot live-config live-config-systemd || true"
EOF

# Desktop Installer Launcher on Live Desktop
cat <<EOF > "${CHROOT_DIR}/etc/skel/Desktop/install-well-roxx.desktop"
[Desktop Entry]
Type=Application
Version=1.0
Name=Install ${OS_NAME}
Comment=Install ${OS_NAME} to your computer hard drive (Dual-Boot or Full Disk)
Exec=pkexec calamares
Icon=drive-harddisk
Terminal=false
Categories=System;
StartupNotify=true
EOF
chmod +x "${CHROOT_DIR}/etc/skel/Desktop/install-well-roxx.desktop"

# Create Live User, Rebuild Initramfs with live-boot hooks, & Clean Chroot
chroot "${CHROOT_DIR}" /usr/bin/env bash -euo pipefail <<CHROOT_FINAL
export DEBIAN_FRONTEND=noninteractive

if ! id -u "${LIVE_USER}" >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G sudo,audio,video,plugdev,netdev "${LIVE_USER}"
  echo "${LIVE_USER}:${LIVE_PASS}" | chpasswd
  echo "${LIVE_USER} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/99-live-user
  chmod 0440 /etc/sudoers.d/99-live-user
fi

# Ensure live user gets our XFCE config & Desktop installer shortcut
cp -r /etc/skel/. "/home/${LIVE_USER}/"
chown -R "${LIVE_USER}:${LIVE_USER}" "/home/${LIVE_USER}"

# CRITICAL: Rebuild initramfs so live-boot squashfs/overlay modules are embedded
update-initramfs -u -k all

# Clean policy-rc.d, machine-id, and APT caches
rm -f /usr/sbin/policy-rc.d
truncate -s 0 /etc/machine-id
apt-get autoremove -y
apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
CHROOT_FINAL

# Unmount virtual filesystems cleanly before SquashFS compression
cleanup_mounts

# --- Stage 5: Extract Kernel/Initrd & Compress RootFS to SquashFS -------------
echo "=== [5/6] Compressing RootFS into live/filesystem.squashfs ==="

VMLINUZ="$(ls -1 "${CHROOT_DIR}"/boot/vmlinuz-* | sort -V | tail -n 1)"
INITRD="$(ls -1 "${CHROOT_DIR}"/boot/initrd.img-* | sort -V | tail -n 1)"

cp "${VMLINUZ}" "${ISO_DIR}/live/vmlinuz"
cp "${INITRD}" "${ISO_DIR}/live/initrd"

du -sx --block-size=1 "${CHROOT_DIR}" | cut -f1 > "${ISO_DIR}/live/filesystem.size"
echo "${OS_NAME} ${OS_VERSION} LTS (amd64)" > "${ISO_DIR}/.disk/info"
touch "${ISO_DIR}/.well-roxx-iso"

# Keep /boot inside filesystem.squashfs so Calamares unpacks vmlinuz & initrd onto the installed PC!
mksquashfs "${CHROOT_DIR}" "${ISO_DIR}/live/filesystem.squashfs" \
  -comp xz \
  -b 1M \
  -Xdict-size 100% \
  -noappend \
  -e proc sys dev run tmp var/tmp

# --- Stage 6: Configure ISOLINUX (BIOS) + GRUB2 (UEFI) & Build Hybrid ISO -----
echo "=== [6/6] Building Hybrid UEFI + Legacy BIOS Bootable ISO ==="

# 6A. Legacy BIOS Bootloader (ISOLINUX)
cp /usr/lib/ISOLINUX/isolinux.bin "${ISO_DIR}/isolinux/"
cp /usr/lib/syslinux/modules/bios/ldlinux.c32 "${ISO_DIR}/isolinux/"
cp /usr/lib/syslinux/modules/bios/libcom32.c32 "${ISO_DIR}/isolinux/"
cp /usr/lib/syslinux/modules/bios/libutil.c32 "${ISO_DIR}/isolinux/"
cp /usr/lib/syslinux/modules/bios/vesamenu.c32 "${ISO_DIR}/isolinux/"

cat <<EOF > "${ISO_DIR}/isolinux/isolinux.cfg"
UI vesamenu.c32
PROMPT 0
TIMEOUT 100
DEFAULT live

MENU TITLE ${OS_NAME} ${OS_VERSION} LTS (Legacy BIOS Boot)
MENU COLOR border       30;44   #40ffffff #a0000000 std
MENU COLOR title        1;36;44 #ff10b981 #a0000000 std
MENU COLOR sel          7;37;40 #e0ffffff #2010b981 all
MENU COLOR unsel        37;44   #50ffffff #a0000000 std

LABEL live
  MENU LABEL ^Try or Install ${OS_NAME} (Live Mode)
  LINUX /live/vmlinuz
  INITRD /live/initrd
  APPEND boot=live components quiet splash

LABEL safe
  MENU LABEL ${OS_NAME} (^Safe Graphics Mode)
  LINUX /live/vmlinuz
  INITRD /live/initrd
  APPEND boot=live components nomodeset

LABEL hd
  MENU LABEL Boot from ^Local Hard Drive
  LOCALBOOT 0x80
EOF

# 6B. UEFI 64-bit Bootloader (GRUB2 Standalone EFI Image)
cat <<EOF > "${ISO_DIR}/boot/grub/grub.cfg"
set default="0"
set timeout=10
set menu_color_normal=white/black
set menu_color_highlight=black/light-green

insmod all_video
insmod gfxterm
terminal_output gfxterm

menuentry "Try or Install ${OS_NAME} ${OS_VERSION} LTS (Live Mode)" {
    linux /live/vmlinuz boot=live components quiet splash
    initrd /live/initrd
}

menuentry "${OS_NAME} (Safe Graphics / Compatibility Mode)" {
    linux /live/vmlinuz boot=live components nomodeset
    initrd /live/initrd
}

menuentry "Boot from Local Hard Drive" {
    exit 1
}

menuentry "UEFI Firmware Settings" {
    fwsetup
}
EOF

cat <<'EOF' > "${WORK_DIR}/grub-embed.cfg"
search --no-floppy --set=root --file /.well-roxx-iso
set prefix=($root)/boot/grub
configfile ($root)/boot/grub/grub.cfg
EOF

grub-mkstandalone \
  --format=x86_64-efi \
  --output="${WORK_DIR}/bootx64.efi" \
  --locales="" \
  --fonts="" \
  "boot/grub/grub.cfg=${WORK_DIR}/grub-embed.cfg"

dd if=/dev/zero of="${ISO_DIR}/boot/grub/efiboot.img" bs=1M count=10
mkfs.vfat "${ISO_DIR}/boot/grub/efiboot.img"
mmd -i "${ISO_DIR}/boot/grub/efiboot.img" ::/EFI ::/EFI/BOOT
mcopy -i "${ISO_DIR}/boot/grub/efiboot.img" "${WORK_DIR}/bootx64.efi" ::/EFI/BOOT/BOOTX64.EFI

# 6C. Assemble Hybrid Bootable ISO with xorriso
xorriso -as mkisofs \
  -iso-level 3 \
  -full-iso9660-filenames \
  -volid "${ISO_VOLUME_ID}" \
  -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin \
  -eltorito-boot isolinux/isolinux.bin \
    -no-emul-boot \
    -boot-load-size 4 \
    -boot-info-table \
    --eltorito-catalog isolinux/boot.cat \
  -eltorito-alt-boot \
    -e boot/grub/efiboot.img \
    -no-emul-boot \
    -isohybrid-gpt-basdat \
  -output "${OUTPUT_DIR}/${ISO_FILENAME}" \
  "${ISO_DIR}"

echo "============================================================"
echo " SUCCESS! Bootable PC ISO created at:"
echo "   ${OUTPUT_DIR}/${ISO_FILENAME}"
ls -lh "${OUTPUT_DIR}/${ISO_FILENAME}"
echo "============================================================"
