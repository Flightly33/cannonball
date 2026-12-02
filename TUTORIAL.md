# Starter Tutorial – Cannonball Jump Simulator

A drop-in first-time tutorial that fixes the three things new players get wrong:

| Problem seen in playtests | What the tutorial does |
|---|---|
| Players go to a random diving board | Glowing beam, bobbing arrow and outline lead to **their** board. Climbing a different board shows *"That's not your board yet!"* |
| Players walk off the end | Detects the walk-off and shows *"Press SPACE while standing ON the board"*, then sends them back to the board |
| Space bar doesn't launch | Optional `BoardJumpInput` bridge makes Space / mobile jump / gamepad A trigger **your** launch on any board (and turns walk-offs into launches) |

It shows once per player (saved in a DataStore), can be skipped at any time, adapts its wording to keyboard, touch or gamepad, and rings the mobile jump button.

## Steps the player sees

1. **Welcome, Cannonballer!** – follow the arrow to your diving board
2. **Now CANNONBALL!** – big pulsing `SPACE` / `TAP JUMP` / `PRESS A` hint
3. **SPLASH! +X coins!** – celebration after the first real splash
4. **Jump even higher!** – rings your Upgrades button *(optional)*
5. **You're a natural!** – done, saved, never shown again

## Install

### Option A – Studio only (no Rojo)
In Studio, right-click each service → **Insert from File…** and pick:

| File in `dist/` | Insert into |
|---|---|
| `ReplicatedStorage_Tutorial.rbxm` | **ReplicatedStorage** (must stay named `Tutorial`) |
| `ServerScriptService_Tutorial.rbxm` | **ServerScriptService** |
| `StarterPlayerScripts_Tutorial.rbxm` | **StarterPlayer → StarterPlayerScripts** |

### Option B – Rojo
`default.project.json` already maps everything. Run `rojo serve`, or `rojo build -o Tutorial.rbxl`.

## Required setup in your place (2 minutes)

1. **Tag your starter board model** `StarterBoard` (Properties → Tags, or the Tag Editor).
2. **Tag every diving board model** `DivingBoard`. This enables the wrong-board warning and the jump bridge.
3. **Add a `JumpZone` part to each board (recommended).** Make it an invisible, anchored, `CanCollide = false` part covering the walkable top of the board. Without it, the whole model's bounding box counts as "on the board".
4. **Add a `TutorialEntrance` part at the foot of the ladder or stairs (optional).** The beam points there while the player is below the board.
5. **Turn on DataStores for Studio testing.** Game Settings → Security → *Enable Studio Access to API Services*.
6. **If `Workspace.StreamingEnabled` is on**, set each board model's `ModelStreamingMode` to **Persistent**, so the client can always find it.

## Connect it to your jump code

The tutorial auto-detects launches (upward speed ≥ `LaunchMinUpwardVelocity`) and splashes (Terrain-water `Swimming` state, or `WaterSurfaceY` for Part water). Calling the hooks is more reliable.

**Client-side jump code:**
```lua
local TutorialAPI = require(game.ReplicatedStorage.Tutorial.TutorialClientAPI)
TutorialAPI.NotifyLaunched()          -- when the board launch starts
TutorialAPI.NotifySplash(coinsEarned) -- when they hit the water
```

**Server-side jump code:**
```lua
local TutorialService = require(game.ServerScriptService.Tutorial.TutorialService)
TutorialService.NotifyLaunched(player)
TutorialService.NotifySplash(player, coinsEarned)

-- Optional one-time completion reward (called once per player, ever):
TutorialService.OnCompleted = function(player, skipped)
	-- e.g. give 100 coins if not skipped
end
```

**Fix "Space doesn't launch"** by setting this in `TutorialConfig`:
```lua
Config.LaunchFromBoard = function(board, isWalkOff)
	game.ReplicatedStorage.Remotes.RequestLaunch:FireServer(board, isWalkOff) -- your existing launch remote
end
```
Your server must still check every launch: does the player own the board, are they standing near it, and are they past the cooldown?

> ⚠️ Without this bridge (or an equivalent fix in your own code), step 2 can't work. Players will press Space, hop off the board and see the "walked off" message.

## Configuration
Everything lives in `ReplicatedStorage.Tutorial.TutorialConfig`: text, colours, font, tags, detection thresholds, the upgrade-button path (`UpgradeButtonPath = {"HUD", "Buttons", "Upgrades"}`), and `GetBoardForPlayer` if boards are assigned per player.

- `AlwaysShowInStudio = true` replays the tutorial on every Studio play session. Live servers are unaffected.
- To show the tutorial to everyone again, bump `DataStoreName` (e.g. `_v2`).
- To add a "Replay tutorial" button, call `TutorialClientAPI.Restart()` from it.

## Testing

`lune run tests/smoke.luau` compiles every script and builds the real UI and guide against Roblox's class and property database. It also checks the board-zone geometry: on the board, a small hop, past the tip, under the board.

**Not covered by automated tests (test these in Studio):**
- the step flow end to end
- the DataStore save
- mobile layout (Device Emulator)
- how the beam and arrow look in your map

### Studio checklist
- [ ] New player sees the welcome card, beam, arrow and outline on the starter board
- [ ] Climbing a different board shows the wrong-board toast
- [ ] Standing on the starter board switches to "Now CANNONBALL!" with the correct key for your device
- [ ] Walking off the end shows the "walked off" toast and returns to step 1 (or launches, if the bridge is on)
- [ ] A real launch, then a splash, shows the SPLASH celebration with the coin amount
- [ ] Rejoining (with `AlwaysShowInStudio = false`) does not show the tutorial again
- [ ] Skip works at every step
- [ ] Device Emulator (phone): ring around the jump button, card readable, nothing off-screen
