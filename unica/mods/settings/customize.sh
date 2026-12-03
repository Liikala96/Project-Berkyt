# Show battery regulatory info in Settings
# Requires SEM_BATTERY_PROPERTY_IC_AUTHENTICATION_RESULT support
if [ "$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_BATTERY_SUPPORT_BSOH_SETTINGS")" ]; then
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_BATTERY_SUPPORT_BSOH_SETTINGS" --delete
fi
SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_SETTINGS_ENABLE_EU_BATTERY_REGULATORY" "TRUE"

LOG "[DIAG] Patching framework.jar"

SMALI_PATCH "system" "system/framework/framework.jar" \
    "smali/android/app/Instrumentation.smali" "replace" \
    'newApplication(Ljava/lang/Class;Landroid/content/Context;)Landroid/app/Application;' \
    'invoke-virtual {p0, p1}, Landroid/app/Application;->attach(Landroid/content/Context;)V' \
    '    invoke-virtual {p0, p1}, Landroid/app/Application;->attach(Landroid/content/Context;)V\n\n    invoke-static {p1}, Lio/mesalabs/unica/SamsungPropsHooks;->init(Landroid/content/Context;)V' \
    > /dev/null

SMALI_PATCH "system" "system/framework/framework.jar" \
    "smali/android/app/Instrumentation.smali" "replace" \
    'newApplication(Ljava/lang/ClassLoader;Ljava/lang/String;Landroid/content/Context;)Landroid/app/Application;' \
    'invoke-virtual {p0, p3}, Landroid/app/Application;->attach(Landroid/content/Context;)V' \
    '    invoke-virtual {p0, p3}, Landroid/app/Application;->attach(Landroid/content/Context;)V\n\n    invoke-static {p3}, Lio/mesalabs/unica/SamsungPropsHooks;->init(Landroid/content/Context;)V' \
    > /dev/null

LOG "[DIAG] Decoding SecSettings.apk"
DECODE_APK "system" "system/priv-app/SecSettings/SecSettings.apk"
LOG "[DIAG] SecSettings.apk decoded"

# Disable Settings software-update variants when ChoiDujour is not installed
if [ ! -f "$WORK_DIR/system/system/priv-app/ChoiDujour/ChoiDujour.apk" ]; then
    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "smali_classes3/com/samsung/android/settings/softwareupdate/SoftwareUpdateVariant.smali" "return" \
        'isFotaSupported(Landroid/content/Context;)Z' \
        'false'

    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "smali_classes3/com/samsung/android/settings/softwareupdate/SoftwareUpdateVariant\$2.smali" "return" \
        'isFotaSupported(Landroid/content/Context;)Z' \
        'false'

    SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
        "smali_classes3/com/samsung/android/settings/softwareupdate/SoftwareUpdateVariant\$3.smali" "return" \
        'isFotaSupported(Landroid/content/Context;)Z' \
        'false'
fi

LOG "[DIAG] Software update patches completed"

# Always show One UI minor version
SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "smali_classes3/com/samsung/android/settings/deviceinfo/softwareinfo/OneUIVersionPreferenceController.smali" "replace" \
    'isDeviceWithMicroVersion()Z' \
    'move-result p0' \
    'const/4 p0, 0x1'

# Show real device model number
SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
    "smali_classes3/com/samsung/android/settings/deviceinfo/aboutphone/ModelNameGetter.smali" "replace" \
    'getModelName()Ljava/lang/String;' \
    'ro.product.model' \
    'ro.boot.em.model'

LOG_STEP_IN "- Adding UN1CA Settings"

