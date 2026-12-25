#!/bin/sh
# Starts the practice server (server/practice/): matches against the bot for a
# page on this computer. Finds Godot itself; GODOT=/path/to/godot overrides.
#
#   ./tools/practice.sh            # http://127.0.0.1:8091, Ctrl+C stops it
#   TT_PRACTICE_PORT=9000 ./tools/practice.sh
set -eu
cd "$(dirname "$0")/.."

app=/Applications/Godot.app/Contents/MacOS/Godot
if [ -n "${GODOT:-}" ]; then
	godot=$GODOT
elif command -v godot >/dev/null 2>&1; then
	godot=godot
elif [ -x "$app" ]; then
	godot=$app
else
	echo "Godot was not found on PATH or at $app." >&2
	echo "Install Godot 4.7.2, or run: GODOT=/path/to/godot $0" >&2
	exit 1
fi

version=$("$godot" --version 2>/dev/null | tail -n 1) || version=unknown
case $version in
	4.7.*) ;;
	*) echo "Warning: this game is made for Godot 4.7.2; $godot is $version." >&2 ;;
esac

# Godot has to know every script by name before it can run the project. That
# list is made on first use, and again when a script is newer than it.
list=.godot/global_script_class_cache.cfg
if [ ! -f "$list" ] || [ -n "$(find common levels server style ui -name '*.gd' -newer "$list" -print | head -n 1)" ]; then
	echo "Preparing the project (the first time takes a minute or two)..."
	"$godot" --headless --editor --quit --path . >/dev/null 2>&1 || true
	[ -f "$list" ] && touch "$list"
fi

exec "$godot" --headless --path . res://server/practice/practice_server.tscn
