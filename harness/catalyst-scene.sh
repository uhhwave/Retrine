#!/bin/sh
set -eu
plutil -insert UIApplicationSceneManifest -json "{\
    \"UIApplicationSupportsMultipleScenes\": false,\
    \"UISceneConfigurations\": {\"UIWindowSceneSessionRoleApplication\": [{\
        \"UISceneConfigurationName\": \"Default\",\
        \"UISceneDelegateClassName\": \"$2\"\
    }]}\
}" "$1/Contents/Info.plist"
