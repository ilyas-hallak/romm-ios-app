#!/bin/bash
# Checks whether a built app can send logs to the log server.
# Usage: check-remote-logs.sh <App.app> absent|present [RemoteLogs.xcconfig]
#   absent   for everything that goes to TestFlight or the App Store
#   present  for test builds, and to prove that the check finds what it looks for
# With a config file it also looks for its host names, user and password.
# Reports only the name of a value, never the value.
set -euo pipefail

app=${1:?app missing}
expected=${2:?absent or present}
config=${3:-}
[ -d "$app" ] || { echo "No app at $app"; exit 2; }
[ "$expected" = absent ] || [ "$expected" = present ] || { echo "Say absent or present"; exit 2; }

code=0
values=0
while IFS= read -r -d '' file; do
    if grep -qaE 'RemoteLog(Shipper|Configuration|Record)|insert/jsonline' "$file"; then
        echo "remote log code in ${file#"$app"/}"
        code=1
    fi
done < <(find "$app" -type f -print0)

settings=0
if [ -n "$(find "$app" -name 'RemoteLogs*')" ]; then
    echo "RemoteLogs settings file in the app"
    settings=1
fi

if [ -n "$config" ] && [ -f "$config" ]; then
    for key in REMOTE_LOG_HOST REMOTE_LOG_FALLBACK_HOST REMOTE_LOG_USER REMOTE_LOG_PASSWORD; do
        value=$(sed -n "s/^[[:space:]]*$key[[:space:]]*=[[:space:]]*//p" "$config" | tail -n 1 | sed 's/[[:space:]]*$//')
        [ -n "$value" ] || continue
        # As it is and as written into the settings file. Through a file
        # descriptor, an argument would show up in ps.
        escaped=$(printf '%s' "$value" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')
        if grep -rqaF -f <(printf '%s\n%s\n' "$value" "$escaped") "$app"; then
            echo "$key found in the app"
            values=1
        fi
    done
fi

if [ "$expected" = absent ]; then
    [ $((code + settings + values)) = 0 ] || { echo "FAILED: this build can send logs"; exit 1; }
    echo "OK: no trace of remote logs"
else
    [ "$code" = 1 ] || { echo "FAILED: remote log code is missing"; exit 1; }
    [ "$settings" = 1 ] || { echo "FAILED: no server settings, RemoteLogs.xcconfig missing or not filled in"; exit 1; }
    echo "OK: this build sends logs"
fi
