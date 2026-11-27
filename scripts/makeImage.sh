#!/bin/bash

set -e
set -u

SCRIPT_DIR_UI="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib_ui.sh
source "${SCRIPT_DIR_UI}/lib_ui.sh"

if [ -e ./firmae.config ]; then
    source ./firmae.config
elif [ -e ../firmae.config ]; then
    source ../firmae.config
else
    ui_err "Could not find 'firmae.config'!"
    exit 1
fi

if check_number $1; then
    ui_err "Usage: makeImage.sh <image ID> [<architecture>]"
    exit 1
fi

if check_root; then
    ui_err "This script requires root privileges!"
    exit 1
fi

IID=${1}
ARCH=${2}

ui_step "Running makeImage (IID=${IID}, ARCH=${ARCH})"
WORK_DIR=`get_scratch ${IID}`
IMAGE=`get_fs ${IID}`
IMAGE_DIR=`get_fs_mount ${IID}`

ui_step "Copying filesystem tarball"
mkdir -p "${WORK_DIR}"
chmod a+rwx "${WORK_DIR}"
chown -R "${USER}" "${WORK_DIR}"
chgrp -R "${USER}" "${WORK_DIR}"

if [ ! -e "${WORK_DIR}/${IID}.tar.gz" ]; then
    if [ ! -e "${TARBALL_DIR}/${IID}.tar.gz" ]; then
        ui_err "Cannot find tarball of root filesystem for ${IID}!"
        exit 1
    else
        cp "${TARBALL_DIR}/${IID}.tar.gz" "${WORK_DIR}/${IID}.tar.gz"
    fi
fi

# Clean leftover mounts / images from a previous failed makeImage run.
if mountpoint -q "${IMAGE_DIR}" 2>/dev/null; then
    ui_warn "Cleaning leftover mount ${IMAGE_DIR}"
    umount "${IMAGE_DIR}" || true
fi
if [ -e "${IMAGE}" ]; then
    # Detach any loop/kpartx mappings still holding the old raw image.
    for ldev in $(losetup -j "${IMAGE}" 2>/dev/null | awk '{print $1}'); do
        losetup -d "${ldev}" 2>/dev/null || true
    done
    kpartx -d "${IMAGE}" 2>/dev/null || true
    rm -f "${IMAGE}"
fi
rm -rf "${IMAGE_DIR}"

ui_step "Creating QEMU image"
qemu-img create -f raw "${IMAGE}" 1G
chmod a+rw "${IMAGE}"

ui_step "Creating partition table"
echo -e "o\nn\np\n1\n\n\nw" | /sbin/fdisk "${IMAGE}"

ui_step "Mounting QEMU image"
ui_info "Image: ${IMAGE}"
DEVICE=`add_partition ${IMAGE}`
ui_info "Device: ${DEVICE:0:$((${#DEVICE}-2))}"

ui_step "Creating filesystem"
sync
mkfs.ext2 "${DEVICE}"

ui_step "Making QEMU image mountpoint"
if [ ! -e "${IMAGE_DIR}" ]; then
    mkdir "${IMAGE_DIR}"
    chown "${USER}" "${IMAGE_DIR}"
fi

ui_step "Mounting QEMU image partition"
sync
mount "${DEVICE}" "${IMAGE_DIR}"

ui_step "Extracting filesystem tarball"
tar -xf "${WORK_DIR}/$IID.tar.gz" -C "${IMAGE_DIR}"
rm "${WORK_DIR}/${IID}.tar.gz"

ui_step "Creating FIRMADYNE directories"
mkdir "${IMAGE_DIR}/firmadyne/"
mkdir "${IMAGE_DIR}/firmadyne/libnvram/"
mkdir "${IMAGE_DIR}/firmadyne/libnvram.override/"

BUSYBOX_BIN=$(which busybox || true)
BASH_STATIC_BIN=$(which bash-static || true)
# Fallback to FirmAE-vendored static bash (avoids cryptic empty-cp failure when
# bash-static is not installed system-wide).
if [ -z "${BASH_STATIC_BIN}" ] && [ -e "${BINARY_DIR}/bash-static" ]; then
    BASH_STATIC_BIN="${BINARY_DIR}/bash-static"
