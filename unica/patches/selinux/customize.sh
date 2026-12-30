# UN1CA SELinux entries removal list
# - Append new type entries to the ENTRIES list
# - Add the EXACT type entry, DO NOT just add a common pattern
# - DO NOT add the API version at the end of the entry
# - DO NOT add any parenthesis or statements
# - DO NOT add unnecessary types or remove existing ones unless no longer needed

# One UI 8.5 additions
ENTRIES+="
heatmap_default
heatmap_default_exec
sec_diag
sec_diag_exec
vendor_display_notch_prop
vendor_hal_systemhelper_hwservice
vendor_sys_qti_display
vendor_systemhelper_app
"

DUPLICATES+="
init.svc.vendor.wvkprov_server_hal
"

SERVICE_DUPLICATES+="
vendor.samsung.frameworks.codecsolution.ISehCodecSolution/default
"

# One UI 7.0 additions
ENTRIES+="
attiqi_app
attiqi_app_data_file
ker_app
kpp_app
kpp_data_file
"

# One UI 6.1.1 additions
ENTRIES+="
hal_dsms_default
hal_dsms_default_exec
proc_compaction_proactiveness
sbauth
sbauth_exec
"

# One UI 5.1.1 additions
ENTRIES+="
audiomirroring
audiomirroring_exec
audiomirroring_service
fabriccrypto
fabriccrypto_exec
fabriccrypto_data_file
hal_dsms_service
uwb_regulation_skip_prop
"

# [

GET_SYSTEM_EXT()
{
    if $TARGET_OS_BUILD_SYSTEM_EXT_PARTITION; then
        echo "system_ext"
    else
        echo "system/system/system_ext"
    fi
}

CIL_NAME="$(head -n 1 "$WORK_DIR/vendor/etc/selinux/plat_sepolicy_vers.txt" 2>/dev/null)"

PATCHED=false

if [ -z "$CIL_NAME" ]; then
    LOGW "Could not determine SELinux mapping version"
fi

# ---------------------------------------------------------
# Do not import the target firmware's original PLAT mapping.
#
# The target mapping belongs to the S21 platform policy.
# The active system policy comes from the S24+ donor.
# Importing the target mapping would introduce references
# to platform types that do not exist in the donor policy.
#
# GEN_COMPAT_MAPPING below generates the vendor API mapping
# from the donor platform mapping instead.
# ---------------------------------------------------------

LOG "- Using donor-compatible PLAT mapping generation"

# ---------------------------------------------------------
# Prefer target firmware original SYSTEM_EXT mappings.
# ---------------------------------------------------------

SYSEXT_MAP="$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping"

for f in "$CIL_NAME.cil" "$CIL_NAME.compat.cil"; do
    [ -n "$CIL_NAME" ] || continue
    [ -f "$SYSEXT_MAP/$f" ] && continue

    if ADD_TO_WORK_DIR "$TARGET_FIRMWARE" system_ext \
        "etc/selinux/mapping/$f" \
        0 0 644 "u:object_r:system_file:s0" 2>/dev/null; then
        LOG "- Using $f (system_ext) from target firmware"
        PATCHED=true
    else
        LOGW "Target firmware system_ext mapping not available: $f"
    fi
done

# ---------------------------------------------------------
# Generate missing legacy vendor-API mappings.
# Generation errors must not stop the ROM build.
# ---------------------------------------------------------

