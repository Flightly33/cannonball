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

# Egg hatching system
cat > "$tmp/eggs_shared.project.json" <<J
{ "name": "Eggs", "tree": { "\$path": "$PWD/src/shared/Eggs" } }
J
cat > "$tmp/eggs_server.project.json" <<J
{ "name": "Eggs", "tree": { "\$path": "$PWD/src/server/Eggs" } }
J
cat > "$tmp/eggs_client.project.json" <<J
{ "name": "Eggs", "tree": { "\$path": "$PWD/src/client/Eggs" } }
J
rojo build "$tmp/eggs_shared.project.json" -o dist/ReplicatedStorage_Eggs.rbxm
rojo build "$tmp/eggs_server.project.json" -o dist/ServerScriptService_Eggs.rbxm
rojo build "$tmp/eggs_client.project.json" -o dist/StarterPlayerScripts_Eggs.rbxm

# VFX library (ReplicatedStorage.VFX)
cat > "$tmp/vfx.project.json" <<J
{ "name": "VFX", "tree": { "\$path": "$PWD/src/shared/VFX" } }
J
rojo build "$tmp/vfx.project.json" -o dist/ReplicatedStorage_VFX.rbxm
