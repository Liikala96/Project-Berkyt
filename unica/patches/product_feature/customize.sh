        SECSETTINGS_PATH="$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk"
        SCREEN_RESOLUTION_CONTROLLER="$(find "$SECSETTINGS_PATH" -type f -path '*/com/samsung/android/settings/display/controller/ScreenResolutionPreferenceController.smali' -print -quit)"
        SCREEN_RESOLUTION_SINGLE_CONTROLLER="$(find "$SECSETTINGS_PATH" -type f -path '*/com/samsung/android/settings/display/controller/SecScreenResolutionSingleChoiceController.smali' -print -quit)"

        if [ -n "$SCREEN_RESOLUTION_CONTROLLER" ]; then
            SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "${SCREEN_RESOLUTION_CONTROLLER#"$SECSETTINGS_PATH"/}" "return" \
                "getAvailabilityStatus()I" \
                "3"
        fi
        if [ -n "$SCREEN_RESOLUTION_SINGLE_CONTROLLER" ]; then
            SMALI_PATCH "system" "system/priv-app/SecSettings/SecSettings.apk" \
                "${SCREEN_RESOLUTION_SINGLE_CONTROLLER#"$SECSETTINGS_PATH"/}" "return" \
                "getAvailabilityStatus()I" \
                "3"
        fi

        unset SECSETTINGS_PATH SCREEN_RESOLUTION_CONTROLLER SCREEN_RESOLUTION_SINGLE_CONTROLLER