GEN_COMPAT_MAPPING()
{
    local DIR="$1"
    local WITH_TYPES="$2"
    local BASE
    local PLATFORM=()
    local REL
    local PARTITION
    local NEED_MAIN=false
    local NEED_COMPAT=false
    local f

    if [ ! -d "$DIR" ]; then
        LOGW "SELinux mapping directory not found: ${DIR#"$WORK_DIR"/}"
        return 0
    fi

    [ -f "$DIR/$CIL_NAME.cil" ] || NEED_MAIN=true
    [ -f "$DIR/$CIL_NAME.compat.cil" ] || NEED_COMPAT=true

    if ! $NEED_MAIN && ! $NEED_COMPAT; then
        return 0
    fi

    BASE="$(find "$DIR" -maxdepth 1 -type f \
        -name "[0-9]*.[0-9]*.cil" \
        ! -name "*.compat.cil" -printf "%f\n" |
        sed 's/\.cil$//' |
        sort -V |
        awk -v v="$CIL_NAME" '$0 + 0 > v + 0 { print; exit }')"

    if [ -z "$BASE" ]; then
        LOGW "No newer SELinux mapping available to derive $CIL_NAME from in ${DIR#"$WORK_DIR"/}"
        return 0
    fi

    if $WITH_TYPES && $NEED_MAIN; then
        [ -f "$WORK_DIR/system/system/etc/selinux/plat_sepolicy.cil" ] &&
            PLATFORM+=("$WORK_DIR/system/system/etc/selinux/plat_sepolicy.cil")

        [ -f "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil" ] &&
            PLATFORM+=("$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil")
    fi

    if $NEED_MAIN; then
        LOG "- Generating ${DIR#"$WORK_DIR"/}/$CIL_NAME.cil from $BASE.cil"

        if python3 "$SRC_DIR/unica/patches/selinux/gen_compat_mapping.py" \
            "$DIR/$BASE.cil" \
            "$DIR/$CIL_NAME.cil" \
            "$BASE" \
            "$CIL_NAME" \
            "$WORK_DIR/vendor/etc/selinux/plat_pub_versioned.cil" \
            "${PLATFORM[@]}"; then
            PATCHED=true
        else
            LOGW "Failed to generate $CIL_NAME.cil in ${DIR#"$WORK_DIR"/}"
        fi
    fi

    if $NEED_COMPAT && [ -f "$DIR/$BASE.compat.cil" ]; then
        LOG "- Generating ${DIR#"$WORK_DIR"/}/$CIL_NAME.compat.cil from $BASE.compat.cil"

        if python3 "$SRC_DIR/unica/patches/selinux/gen_compat_mapping.py" \
            "$DIR/$BASE.compat.cil" \
            "$DIR/$CIL_NAME.compat.cil" \
            "$BASE" \

# ---------------------------------------------------------
# Validate exact-version SELinux mappings.
#
# Never synthesize an older vendor API mapping from a newer
# donor mapping. Missing mappings are fatal.
# ---------------------------------------------------------

GEN_COMPAT_MAPPING()
{
    local DIR="$1"
    local LABEL="$2"
    local MAPPING
    local COMPAT

    if [ -z "$CIL_NAME" ]; then
        LOGW "SELinux vendor API version is unknown"
        return 1
    fi

    if [ ! -d "$DIR" ]; then
        LOGW "SELinux mapping directory missing: ${DIR#$WORK_DIR/}"
        return 1
    fi

    MAPPING="$DIR/$CIL_NAME.cil"
    COMPAT="$DIR/$CIL_NAME.compat.cil"

    if [ ! -s "$MAPPING" ]; then
        LOGW "Required exact-version $LABEL mapping missing: ${MAPPING#$WORK_DIR/}"
        LOGW "Refusing unsafe cross-version mapping generation"
        return 1
    fi

    if ! grep -qE '^[[:space:]]*\(typeattributeset[[:space:]]' "$MAPPING"; then
        LOGW "SELinux mapping contains no typeattributeset entries: ${MAPPING#$WORK_DIR/}"
        return 1
    fi

    if [ -e "$COMPAT" ] && [ ! -s "$COMPAT" ]; then
        LOGW "SELinux compatibility mapping is empty: ${COMPAT#$WORK_DIR/}"
        return 1
    fi

    LOG "- Validated exact-version $LABEL mapping: $CIL_NAME"
    return 0
}

if [ -z "$CIL_NAME" ] || \
        [ ! -s "$WORK_DIR/vendor/etc/selinux/plat_pub_versioned.cil" ]; then
    LOGW "Target vendor public SELinux policy or API version missing"
    exit 1
fi

GEN_COMPAT_MAPPING \
    "$WORK_DIR/system/system/etc/selinux/mapping" "platform" || {
        LOGW "Fatal: platform SELinux mapping validation failed"
        exit 1
    }

