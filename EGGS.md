# In-World Egg Hatching System

Players throw the egg from their hand. It lands, shakes, flashes, cracks, rises, spins and bursts, and the pet appears right there in the 3D world. There's no cutscene, no teleport and no camera lock, and nearby players watch it happen too.

## What happens when a player presses OPEN

| Phase | What you see | Time |
|---|---|---|
| Throw | Egg appears in the right hand, overhand throw (R6 and R15), egg leaves the hand, arcs and tumbles, lands with two small bounces | ~0.9 s |
| Stage 1: shaking | Slight wobbles, white flash on every shake, small particles, rumble | first ~35% of suspense |
| Stage 2: cracking | Shakes get faster and harder; more cracks appear with every shake; shell chips fly off | middle |
| Stage 3: final cracks | Rapid jitter; cracks glow in the rarity colour; egg lifts off the ground and spins faster; build-up sound | last 30% |
| Rise and burst | Egg rises spinning faster and faster → bright flash → shell shatters (particles plus tumbling shards) → shockwave ring (Rare and up) | ~1.1 s |
| Reveal | Pet pops out large, glows, then shrinks to follower size. Rarity sparkles, light rays (Epic and up), smoke burst (Legendary and up), camera shake for the owner (Epic and up) | per rarity |
| Name and chance | Floating billboard: **pet name** (rarity colour, outline, glow, pop animation) and **"1 in N"** (white) | per rarity |
| Handoff | Equipped pets glide straight into the follow system from where the reveal ended. If all slots are full, the pet hops into its owner | |

Suspense time (shaking and cracking) by rarity: Common 1.3 s · Uncommon 1.8 s · Rare 2.3 s · Epic 2.9 s · Legendary 3.4 s · Mythic 3.9 s · Secret 5.5 s.

**Secret hatches** add the following:
- rainbow animated name text
- a "✦ NAME'S SECRET HATCH ✦" banner
- a double shockwave and rainbow light rays
- a small camera shake for everyone nearby
- an announcement toast for players within 150 studs, e.g. "Alex hatched a SECRET Rainbow Jellyfish! (1 in 2,000)"

Legendary and Mythic hatches announce to nearby players too, over smaller radii.

## Requirements → how they're met

- **Drop chance is real.** "1 in N" is calculated from the egg's drop weights in `EggConfig` (`EggUtil.GetChance`). It's never hard-coded. The shop lists every pet's chance too.
- **Server decides everything.** The server handles the purchase, ownership check, random roll, pet award and landing spot. The client only sends "buy", "open", "equip" and "carry".
- **Saved before the animation.** The egg is removed, the pet added and the data saved before any animation starts, so a disconnect mid-hatch never loses the pet.
- **Request protection:**
  - one hatch at a time per player
  - a 0.75 s open cooldown
  - per-action rate limits
  - type and NaN checks
  - dead or missing characters are rejected
- **Gameplay keeps going.** Controls, camera and movement are untouched. The hatch stays anchored where the egg landed, even if the player walks away or respawns.
- **Multiplayer.** Every client animates every hatch within 300 studs, at most 6 other players' hatches at once. All clients stay in sync from the server's start time and a shared random seed, including players who arrive mid-hatch.
- **Cleanup.** Every effect lives in one folder per hatch, which is destroyed afterwards. One-shot parts use `Debris`.

## Install

**Option A: Studio only.** Insert from File:

| File in `dist/` | Insert into |
|---|---|
| `ReplicatedStorage_Eggs.rbxm` | ReplicatedStorage (keep the name `Eggs`) |
| `ServerScriptService_Eggs.rbxm` | ServerScriptService |
| `StarterPlayerScripts_Eggs.rbxm` | StarterPlayer → StarterPlayerScripts |

**Option B: Rojo.** It's already in `default.project.json`.

Then press Play:
- Press **G**, gamepad **Y**, or the 🥚 PETS button to open the panel.
- In Studio you get 100,000 test coins if your place has no `leaderstats.Coins`.
- To give yourself eggs, run `_G.GiveEggs(game.Players.YourName, "GalaxyEgg", 5)` in the server command bar.

## Connecting your existing egg and pet systems

### 1. Data and currency
Edit only **`ServerScriptService/Eggs/EggDataAdapter`**. Replace these with calls into your existing data system:

