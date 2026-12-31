#!/bin/sh
# Build phase: puts RemoteLogs.plist into the app when remote logs are on.
# Never prints a value from the config file, build logs get shared.
set -eu

# This checkout's own file, else the one shared by all checkouts.
config="$SCRIPT_INPUT_FILE_0"
[ -f "$config" ] || config="$SCRIPT_INPUT_FILE_1"
output="$SCRIPT_OUTPUT_FILE_0"

# Also clears what an earlier build with the switch left behind.
rm -f "$output"

[ "${ROMM_REMOTE_LOGS:-NO}" = "YES" ] || exit 0

if [ "${ACTION:-build}" = "install" ]; then
    echo "error: ROMM_REMOTE_LOGS must be off for archives, they go to TestFlight and the App Store"
    exit 1
fi

if [ ! -f "$config" ]; then
    echo "note: no RemoteLogs.xcconfig, this build sends no logs"
    exit 0
fi

value() {
    sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$config" | tail -n 1 | sed 's/[[:space:]]*$//'
}
escaped() {
    value "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

if [ -z "$(value REMOTE_LOG_HOST)" ] || [ -z "$(value REMOTE_LOG_PASSWORD)" ]; then
    echo "warning: RemoteLogs.xcconfig is not filled in, this build sends no logs"
    exit 0
fi

port=$(value REMOTE_LOG_PORT)
fallback_port=$(value REMOTE_LOG_FALLBACK_PORT)
fallback_port=${fallback_port:-$port}
for number in "$port" "$fallback_port"; do
    case "$number" in
        ''|*[!0-9]*) echo "error: a port in RemoteLogs.xcconfig is not a number"; exit 1 ;;
    esac
done

endpoint() {
    printf '<dict><key>host</key><string>%s</string><key>port</key><integer>%s</integer></dict>\n' "$(escaped "$1")" "$2"
}

{
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<plist version="1.0"><dict><key>endpoints</key><array>'
    endpoint REMOTE_LOG_HOST "$port"
    [ -z "$(value REMOTE_LOG_FALLBACK_HOST)" ] || endpoint REMOTE_LOG_FALLBACK_HOST "$fallback_port"
    printf '</array><key>user</key><string>%s</string>\n' "$(escaped REMOTE_LOG_USER)"
    printf '<key>password</key><string>%s</string>\n' "$(escaped REMOTE_LOG_PASSWORD)"
    echo '</dict></plist>'
} > "$output"
echo "note: this build sends its logs to the configured server"
