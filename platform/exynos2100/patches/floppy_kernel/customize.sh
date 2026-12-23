if [ -n "${FLOPPY_IMAGES_DIR:-}" ] && [ -f "$FLOPPY_IMAGES_DIR/boot_oneui.img" ]; then
    LOG "- Bundling FlopKernel 5.4 for $TARGET_CODENAME"
    mkdir -p "$WORK_DIR/kernel"

    cp -f "$FLOPPY_IMAGES_DIR/boot_oneui.img" "$WORK_DIR/kernel/boot.img"

    if [ -f "$FLOPPY_IMAGES_DIR/vendor_boot.img" ]; then
        cp -f "$FLOPPY_IMAGES_DIR/vendor_boot.img" "$WORK_DIR/kernel/vendor_boot.img"
    fi

    if [ -f "$FLOPPY_IMAGES_DIR/dtbo_${TARGET_CODENAME}.img" ]; then
        cp -f "$FLOPPY_IMAGES_DIR/dtbo_${TARGET_CODENAME}.img" "$WORK_DIR/kernel/dtbo.img"
    fi
else
    LOGW "! FLOPPY_IMAGES_DIR not set, keeping stock kernel"
fi