GEN_COMPAT_MAPPING \
    "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping" "system_ext" || {
        LOGW "Fatal: system_ext SELinux mapping validation failed"
        exit 1
    }


# ---------------------------------------------------------
# Audit generated legacy SELinux mapping attributes.
# This step is diagnostic only and does not modify policy.
# ---------------------------------------------------------

LEGACY_MAPPING_AUDIT="$SRC_DIR/unica/patches/selinux/fix_legacy_mapping.py"

if [ -f "$LEGACY_MAPPING_AUDIT" ]; then
    if [ -n "$CIL_NAME" ] && \
            [ -s "$WORK_DIR/system/system/etc/selinux/mapping/$CIL_NAME.cil" ]; then
        LOG "- Auditing legacy SELinux mapping attributes"

        LEGACY_MAPPING_ARGS=(
        "$WORK_DIR/vendor/etc/selinux/plat_pub_versioned.cil"
        "$WORK_DIR/system/system/etc/selinux/mapping/$CIL_NAME.cil"
        "$WORK_DIR/system/system/etc/selinux/plat_sepolicy.cil"
        "$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"
    )

        for f in \
            "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil" \
            "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.cil" \
            "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.compat.cil" \
            "$WORK_DIR/product/etc/selinux/product_sepolicy.cil" \
            "$WORK_DIR/product/etc/selinux/mapping/$CIL_NAME.cil" \
            "$WORK_DIR/product/etc/selinux/mapping/$CIL_NAME.compat.cil" \
            "$WORK_DIR/system/system/etc/selinux/mapping/$CIL_NAME.compat.cil" \
            "$WORK_DIR/odm/etc/selinux/odm_sepolicy.cil"; do
            [ -s "$f" ] && LEGACY_MAPPING_ARGS+=("$f")
        done

        if python3 "$LEGACY_MAPPING_AUDIT" "${LEGACY_MAPPING_ARGS[@]}" \
            > "$WORK_DIR/legacy_mapping_audit.txt" 2>&1; then
            cat "$WORK_DIR/legacy_mapping_audit.txt"
        else
            LOGW "Legacy SELinux mapping audit detected an issue"
            cat "$WORK_DIR/legacy_mapping_audit.txt"
        fi

        unset LEGACY_MAPPING_ARGS
    else
        LOGW "Legacy SELinux mapping audit skipped: platform mapping missing"
    fi
else
    LOGW "Legacy mapping audit script not found"
fi

SELINUX_DIRS="
$WORK_DIR/system/system/etc/selinux
$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux
$WORK_DIR/product/etc/selinux
"

VENDOR_API_LIST="$(for d in $SELINUX_DIRS; do
    [ -d "$d/mapping" ] || continue
    find "$d/mapping" -type f -printf "%f\n"
done | sed '/\.compat\.cil$/d' | sed 's/\.cil$//' | sed 's/\./_/g' | sort -u)"

# ]

# ---------------------------------------------------------
# Remove unsupported SELinux entries.
# ---------------------------------------------------------

for e in $ENTRIES; do
    if ! grep -q -F "(type $e)" \
        "$WORK_DIR/vendor/etc/selinux/plat_pub_versioned.cil" 2>/dev/null; then

        for d in $SELINUX_DIRS; do
            MAPPING_FILE="$d/mapping/$CIL_NAME.cil"
            [ -f "$MAPPING_FILE" ] || continue

            if ! grep -q -F "($e)" "$MAPPING_FILE" && \
                    ! grep -q -F "${e}_" "$MAPPING_FILE"; then
                continue
            fi

            PATCHED=true
            LOG "- \"$e\" SELinux entry not supported in ${d#$WORK_DIR/}. Removing"

            sed -i "/($e)/d" "$MAPPING_FILE"

            for a in $VENDOR_API_LIST; do
                sed -i "/${e}_${a}/d" "$MAPPING_FILE"
            done
        done

        for f in \
            "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil" \
            "$WORK_DIR/product/etc/selinux/product_sepolicy.cil" \
            "$WORK_DIR/system/system/etc/selinux/plat_sepolicy.cil"; do

            [ -f "$f" ] || continue

            if grep -q "genfscon.*$e" "$f"; then
                PATCHED=true
                sed -i "/genfscon.*$e/d" "$f"
            fi
        done
    fi
