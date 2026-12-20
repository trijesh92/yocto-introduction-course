# Lesson 2

## Virtual disk on external SSD

1. **Identify the disk** — open a terminal in Ubuntu (`Ctrl + Alt + T`) and list block devices:

   ```bash
   lsblk -f
   ```

   Look for a new disk without a mount point — commonly `/dev/sdb` or `/dev/nvme0n2` (your main OS drive is usually `/dev/sda` or `/dev/nvme0n1`).

2. **Create a GPT partition table and a single ext4 partition** spanning the whole disk:

   ```bash
   sudo parted /dev/sdb --script mklabel gpt mkpart primary ext4 0% 100%
   ```

3. **Format the partition as ext4:**

   ```bash
   sudo mkfs.ext4 /dev/sdb1
   ```

4. **Create the mount point:**

   ```bash
   sudo mkdir -p /mnt/ssd
   ```

5. **Mount the partition:**

   ```bash
   sudo mount /dev/sdb1 /mnt/ssd
   ```

6. **Give ownership of the mount point to the current user:**

   ```bash
   sudo chown -R $USER:$USER /mnt/ssd
   ```

7. **Verify the mount:**

   ```bash
   df -h /mnt/ssd
   ```

   This shows the drive's free space, and `/mnt/ssd` should also appear in Ubuntu's Files sidebar.

## Download and build U-Boot

### 1. Clone U-Boot

```bash
# Shallow clone of the U-Boot tree at the release tag used in the course
git clone --depth 1 -b v2027.01-rc4 https://git.u-boot-project.org/u-boot/u-boot.git
```

Defconfig file for Raspberry Pi 4B: `rpi_4_defconfig`

> **Note:** the build command below uses `rpi_arm64_defconfig` instead, which is the 64-bit target config.

### 2. Install host build dependencies

```bash
# Host tools needed to compile U-Boot
# problem faced: error "cc: not found" when running the configure command in step 4
sudo apt update && sudo apt install -y build-essential bc bison flex \
  libssl-dev device-tree-compiler python3-setuptools python3-dev swig
```

### 3. Set up the cross-compile environment

```bash
# Move into the U-Boot source tree
pushd /mnt/ssd/rt-work/u-boot

# Put the aarch64 toolchain on PATH (replace with your toolchain's bin/ path)
export PATH=/mnt/ssd/rt-work/aarch64--glibc--stable-2024.05-1/bin/bin:$PATH

# Tell the build to use the aarch64 cross-compiler and the arm64 architecture
export CROSS_COMPILE=aarch64-linux-
export ARCH=arm64
```

### 4. Configure the build (out-of-tree, in `build/`)

```bash
# Generate the .config for the 64-bit Raspberry Pi target into build/
make O=build rpi_arm64_defconfig
```

### 5. Build

```bash
# Build using all available CPU cores
cd build
make -j$(nproc)
```

### Troubleshooting: missing GnuTLS headers

```bash
# Problem faced: fatal error: gnutls/gnutls.h: No such file or directory
sudo apt update
sudo apt install -y libgnutls28-dev pkg-config
```

### Prepare the SD card (make it bootable)

Format the card and create the partition:

```bash
# Partition the card: MBR label + one FAT32 partition covering the whole card
sudo parted /dev/sdX --script mklabel msdos mkpart primary fat32 1MiB 100%

# Format the partition as FAT32
sudo mkfs.vfat -F 32 /dev/sdX1

# Make sure the card is not mounted before writing to it
sudo umount /dev/sdX
```

### Raspberry Pi firmware

The Raspberry Pi requires proprietary firmware in order to boot. Get it from <https://github.com/raspberrypi/firmware.git>.

```bash
# Shallow clone of the Raspberry Pi firmware repository (master branch only)
git clone --depth=1 --single-branch --branch master https://github.com/raspberrypi/firmware.git
```

## Collect the files for the SD card

