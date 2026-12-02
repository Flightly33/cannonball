#!/usr/bin/env bash
# Builds drag-and-drop .rbxm files into dist/ for people not using Rojo.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/shared.project.json" <<J
{ "name": "Tutorial", "tree": { "\$path": "$PWD/src/shared/Tutorial" } }
J
cat > "$tmp/server.project.json" <<J
{ "name": "Tutorial", "tree": { "\$path": "$PWD/src/server/Tutorial" } }
J
cat > "$tmp/client.project.json" <<J
{ "name": "TutorialClientScripts", "tree": { "\$className": "Folder",
  "TutorialClient": { "\$path": "$PWD/src/client/TutorialClient.client.luau" },
  "BoardJumpInput": { "\$path": "$PWD/src/client/BoardJumpInput.client.luau" } } }
J
rojo build "$tmp/shared.project.json" -o dist/ReplicatedStorage_Tutorial.rbxm
rojo build "$tmp/server.project.json" -o dist/ServerScriptService_Tutorial.rbxm
rojo build "$tmp/client.project.json" -o dist/StarterPlayerScripts_Tutorial.rbxm