done

# ---------------------------------------------------------
# Remove undeclared mapping attributes.
# ---------------------------------------------------------

_CLEAN_UNDECLARED_MAPPING_ATTRS()
{
    local MAPPING_FILE="$1"
    local ATTR_LIST
    local ATTR
    local ATTR_REGEX

    [ -f "$MAPPING_FILE" ] || return 0

    ATTR_LIST="$(mktemp)"

    {
        grep -o -E '[A-Za-z0-9_.+/@:-]+_([0-9]+_0|[0-9]{6})' \
            "$MAPPING_FILE" || true
    } | sort -u > "$ATTR_LIST"

    while read -r ATTR; do
        [ "$ATTR" ] || continue

        if grep -q -F "(typeattribute $ATTR)" "$MAPPING_FILE" || \
                grep -q -F "(typeattribute $ATTR)" \
                    "$WORK_DIR/vendor/etc/selinux/plat_pub_versioned.cil"; then
            continue
        fi

        ATTR_REGEX="$(sed 's/[][\/.^$*+?{}|()]/\\&/g' <<< "$ATTR")"

        PATCHED=true
        LOG "- \"$ATTR\" SELinux mapping attribute not declared by target vendor. Removing"

        sed -i "/$ATTR_REGEX/d" "$MAPPING_FILE"
    done < "$ATTR_LIST"

    rm -f "$ATTR_LIST"
}

for d in $SELINUX_DIRS; do
    _CLEAN_UNDECLARED_MAPPING_ATTRS "$d/mapping/$CIL_NAME.cil"
done

# ---------------------------------------------------------
# Remove duplicate property contexts.
# ---------------------------------------------------------

for e in $DUPLICATES; do
    if grep -q "^$e.*" \
        "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_property_contexts" 2>/dev/null; then

        if grep -q "^$e.*" \
            "$WORK_DIR/vendor/etc/selinux/vendor_property_contexts" 2>/dev/null; then

            PATCHED=true
            LOG "- \"$e\" SELinux duplicate entry found. Removing"

            sed -i "s/^$e/#SEC_DUPLICATE: $e/g" \
                "$WORK_DIR/vendor/etc/selinux/vendor_property_contexts"
        fi
    fi
done

# ---------------------------------------------------------
# Remove duplicate service contexts.
# ---------------------------------------------------------

for e in $SERVICE_DUPLICATES; do
    if grep -q "^$e.*" \
        "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_service_contexts" 2>/dev/null; then

        if grep -q "^$e.*" \
            "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" 2>/dev/null; then

            PATCHED=true
            LOG "- \"$e\" SELinux duplicate service found. Removing"

            sed -i "s|^$e|#SEC_DUPLICATE: $e|g" \
                "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts"
        fi
    fi
done

# ---------------------------------------------------------
# Add missing vendor service contexts.
# ---------------------------------------------------------

LOG_STEP_IN "- Adding missing vendor service contexts"

_TYPE_EXISTS()
{
    grep -R -q -F "(type $1)" \
        "$WORK_DIR/system/system/etc/selinux" \
        "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux" \
        "$WORK_DIR/system_ext/etc/selinux" \
        "$WORK_DIR/system/system_ext/etc/selinux" \
        "$WORK_DIR/system/system/system_ext/etc/selinux" \
        "$WORK_DIR/product/etc/selinux" \
        "$WORK_DIR/vendor/etc/selinux" 2>/dev/null
}

_CIL_SYMBOL_EXISTS()
{
    _TYPE_EXISTS "$1" || \
        grep -R -q -F "(typeattribute $1)" \
            "$WORK_DIR/system/system/etc/selinux" \
            "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux" \
            "$WORK_DIR/system_ext/etc/selinux" \
            "$WORK_DIR/system/system_ext/etc/selinux" \
            "$WORK_DIR/system/system/system_ext/etc/selinux" \
            "$WORK_DIR/product/etc/selinux" \
            "$WORK_DIR/vendor/etc/selinux" 2>/dev/null
}

