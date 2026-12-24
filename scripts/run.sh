#!/bin/sh
# Quits any open Goatola the normal way, then opens the new build.
set -eu
if pgrep -xq Goatola; then
    osascript -e 'quit app id "com.jaredalonzo.goatola"'
    tries=0
    while pgrep -xq Goatola; do
        tries=$((tries + 1))
        if [ "$tries" -gt 50 ]; then
            echo "Goatola is still open. Quit it, then run make run again." >&2
            exit 1
        fi
        sleep 0.2
    done
fi
open "$1"
