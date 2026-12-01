
# JIDU6J11 next-build addition. Appended verbatim to
# target/linux/qualcommbe/image/ipq95xx.mk by patches/apply-tree.sh.
#
# 2.4 GHz: the SoC's built-in ath11k AHB radio is driven by the DTS
# wifi@c0000000 node and needs kmod-ath11k-ahb plus the IPQ9574 firmware
# package (the driver looks in /lib/firmware/ath11k/IPQ9574/hw1.0).
# 5 GHz/6 GHz: QCN9074 on PCIe1, so kmod-ath11k-pci + qcn9074 firmware.
#
# SUPPORTED_DEVICES and BOARD_NAME carry the DTB compatible (comma form).
# Without them sysupgrade rejects the image: the device name is hyphenated,
# the running system's board_name is not.

define Device/jiorouter_ax6000-jidu6j11
	$(call Device/FitImage)
	$(call Device/UbiFit)
	DEVICE_VENDOR := Jio
	DEVICE_MODEL := AX6000
	DEVICE_VARIANT := JIDU6J11
	SUPPORTED_DEVICES := jiorouter,ax6000-jidu6j11
	BOARD_NAME := jiorouter,ax6000-jidu6j11
	DEVICE_DTS_DIR := ../dts
	DEVICE_DTS := ipq9574-jiorouter-ax6000-jidu6j11
	SOC := ipq9574
	BLOCKSIZE := 128k
	PAGESIZE := 2048
	DEVICE_PACKAGES := kmod-ath11k kmod-ath11k-pci ath11k-firmware-qcn9074 \
		kmod-ath11k-ahb ath11k-firmware-ipq9574 \
		uboot-envtools
	IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += jiorouter_ax6000-jidu6j11