_APPEND_CONTEXT()
{
    local FILE="$1"
    local NAME="$2"
    local TYPE="$3"

    if [ ! -f "$FILE" ]; then
        LOGW "SELinux context file not found: ${FILE#$WORK_DIR/}"
        return 0
    fi

    if ! _TYPE_EXISTS "$TYPE"; then
        LOGW "SELinux type not found for $NAME: $TYPE"
        return 0
    fi

    if ! grep -q -F "$NAME" "$FILE"; then
        PATCHED=true
        LOG "- Adding $NAME -> $TYPE"
        printf "%-80s u:object_r:%s:s0\n" "$NAME" "$TYPE" >> "$FILE"
    fi
}

_APPEND_SEAPP_CONTEXT()
{
    local FILE="$1"
    local RULE="$2"

    [ -f "$FILE" ] || return 0

    if ! grep -q -F "$RULE" "$FILE"; then
        PATCHED=true
        LOG "- Adding SELinux app context: $RULE"
        printf "%s\n" "$RULE" >> "$FILE"
    fi
}

_APPEND_PROP_ALLOW()
{
    local FILE="$1"
    local DOMAIN="$2"
    local TYPE="$3"
    local RULE

    [ -f "$FILE" ] || return 0

    if ! _CIL_SYMBOL_EXISTS "$DOMAIN"; then
        LOGW "SELinux domain not found for property allow: $DOMAIN"
        return 0
    fi

    if ! _CIL_SYMBOL_EXISTS "$TYPE"; then
        LOGW "SELinux property type not found for $DOMAIN: $TYPE"
        return 0
    fi

    RULE="(allow $DOMAIN $TYPE (property_service (set)))"

    if ! grep -q -F "$RULE" "$FILE"; then
        PATCHED=true
        LOG "- Allowing $DOMAIN to set $TYPE"
        printf "%s\n" "$RULE" >> "$FILE"
    fi

    RULE="(allow $DOMAIN $TYPE (file (read getattr map open)))"

    if ! grep -q -F "$RULE" "$FILE"; then
        PATCHED=true
        printf "%s\n" "$RULE" >> "$FILE"
    fi
}

_APPEND_CIL_RULE()
{
    local FILE="$1"
    local RULE="$2"

    [ -f "$FILE" ] || return 0

    if ! grep -q -F "$RULE" "$FILE"; then
        PATCHED=true
        LOG "- Adding SELinux rule: $RULE"
        printf "%s\n" "$RULE" >> "$FILE"
    fi
}

_APPEND_SERVICE_FIND()
{
    local FILE="$1"
    local SOURCE="$2"
    local TARGET="$3"

    if ! _CIL_SYMBOL_EXISTS "$SOURCE"; then
        LOGW "SELinux domain not found for service allow: $SOURCE"
        return 0
    fi

    if ! _CIL_SYMBOL_EXISTS "$TARGET"; then
        LOGW "SELinux service type not found for $SOURCE: $TARGET"
        return 0
    fi

    _APPEND_CIL_RULE "$FILE" \
        "(allow $SOURCE $TARGET (service_manager (find)))"
}

_APPEND_HWSERVICE_FIND()
{
    local FILE="$1"
    local SOURCE="$2"
    local TARGET="$3"

    if ! _CIL_SYMBOL_EXISTS "$SOURCE"; then
        LOGW "SELinux domain not found for hwservice allow: $SOURCE"
        return 0
    fi

    if ! _CIL_SYMBOL_EXISTS "$TARGET"; then
        LOGW "SELinux hwservice type not found for $SOURCE: $TARGET"
        return 0
    fi

    _APPEND_CIL_RULE "$FILE" \
        "(allow $SOURCE $TARGET (hwservice_manager (find)))"
}

_APPEND_PROCESS_ALLOW()
{
    local FILE="$1"
    local SOURCE="$2"
    local TARGET="$3"
    local PERMS="$4"

    if ! _CIL_SYMBOL_EXISTS "$SOURCE"; then
        LOGW "SELinux domain not found for process allow: $SOURCE"
        return 0
    fi

    if [[ "$TARGET" != "self" ]] && ! _CIL_SYMBOL_EXISTS "$TARGET"; then
        LOGW "SELinux target not found for process allow: $TARGET"
        return 0
    fi

    _APPEND_CIL_RULE "$FILE" \
        "(allow $SOURCE $TARGET (process ($PERMS)))"
}

