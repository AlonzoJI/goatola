#!/bin/sh
# Checks the MCP server. Run by make check, or alone with sh mcp/check.sh from anywhere.
set -eu
cd "$(dirname "$0")/.."
build=${BUILD_DIR:-build}
mkdir -p "$build/packages"
build=$(cd "$build" && pwd)
echo "Testing mcp"

# The server needs a Node whose built-in SQLite can refuse writes, which came in 24.10.
new_enough='process.exit(typeof require("node:sqlite").DatabaseSync.prototype.setAuthorizer === "function" ? 0 : 1)'
for node in "$(command -v node || true)" /opt/homebrew/bin/node /usr/local/bin/node ""; do
    if [ -n "$node" ] && "$node" -e "$new_enough" 2>/dev/null; then break; fi
done
if [ -z "$node" ]; then
    echo "The MCP server needs Node 24.10 or later. Install it with brew install node." >&2
    exit 1
fi
PATH="$(dirname "$node"):$PATH"
export PATH

swift build --quiet --package-path mcp/test/library --scratch-path "$build/packages/mcp-library"
MAKE_LIBRARY="$(swift build --package-path mcp/test/library --scratch-path "$build/packages/mcp-library" --show-bin-path)/MakeLibrary"
export MAKE_LIBRARY

cd mcp
pnpm install --frozen-lockfile --silent
pnpm run --silent typecheck
pnpm run --silent test