fi
if [ -z "${BUSYBOX_BIN}" ] || [ ! -e "${BUSYBOX_BIN}" ]; then
    ui_err "Host busybox not found. Install with: sudo apt install -y busybox-static"
    umount "${IMAGE_DIR}" || true
    del_partition ${DEVICE:0:$((${#DEVICE}-2))} || true
    exit 1
fi
if [ -z "${BASH_STATIC_BIN}" ] || [ ! -e "${BASH_STATIC_BIN}" ]; then
    ui_err "Host bash-static not found. Install with: sudo apt install -y bash-static"
    ui_err "(or place a static bash at ${BINARY_DIR}/bash-static)"
    umount "${IMAGE_DIR}" || true
    del_partition ${DEVICE:0:$((${#DEVICE}-2))} || true
    exit 1
fi
cp "${BUSYBOX_BIN}" "${IMAGE_DIR}/busybox"
cp "${BASH_STATIC_BIN}" "${IMAGE_DIR}/bash-static"
ui_step "Finding init (chroot)"
if [ -e "${WORK_DIR}/kernelInit" ]; then
  cp "${WORK_DIR}/kernelInit" "${IMAGE_DIR}"
fi
cp "${SCRIPT_DIR}/inferFile.sh" "${IMAGE_DIR}"
FIRMAE_BOOT=${FIRMAE_BOOT} FIRMAE_ETC=${FIRMAE_ETC} chroot "${IMAGE_DIR}" /bash-static /inferFile.sh
rm "${IMAGE_DIR}/bash-static"
rm "${IMAGE_DIR}/inferFile.sh"
if [ -e "${IMAGE_DIR}/kernelInit" ]; then
  rm "${IMAGE_DIR}/kernelInit"
fi

mv ${IMAGE_DIR}/firmadyne/init ${WORK_DIR}
if [ -e ${IMAGE_DIR}/firmadyne/service ]; then
  cp ${IMAGE_DIR}/firmadyne/service ${WORK_DIR}
fi

ui_step "Patching filesystem (chroot)"
cp "${SCRIPT_DIR}/fixImage.sh" "${IMAGE_DIR}"
FIRMAE_BOOT=${FIRMAE_BOOT} FIRMAE_ETC=${FIRMAE_ETC} chroot "${IMAGE_DIR}" /busybox ash /fixImage.sh
rm "${IMAGE_DIR}/fixImage.sh"
rm "${IMAGE_DIR}/busybox"

ui_step "Setting up FIRMADYNE"
for BINARY_NAME in "${BINARIES[@]}"
do
    BINARY_PATH=`get_binary ${BINARY_NAME} ${ARCH}`
    cp "${BINARY_PATH}" "${IMAGE_DIR}/firmadyne/${BINARY_NAME}"
    chmod a+x "${IMAGE_DIR}/firmadyne/${BINARY_NAME}"
done
mknod -m 666 "${IMAGE_DIR}/firmadyne/ttyS1" c 4 65

cp "${SCRIPT_DIR}/preInit.sh" "${IMAGE_DIR}/firmadyne/preInit.sh"
chmod a+x "${IMAGE_DIR}/firmadyne/preInit.sh"

cp "${SCRIPT_DIR}/network.sh" "${IMAGE_DIR}/firmadyne/network.sh"
chmod a+x "${IMAGE_DIR}/firmadyne/network.sh"

cp "${SCRIPT_DIR}/run_service.sh" "${IMAGE_DIR}/firmadyne/run_service.sh"
chmod a+x "${IMAGE_DIR}/firmadyne/run_service.sh"

cp "${SCRIPT_DIR}/injectionChecker.sh" "${IMAGE_DIR}/bin/a"
chmod a+x "${IMAGE_DIR}/bin/a"

touch "${IMAGE_DIR}/firmadyne/debug.sh"
chmod a+x "${IMAGE_DIR}/firmadyne/debug.sh"

if (! ${FIRMAE_ETC}); then
  sed -i 's/sleep 60/sleep 15/g' "${IMAGE_DIR}/firmadyne/network.sh"
  sed -i 's/sleep 120/sleep 30/g' "${IMAGE_DIR}/firmadyne/run_service.sh"
  sed -i 's@/firmadyne/sh@/bin/sh@g' ${IMAGE_DIR}/firmadyne/{preInit.sh,network.sh,run_service.sh}
  sed -i 's@BUSYBOX=/firmadyne/busybox@BUSYBOX=@g' ${IMAGE_DIR}/firmadyne/{preInit.sh,network.sh,run_service.sh}
fi

ui_step "Unmounting QEMU image"
sync
umount "${IMAGE_DIR}"
# e2fsck while the partition is still mapped (re-attach via losetup/kpartx is flaky on Kali).
e2fsck -y "${DEVICE}"
sync
sleep 1
LOOP_DEV="${DEVICE%p*}"
del_partition "${LOOP_DEV}"
# Drop any duplicate loop mappings of the same raw image (common after failed runs).
for ldev in $(losetup -j "${IMAGE}" 2>/dev/null | awk '{print $1}'); do
    losetup -d "${ldev}" 2>/dev/null || true
done
kpartx -d "${IMAGE}" 2>/dev/null || true
ui_ok "QEMU image ready for IID ${IID}"