SYSTEM_EXT_SEPOLICY="$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil"
VENDOR_SEPOLICY="$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"

SYSTEM_EXT_SEAPP_RULE="user=oem_5959 seinfo=platform name=com.samsung.android.kgclient domain=kg_app type=app_data_file levelFrom=user"

for SYSTEM_EXT_SEAPP in \
    "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_seapp_contexts" \
    "$WORK_DIR/system_ext/etc/selinux/system_ext_seapp_contexts" \
    "$WORK_DIR/system/system_ext/etc/selinux/system_ext_seapp_contexts" \
    "$WORK_DIR/system/system/system_ext/etc/selinux/system_ext_seapp_contexts"; do

    _APPEND_SEAPP_CONTEXT "$SYSTEM_EXT_SEAPP" "$SYSTEM_EXT_SEAPP_RULE"
done

# ---------------------------------------------------------
# Restore missing Samsung and vendor service context entries.
# ---------------------------------------------------------

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.samsung.hardware.security.vaultkeeper.ISehVaultKeeper/default" \
    "VaultKeeper_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.samsung.hardware.security.hermes.ISehHermesCommand/default" \
    "Hermes_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.samsung.hardware.sysinput.ISehSysInputDev/default" \
    "SemInputDeviceManager_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.samsung.hardware.radio.bridge.ISehRadioBridge/slot1" \
    "hal_radio_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.samsung.hardware.radio.bridge.ISehRadioBridge/slot2" \
    "hal_radio_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.samsung.hardware.bluetooth.audio.ISehBluetoothAudioProviderFactory/default" \
    "hal_audio_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.samsung.hardware.nfc_aidl.ISehNfc/default" \
    "hal_nfc_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "android.hardware.security.keymint.IRemotelyProvisionedComponent/strongbox" \
    "hal_remotelyprovisionedcomponent_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.qti.hardware.display.config.IDisplayConfig/default" \
    "vendor_hal_displayconfig_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_service_contexts" \
    "vendor.qti.hardware.display.aiqe.IDisplayAiqe/default" \
    "vendor_hal_displayconfig_service"

_APPEND_CONTEXT "$WORK_DIR/vendor/etc/selinux/vendor_hwservice_contexts" \
    "vendor.display.config::IDisplayConfig" \
    "hal_vendor_configstore_hwservice"

_APPEND_CONTEXT "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_service_contexts" \
    "vendor.samsung.hardware.kg30.ISehKg30/default" \
    "knoxguard_service"

_APPEND_CONTEXT "$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_service_contexts" \
    "vendor.samsung.hardware.khdm.ISehKhdm/default" \
    "EDM_Policy_service"

_APPEND_CONTEXT "$WORK_DIR/system/system/etc/selinux/plat_service_contexts" \
    "android.hardware.bluetooth.ranging.IBluetoothChannelSounding/samsung" \
    "hal_bluetooth_service"

# ---------------------------------------------------------
# Additional property and service permissions.
# ---------------------------------------------------------

_APPEND_PROP_ALLOW "$SYSTEM_EXT_SEPOLICY" "emservice" "vendor_em_tstate_prop"
_APPEND_PROP_ALLOW "$SYSTEM_EXT_SEPOLICY" "emservice" "em_version_prop"
_APPEND_PROP_ALLOW "$SYSTEM_EXT_SEPOLICY" "hermesd" "vendor_securehw_prop"
_APPEND_PROP_ALLOW "$SYSTEM_EXT_SEPOLICY" "hermesd" "vendor_securenvm_prop"
_APPEND_PROP_ALLOW "$SYSTEM_EXT_SEPOLICY" "snap_utility" "cache_status_prop"
_APPEND_PROP_ALLOW "$SYSTEM_EXT_SEPOLICY" "system_app" "logpersistd_logging_prop"
_APPEND_PROP_ALLOW "$VENDOR_SEPOLICY" "macloader" "vendor_default_prop_30_0"