1. **Create a staging directory** that mirrors what will go onto the FAT32 boot partition:

   ```bash
   # Staging area for everything that will be copied to the SD card
   mkdir /mnt/ssd/rt-work/sd-card
   ```

2. **Copy the Raspberry Pi 4B boot firmware:**

   ```bash
   # Pi 4B second-stage loader, its fixup, and the matching device tree
   cp -r /mnt/ssd/rt-work/firmware/boot/start4.elf /mnt/ssd/rt-work/sd-card/
   cp -r /mnt/ssd/rt-work/firmware/boot/fixup4.dat /mnt/ssd/rt-work/sd-card/
   cp -r /mnt/ssd/rt-work/firmware/boot/bcm2711-rpi-4-b.dtb /mnt/ssd/rt-work/sd-card/
   ```

3. **Copy the overlay that disables Bluetooth** (this keeps the PL011 UART free for the serial console):

   ```bash
   # Overlays directory + the disable-bt overlay
   mkdir /mnt/ssd/rt-work/sd-card/overlays
   cp -r /mnt/ssd/rt-work/firmware/boot/overlays/disable-bt.dtbo /mnt/ssd/rt-work/sd-card/overlays/
   ```

4. **Copy the built `u-boot.bin`** so the firmware can load it as the "kernel":

   ```bash
   # U-Boot binary produced by the build (u-boot/build/u-boot.bin)
   cp -r /mnt/ssd/rt-work/u-boot/build/u-boot.bin /mnt/ssd/rt-work/sd-card/
   ```

5. **Create `config.txt`** so the firmware loads U-Boot as the "kernel":

   ```bash
   # config.txt: enable serial console, boot u-boot.bin, 64-bit mode, disable Bluetooth
   cat << 'EOF' > /mnt/ssd/rt-work/sd-card/config.txt
   enable_uart=1
   kernel=u-boot.bin
   arm_64bit=1
   dtoverlay=disable-bt
   EOF
   ```

## Mount the SD card and copy the files

1. **Find the SD card device:**

   ```bash
   # Look for the last /dev/sdX activity in the kernel log to identify the card
   sudo dmesg
   ```

2. **Format the SD card** (skip if you already did this in "Prepare the SD card"):

   ```bash
   # Unmount the partition first if it is mounted
   sudo umount /dev/sdX1

   # Create an MBR partition table with one FAT32 partition spanning the card
   sudo parted /dev/sdX --script mklabel msdos mkpart primary fat32 1MiB 100%

   # Format the partition as FAT32
   sudo mkfs.vfat -F 32 /dev/sdX1
   ```

3. **Mount the boot partition:**

   ```bash
   # Create a mount point and mount the FAT32 partition of the card
   sudo mkdir -p /mnt/boot
   sudo mount /dev/sdX1 /mnt/boot
   ```

4. **Copy the staged files, flush the writes, and unmount:**

   ```bash
   # Copy the staging directory (including overlays/) to the card
   sudo cp -r /mnt/ssd/rt-work/sd-card/. /mnt/boot/

   # Flush buffered writes before removing the card
   sync
   sudo umount /mnt/boot
   ```

## Using QEMU to test U-Boot

### 1. Install the prerequisites

```bash
# Refresh package lists and install the host packages needed to build QEMU
sudo apt update
sudo apt install -y --no-install-recommends \
  build-essential ca-certificates curl xz-utils \
  ninja-build pkg-config python3 python3-venv \
  libglib2.0-dev libpixman-1-dev libslirp-dev libfdt-dev zlib1g-dev
```

### 2. Download and build QEMU

