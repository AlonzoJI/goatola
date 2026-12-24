#!/bin/sh
# Prints the certificate every build should use, or "-" to sign without one.
set -eu
identity=$(security find-identity -v -p codesigning | awk '/"Apple Development/ { print $2; exit }')
if [ -n "$identity" ]; then
    echo "$identity"
else
    echo "No Apple Development certificate, so macOS may ask for permissions again after each build. Run make signing for help." >&2
    echo "-"
fi
