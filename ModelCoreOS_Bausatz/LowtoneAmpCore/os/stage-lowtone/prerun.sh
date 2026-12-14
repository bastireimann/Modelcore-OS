#!/bin/bash -e
# LOWTONE ModelCore OS: baut auf dem Lite-System (stage2) auf
if [ ! -d "${ROOTFS_DIR}" ]; then
	copy_previous
fi