```bash
# Download the QEMU 11.0.3 source tarball
curl -fsSL "https://download.qemu.org/qemu-11.0.3.tar.xz" -o qemu.tar.xz

# Extract it (creates qemu-11.0.3/) and enter the source tree
tar xf qemu.tar.xz
cd qemu-11.0.3/

# Configure an aarch64-only build with SLiRP networking and no GUI/docs
./configure \
  --prefix=/usr/local \
  --target-list=aarch64-softmmu \
  --enable-slirp \
  --disable-docs --disable-gtk --disable-sdl --disable-vnc \
  --disable-curses --disable-spice --disable-guest-agent

# Build using all available CPU cores
make -j"$(nproc)"
```

### 3. Install QEMU into a local folder

```bash
# Install into a staging directory (DESTDIR) instead of touching the system
mkdir /mnt/ssd/rt-work/qemu-out
make install DESTDIR=/mnt/ssd/rt-work/qemu-out
```

### 4. Run U-Boot in QEMU

```bash
# Emulate a Raspberry Pi 4B, load U-Boot as the kernel plus the Pi 4B device tree,
# disable the display, and route the serial console to stdio
/mnt/ssd/rt-work/qemu-out/usr/local/bin/qemu-system-aarch64 \
  -M raspi4b \
  -kernel /mnt/ssd/rt-work/sd-card/u-boot.bin \
  -dtb /mnt/ssd/rt-work/sd-card/bcm2711-rpi-4-b.dtb \
  -display none -serial mon:stdio
```

### 5. Sample output

QEMU prints a few warnings about disabled BCM2711 devices — expected, since those peripherals are not emulated — and then U-Boot boots:

```text
qemu-system-aarch64: warning: bcm2711 dtc: brcm,bcm2711-pcie has been disabled!
qemu-system-aarch64: warning: bcm2711 dtc: brcm,bcm2711-rng200 has been disabled!
qemu-system-aarch64: warning: bcm2711 dtc: brcm,bcm2711-thermal has been disabled!
qemu-system-aarch64: warning: bcm2711 dtc: brcm,bcm2711-genet-v5 has been disabled!


U-Boot 2027.01-rc4 (Dec 20 2026 - 21:23:37 +0100)

DRAM:  960 MiB
RPI 4 Model B (0xb03115)
Core:  212 devices, 14 uclasses, devicetree: board
MMC:   mmcnr@7e300000: 1, mmc@7e340000: 0
Card did not respond to voltage select! : -110
** Bad device specification mmc 0 **
In:    serial,usbkbd
Out:   serial,vidconsole
Err:   serial,vidconsole
Net:   No ethernet found.

starting USB...
No USB controllers found
       scanning usb for storage devices... 0 Storage Device(s) found
Hit any key to stop autoboot: 0
```

At the `U-Boot>` prompt, `printenv` shows the default environment:

```text
U-Boot> printenv
arch=arm
baudrate=115200
board=rpi
board_name=4 Model B
board_rev=0x11
board_rev_scheme=1
board_revision=0xB03115
boot_partition=1
boot_targets=mmc usb nvme pxe dhcp
bootcmd=bootflow scan
bootdelay=2
bootm_size=0x20000000
cpu=armv8
dhcpuboot=usb start; dhcp u-boot.uimg; bootm
ethaddr=52:54:00:12:34:57
fdt_addr=3bae9690
fdt_addr_r=0x05600000
fdtcontroladdr=3bae9690
fdtfile=broadcom/bcm2711-rpi-4-b.dtb
kernel_addr_r=0x00080000
kernel_comp_addr_r=0x02000000
kernel_comp_size=0x03400000
loadaddr=0x1000000
preboot=pci enum; usb start; nvme scan;
pxefile_addr_r=0x05500000
ramdisk_addr_r=0x05700000
scriptaddr=0x05400000
serial#=0000000000000000
soc=bcm283x
stderr=serial,vidconsole
stdin=serial,usbkbd
stdout=serial,vidconsole
usb_ignorelist=0x1050:*,
usbethaddr=52:54:00:12:34:57
vendor=r<INTERRUPT>
U-Boot>
Environment size: 801/16380 bytes
U-Boot>
```

---