_APPEND_SERVICE_FIND "$SYSTEM_EXT_SEPOLICY" "samsungpowersoundplay" "audio_service"
_APPEND_HWSERVICE_FIND "$VENDOR_SEPOLICY" "hal_audio_default" "system_suspend_hwservice_30_0"

_APPEND_PROCESS_ALLOW "$SYSTEM_EXT_SEPOLICY" "adbd" "self" "setcurrent"

if [ "${DEBUG:-false}" = "true" ]; then
    LOGW "Debug build: enabling the explicit adbd -> su dyntransition"
    _APPEND_PROCESS_ALLOW "$SYSTEM_EXT_SEPOLICY" "adbd" "su" "dyntransition"
fi

_APPEND_PROCESS_ALLOW "$SYSTEM_EXT_SEPOLICY" "adbd" "adbd_tradeinmode" "dyntransition"

VENDOR_SEPOLICY="$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"

if _TYPE_EXISTS "heatmap_default" && _TYPE_EXISTS "app_efs_file"; then
    _APPEND_CIL_RULE "$VENDOR_SEPOLICY" \
        "(allow heatmap_default app_efs_file (dir (search open read getattr)))"

    _APPEND_CIL_RULE "$VENDOR_SEPOLICY" \
        "(allow heatmap_default app_efs_file (file (open read write getattr lock ioctl map)))"
fi

# ---------------------------------------------------------
# SELinux CIL policy compilation check.
# Non-fatal: compilation errors are logged, build continues.
# ---------------------------------------------------------