# Dynamically patch SecSettings
# - Add missing/non-xml files in place
# - Patch existing files
#   - Use the first line of the file to tell sed how to apply the rest of the content
#   - Exception made for files under *res/values* where the "resources" tag gets nuked
while IFS= read -r f; do
    f="${f//$MODPATH\/SecSettings.apk\//}"

    if [ ! -f "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f" ] || \
            [[ "$f" != *".xml" ]]; then
        LOG "- Adding \"$f\" to /system/system/priv-app/SecSettings.apk"
        EVAL "mkdir -p \"$(dirname "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f")\""
        EVAL "cp -a \"$MODPATH/SecSettings.apk/${f//\$/\\$}\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/${f//\$/\\$}\""
    else
        LOG "- Patching \"$f\" in /system/system/priv-app/SecSettings.apk"
        if [[ "$f" == *"res/values"* ]]; then
            PATCH_INST="/<\/resources>/i"
            CONTENT="$(sed -e "/?xml/d" -e "/resources>/d" "$MODPATH/SecSettings.apk/$f")"
        else
            PATCH_INST="$(head -n 1 "$MODPATH/SecSettings.apk/$f")"
            CONTENT="$(tail -n +2 "$MODPATH/SecSettings.apk/$f")"
        fi
        CONTENT="$(sed -e "s/\"/\\\\\"/g" -e "s/\\$/\\\\$/g" -e "s/ /\\\ /g" -e "s/\\\\n/\\\\\\\\\n/g" <<< "$CONTENT")"
        CONTENT="$(sed -E ':a;N;$!ba;s/\r{0,1}\n/\\n/g' <<< "$CONTENT")"
        EVAL "sed -i \"$PATCH_INST $CONTENT\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f\""
    fi
done < <(find "$MODPATH/SecSettings.apk" -type f)

LOG "[DIAG] UN1CA Settings integration completed"

# Diagnostic: SecSettingsIntelligence
INTEL_APK="system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk"
INTEL_BASE="$APKTOOL_DIR/system/priv-app/SecSettingsIntelligence/SecSettingsIntelligence.apk"
INTEL_SMALI="smali_classes2/com/samsung/android/settings/intelligence/search/categorizing/TopLevelKeysCollector.smali"

LOG "[DIAG] Checking SecSettingsIntelligence APK"

if [ -f "$WORK_DIR/system/$INTEL_APK" ]; then
    LOG "[DIAG] APK exists"
else
    LOG "[DIAG] ERROR: APK missing: $WORK_DIR/system/$INTEL_APK"
    false
fi

LOG "[DIAG] Starting SecSettingsIntelligence decode"
DECODE_APK "system" "$INTEL_APK"
LOG "[DIAG] APK decode completed"

LOG "[DIAG] Checking TopLevelKeysCollector.smali"

if [ -f "$INTEL_BASE/$INTEL_SMALI" ]; then
    LOG "[DIAG] Smali file exists"
else
    LOG "[DIAG] ERROR: Smali file missing: $INTEL_BASE/$INTEL_SMALI"
    false
fi

LOG "[DIAG] Applying Smali patch 1"

SMALI_PATCH "system" "$INTEL_APK" \
    "$INTEL_SMALI" "replace" \
    '<init>(Landroid/content/Context;)V' \
    '.locals 37' \
    '.locals 38' \
    > /dev/null

LOG "[DIAG] Smali patch 1 completed"

LOG "[DIAG] Applying Smali patch 2"

SMALI_PATCH "system" "$INTEL_APK" \
    "$INTEL_SMALI" "replace" \
    '<init>(Landroid/content/Context;)V' \
    'filled-new-array/range {v1 .. v36}, [Ljava/lang/String;' \
    '    const-string v37, "top_level_unica"\n\n    filled-new-array/range {v1 .. v37}, [Ljava/lang/String;' \
    > /dev/null

LOG "[DIAG] Smali patch 2 completed"

LOG "[DIAG] Applying Smali patch 2"

SMALI_PATCH "system" "$INTEL_APK" \
    "$INTEL_SMALI" "replace" \
    '<init>(Landroid/content/Context;)V' \
    'filled-new-array/range {v1 .. v36}, [Ljava/lang/String;' \
    '    const-string v37, "top_level_unica"\n\n    filled-new-array/range {v1 .. v37}, [Ljava/lang/String;' \
    > /dev/null

LOG "[DIAG] Smali patch 2 completed"

# Show Vulkan renderer toggle if required
LOG "[DIAG] Checking Vulkan configuration"

if [[ "$(GET_PROP "ro.hwui.use_vulkan")" != "true" ]]; then
    SET_PROP "system" "persist.sys.unica.vulkan" "false"
fi

unset PATCH_INST CONTENT INTEL_APK INTEL_BASE INTEL_SMALI

LOG "[DIAG] Settings module completed successfully"

LOG_STEP_OUT