| Function | What it should do |
|---|---|
| `Load` / `Get` | Return the player's egg table |
| `Save` / `Release` | Save the player's data |
| `GetCoins` / `SpendCoins` | Read and deduct your currency |

The egg table can live inside your existing profile:
```lua
profile.Data.EggSystem = profile.Data.EggSystem or Adapter.Default()
```
Its shape is `{ Eggs = {eggId = count}, Pets = {uid = {Id, Egg, T}}, Equipped = {uid}, CarriedEgg, NextUid }`. If your pets already use a different format, map them in `Load`.

> The standalone DataStore has retries, autosave and a shutdown save, but **no session locking**. If you already use ProfileStore or similar, point the adapter at it rather than running two stores.

### 2. Eggs, pets and odds
Everything lives in **`ReplicatedStorage/Eggs/EggConfig`**:
- rarities and their effect strength
- pets
- eggs, with prices and drop weights

Weights are relative. For example, a weight of 5 out of a 10,000 total shows as "1 in 2,000".

### 3. Your own models
Put Models in `ReplicatedStorage.PetModels` or `ReplicatedStorage.EggModels`, named after the pet or egg id (e.g. `RubberDuck`). They replace the procedural placeholder models automatically.
- Pets should face −Z and be about 2–3 studs.
- An egg's PrimaryPart should be the shell.

### 4. Your pet-follow system
- **Using the built-in follow:** nothing to do.
- **Keeping your own:** set `USE_BUILT_IN_PET_FOLLOW = false` in `EggClient`. In your follow system:
  - hide pets while `EggClientAPI.IsPending(ownerUserId, uid)` is true;
  - spawn them at `EggClientAPI.TakeHandoff(ownerUserId, uid)` when `EggClientAPI.PetRevealed` fires.

### 5. Other hooks
- `EggService.PetHatched` (server): `(player, petId, uid, eggId)`, for quests, achievements or analytics.
- `EggService.GiveEggs(player, eggId, n)`: for rewards and daily gifts.
- `EggService.GetCoinBonus(player)`: the summed `CoinBonus` of equipped pets, to apply in your coin rewards.
- `EggClientAPI.HatchStarted` (client): fires for every hatch the client can see.
- The `EggUI` API: `OpenTab("Shop")`, for an egg-shop NPC's proximity prompt.
- Setting the player attribute `CameraShake` to `false` turns off the rare-hatch camera shake (connect it to your settings menu).

## Testing

```bash
lune run tests/eggs.luau
lune run tests/server_eggs.luau
```

**`tests/eggs.luau` (34 tests)** builds all eggs, pets and UI against Roblox's real class and property database, and checks:
- the "1 in N" maths against the drop tables, with 200k weighted rolls
- that save data from old or tampered saves is cleaned up
- the throw arm on R15 and R6
- a full hatch for every rarity, frame by frame, from throw to handoff, including the billboard text, the Secret announcement, a late joiner and far-away hatches

**`tests/server_eggs.luau` (13 tests)** checks:
- buying without coins, bad requests, and rate limits
- opening an egg you don't own
- double-opening while an egg is hatching
- dead players opening eggs
- NaN throw targets
- the equip cap
- that the pet is saved before the animation, and the save on leave

**Not verified here (needs Studio):**
- how it looks and feels
- the placeholder sounds: some built-in sound paths may be silent; swap in Creator Store ids in `EggConfig.Sounds`
- real DataStore saving
- the mobile and console layout
- performance with many players

### Studio checklist
- [ ] Buy eggs (x1 and x3) in the Shop tab. Coins go down, the eggs show with a quantity.
- [ ] Select an egg → CARRY shows it in your hand (and other players see it) → PUT AWAY removes it.
- [ ] OPEN: the panel closes, your arm throws, the egg arcs, lands, shakes and cracks, rises, bursts, and the pet appears.
- [ ] Walk away during the hatch. It stays where it landed and you can keep moving and turning the camera.
- [ ] The name and "1 in N" match the Shop tab's numbers.
- [ ] A second player sees the throw and the hatch. A Secret hatch shows them the announcement.
- [ ] The pet joins your followers. With 3 equipped, a new pet hops into you and shows "added to your inventory".
- [ ] Rejoin: eggs, pets and equipped pets are all still there.
- [ ] Try R6 and R15 avatars, the phone Device Emulator, and a gamepad (Y opens the panel).