SEPOLICY_COMPILE_CHECK()
{
    local SECILC
    local POLICY_VERSION
    local PLAT_POLICY
    local PLAT_MAPPING
    local PLAT_COMPAT
    local SYSEXT_POLICY
    local SYSEXT_MAPPING
    local SYSEXT_COMPAT
    local PRODUCT_POLICY
    local PRODUCT_MAPPING
    local PRODUCT_COMPAT
    local VENDOR_POLICY
    local PLAT_PUB_VERSIONED
    local ODM_POLICY
    local TMP_POLICY
    local COMPILE_LOG
    local f
    local -a CMD=()

    SECILC="${BERKYT_SECILC:-$(command -v secilc 2>/dev/null || true)}"

    if [ -z "$SECILC" ]; then
        LOGW "secilc not installed; SELinux compilation check skipped"
        return 0
    fi

    if [ -z "$CIL_NAME" ]; then
        LOGW "SELinux mapping version unknown; compilation check skipped"
        return 0
    fi

# FlopKernel 5.4 floppy-main supports binary policy versions up to 31.
# This is independent of the Android platform mapping version.

POLICY_VERSION="${BERKYT_SEPOLICY_VERS:-31}"

if ! [[ "$POLICY_VERSION" =~ ^[0-9]+$ ]] || \
        (( POLICY_VERSION < 15 || POLICY_VERSION > 31 )); then
    LOGW "Invalid or unsupported SELinux binary policy version: $POLICY_VERSION"
    return 0
fi

    PLAT_POLICY="$WORK_DIR/system/system/etc/selinux/plat_sepolicy.cil"
    PLAT_MAPPING="$WORK_DIR/system/system/etc/selinux/mapping/$CIL_NAME.cil"
    PLAT_COMPAT="$WORK_DIR/system/system/etc/selinux/mapping/$CIL_NAME.compat.cil"

    SYSEXT_POLICY="$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/system_ext_sepolicy.cil"
    SYSEXT_MAPPING="$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.cil"
    SYSEXT_COMPAT="$WORK_DIR/$(GET_SYSTEM_EXT)/etc/selinux/mapping/$CIL_NAME.compat.cil"

    PRODUCT_POLICY="$WORK_DIR/product/etc/selinux/product_sepolicy.cil"
    PRODUCT_MAPPING="$WORK_DIR/product/etc/selinux/mapping/$CIL_NAME.cil"
    PRODUCT_COMPAT="$WORK_DIR/product/etc/selinux/mapping/$CIL_NAME.compat.cil"

    VENDOR_POLICY="$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"
    PLAT_PUB_VERSIONED="$WORK_DIR/vendor/etc/selinux/plat_pub_versioned.cil"
    ODM_POLICY="$WORK_DIR/odm/etc/selinux/odm_sepolicy.cil"

    # Check mandatory inputs before invoking the compiler.
    for f in \
        "$PLAT_POLICY" \
        "$PLAT_MAPPING" \
        "$VENDOR_POLICY" \
        "$PLAT_PUB_VERSIONED"; do

        if [ ! -s "$f" ]; then
            LOGW "Required SELinux compiler input missing: ${f#$WORK_DIR/}"
            return 0
        fi
    done

    TMP_POLICY="$(mktemp "${TMPDIR:-/tmp}/berkyt-sepolicy.XXXXXX")" || {
        LOGW "Could not create temporary SELinux policy output"
        return 0
    }

    COMPILE_LOG="${TMP_POLICY}.log"

    CMD=(
    "$SECILC"
    -m
    -M true
    -G
    -c "$POLICY_VERSION"
    -o "$TMP_POLICY"
    -f /dev/null
    "$PLAT_POLICY"
    "$PLAT_MAPPING"
    )

    # Optional platform compatibility mapping.
    [ -s "$PLAT_COMPAT" ] && CMD+=("$PLAT_COMPAT")

    # Optional system_ext policy and mappings.
    [ -s "$SYSEXT_POLICY" ] && CMD+=("$SYSEXT_POLICY")
    [ -s "$SYSEXT_MAPPING" ] && CMD+=("$SYSEXT_MAPPING")
    [ -s "$SYSEXT_COMPAT" ] && CMD+=("$SYSEXT_COMPAT")

    # Optional product policy and mappings.
    [ -s "$PRODUCT_POLICY" ] && CMD+=("$PRODUCT_POLICY")
    [ -s "$PRODUCT_MAPPING" ] && CMD+=("$PRODUCT_MAPPING")
    [ -s "$PRODUCT_COMPAT" ] && CMD+=("$PRODUCT_COMPAT")

    # Vendor and public platform policy.
    CMD+=("$PLAT_PUB_VERSIONED")
    CMD+=("$VENDOR_POLICY")

    # Optional ODM policy.
    [ -s "$ODM_POLICY" ] && CMD+=("$ODM_POLICY")

    LOG "- Checking SELinux CIL policy compilation (version $POLICY_VERSION)"

    if "${CMD[@]}" >"$COMPILE_LOG" 2>&1; then
        LOG "- SELinux CIL policy compilation check passed"

        if [ -s "$COMPILE_LOG" ]; then
            cat "$COMPILE_LOG"
        fi
    else
        LOGW "SELinux CIL policy compilation check FAILED (non-fatal)"
        echo "========== SELINUX COMPILER OUTPUT =========="
        cat "$COMPILE_LOG"
        echo "============================================="
    fi

    rm -f "$TMP_POLICY" "$COMPILE_LOG"

    return 0
}

# Run after all SELinux policy and context modifications.
SEPOLICY_COMPILE_CHECK

LOG_STEP_OUT

if ! $PATCHED; then
    LOG "\033[0;33m! Nothing to do\033[0m"
fi

unset ENTRIES DUPLICATES SERVICE_DUPLICATES CIL_NAME PATCHED
unset SELINUX_DIRS VENDOR_API_LIST MAPPING_FILE
unset SYSTEM_EXT_SEPOLICY VENDOR_SEPOLICY SYSTEM_EXT_SEAPP SYSTEM_EXT_SEAPP_RULE
unset SYSEXT_MAP PLAT_MAP

unset -f GET_SYSTEM_EXT GEN_COMPAT_MAPPING
unset -f _CLEAN_UNDECLARED_MAPPING_ATTRS
unset -f _TYPE_EXISTS _CIL_SYMBOL_EXISTS
unset -f _APPEND_CONTEXT _APPEND_SEAPP_CONTEXT
unset -f _APPEND_PROP_ALLOW _APPEND_CIL_RULE
unset -f _APPEND_SERVICE_FIND _APPEND_HWSERVICE_FIND
unset -f _APPEND_PROCESS_ALLOW
unset -f SEPOLICY_COMPILE_CHECK
