# Research: crash after `Player:ReInit` (Aud3DObjectManager::Update)

Sources: mm2hook master (raw.githubusercontent), plus disassembly of the local
`midtown2.exe` with the local `midtown2.map` (MinGW `objdump`). "Confirmed" means
read in code or disassembly. "Inferred" means it is my reasoning.

## Root cause (confirmed): a stale pointer in the original game code, not an mm2hook patch

1. **`mmPlayer::ReInit` (0x4039B0)** runs `asNode::SetName(basename)`, then vtable+0x28, which is `asNode::Load`.
   Next it runs `vehCar::Init(basename, vehiclePaintjob, 0, 1, 1)` (0x4039DE), which resets the car (hence the matrix near the origin).
   Then it runs **`vehCar::InitAudio(basename, 2)`** (0x4039E8) and re-initialises 5 cameras (`camCarCS::Init`).
   It never removes the old audio from the 3D manager.
2. **`vehCar::InitAudio` (0x42C1F0)** does `if (car+0x254) { ~vehCarAudioContainer(); delete; }`, then `new vehCarAudioContainer(basename, sim, damage, type)`.
3. **`~vehCarAudioContainer` (0x4D15F0)** deletes the vehCarAudio, police, semi and nitro objects.
   `~vehCarAudio` (0x4DB890) then calls `~Aud3DObject` (0x511B20), which only frees the sample array.
   **None of them calls `Aud3DObject::RemoveFrom3DMgr` (0x512250).**
4. The player audio is registered with the manager. The container type 2 builds `vehCarAudio(sim,dmg,name,1,0)`, and its `Init` calls `Aud3DObject::Set3D(false)`.
   In 0x512320, `Set3D(false)` does `if (slot(+0x44) == -1) AddTo3DMgr()`.
5. **`Aud3DObjectManager`** (game code; the mm2hook header `src/modules/audio/aud3dobjectmanager.h` only binds `AllocateSample`/`GetSample`) has these fields:
   +0x18 is the `Aud3DObject**` slot array, +0x28 is the capacity and +0x2C is the used count.
   - `Add` (0x50F6E0) stores the object in `FindUnusedSlot` and the object stores its index at +0x44.
   - `Remove(obj, slot)` (0x50F760) sets `slots[slot] = 0`.
   - `Update` (0x50F910) loops over `i < capacity` with `if (slots[i]) slots[i]->vtbl[2]()` (UpdateAudio).
     **The crash is at 0x50F955, `call [edx+8]`**: the call through the vtable of the freed old vehCarAudio.
6. The game's own safe path is `mmNetObject::ReInit` (0x43C5D0). It calls **`vehCarAudioContainer::RemoveNetVehicleAudio`** (0x4D18D0) at 0x43C653 *before* `vehCar::Init`/`InitAudio`.
   That function calls `RemoveFromManager` on each sub-audio, i.e. `if (slot != -1) RemoveFrom3DMgr()`. `mmPlayer::ReInit` lacks this step.
   The only game caller of `mmPlayer::ReInit` is `mmMultiCR::CycleInterest` (0x427335).
   Inferred: it gets away with it, or is latently buggy, depending on allocator reuse. The freed 0x130-byte block may come back to the same object.
   In our case the new 0x18 container or other allocations probably land in it. That fits "FindHeap failed".

## mm2hook involvement (confirmed: not causal)

- `src/handlers/feature_handlers/Aud3DObjectManagerHandler.cpp:25-29,42-46` ("Allow expansion of max 3D sounds") only replaces the constructor argument `4` with `AudioMax3DSounds`. The call is at 0x404009, inside `mmPlayer::Init`, not ReInit.
  This changes the slot array size and nothing else. Add/Remove/Update are untouched.
- `vehCarHandler.cpp:124-130` hooks the `InitAudio` calls at 0x404090 (mmPlayer::Init), 0x55943A and 0x43C540, but **not** the one inside ReInit (0x4039E8).
  So mm2hook's automatic vehtypes registration of police and semi cars does not run on ReInit. This is minor.
- `bugfix_handlers/vehCarAudioHandler.cpp:76-86`: the destructor patches are commented out. `vehCarAudioContainerBugfixHandler.cpp` only null-checks police audio for sirens.
- No mm2hook handler calls `RemoveFrom3DMgr` or `RemoveNetVehicleAudio`, and neither is bound to Lua.

## Lua-only fix (ranked)

**1 (high confidence, from code): remove the active audio from the manager just before ReInit, in the same Lua call.**
`Aud3DObject:Reset()` (0x511BB0, bound in `aud3dobject.h:59`) calls `RemoveFrom3DMgr` **only if the 3D flag (+0x48) is set** and `slot != -1`.
The player audio is 2D (flag 0), so set the flag first. `Set3D(true)` only sets the flag and calls `Set3DParams`; it does not add or remove anything.
```lua
local car = Player.Car
local mtx = car:GetICS():GetMatrix()          -- or however you already save it
local a = car.Audio and car.Audio:GetActiveAudio()
if a then
  a:Set3D(true)   -- sets +0x48 so Reset will unregister
  a:Reset()       -- RemoveFrom3DMgr: slots[i]=0, slot=-1
end
Player:ReInit(basename)                       -- deletes the old audio safely, new one registers itself
car = Player.Car
car:GetICS():SetMatrix(mtx)
```
Do it all in one call. `Aud3DObject::Update` (0x512390) re-adds an unregistered object on the next frame.
`GetActiveAudio` returns the one non-null sub-audio (vehCarAudio, police, semi or nitro, which all extend vehCarAudio extends Aud3DObject), so it covers police cars too.
Inferred: a container normally holds exactly one sub-audio, plus nitro only when `s_bAlwaysNitro` is set. Nitro audio is not reachable from Lua.

**2 (fallback):** to rule out ordering issues, call `car.Audio:Set3D(true)` (the container version, 0x4D1840, which sets 3D on every sub-audio) and then `GetActiveAudio():Reset()`.
`Aud3DObject:Reset` is not reachable on the other sub-audios from Lua.

**3:** `vehCar:InitAudio(name, 2)` alone has the same bug, because it deletes the container. Use the same pre-step if you call it.

Other options don't help:
- `mmGame::Reset` / `mmPlayer:Reset` don't touch the 3D slots.
- `Aud3DObjectManager` only exposes `AllocateSample`/`GetSample`.
- `vehCarAudioContainer:SilenceEngine`/`StopSiren` don't unregister.

The only robust native fix would be a C++ change (e.g. calling `RemoveNetVehicleAudio`, thunk 0x4D18D0, before ReInit), which isn't possible from Lua.

## mm2hook.ini

Installed file, line 11: `AudioMax3DSounds=32`. No setting governs this bug.
Setting it to 4 only changes the array size, so it is a weak test at best. Inferred: with 4 slots, eviction via `FindGreatestDistance` could make it intermittent.
`AmbientSoundsWithMusic` and `AudioMaxSounds`/`AudioMaxConcurrent`/`AudioHeapSize` are unrelated.
`AudioDebug=1` (line 153) may log more but won't change behaviour.

**-noaudio (inferred): it will probably still crash.**
- `Aud3DObjectManager` is constructed unconditionally in `mmPlayer::Init` (0x403FEA-0x404009).
- `Update` only checks that the global pointer is non-null and that flag +0x25 is set. The constructor always sets that flag to 1.
- `vehCarAudioContainer`'s constructor (0x4D1110) has no audio-enabled check.

## Open / unverified

- I have not checked whether the fixed sequence is enough at runtime. Other systems may also hold the old audio, for example `mmAmbientAudio`, the speech audio or the HUD. Nothing found suggests so.
- If a crash persists at a different EIP, capture it. The stack will show whether a second stale reference exists.
