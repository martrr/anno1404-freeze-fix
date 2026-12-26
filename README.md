# Anno 1404 – fix for random freezes and crashes

**Does your Anno 1404 / Anno 1404: Venice freeze after a while? The mouse still moves, but nothing else responds, or the game crashes to the desktop?** This small patch fixes the cause: a memory bug in the game's `granny2.dll`. It affects Windows 10 and Windows 11, with Windows 11 hit much more often.

The bug comes from the **Granny 3D** animation runtime, which many other games of that era use too. The script can also **check and fix other games**, see [Other games](#other-games).

> **Made for the GOG (DRM-free) version** of *Anno 1404 Gold Edition* (Anno 1404 + Venice), and tested on it. Other editions (Steam, Ubisoft Connect, *History Edition*) have not been tested. The script checks the file before it changes anything and leaves an unknown version untouched, see [Tested version](#tested-version).

## Quick fix

1. **Close the game.**
2. **[Download the ZIP](https://github.com/martrr/anno1404-freeze-fix/archive/refs/heads/main.zip)** and extract it anywhere, for example to *Downloads*.
3. In the extracted folder, **double-click `Fix-Anno1404-Granny2.bat`** and choose **`1`** (Anno 1404). It finds the game, makes a backup and patches the file. Done.

- Fixes both the base game (`Anno4.exe`) and the Venice addon (`Addon.exe`).
- Only 13 bytes change. The original is kept as `bin\granny2.dll.original`, and the patch can be undone at any time.
- **Multiplayer keeps working** with players who did not apply the patch.
- Saves, settings and gameplay are not affected.
- If you added workarounds before (compatibility mode, CPU affinity, `Multithreading=0`, DXVK…), you no longer need them for this problem.
- The same bug can exist in **other games** that use the Granny 3D runtime. Choose `2` in the script to check another game, see [Other games](#other-games).

---

## Contents

- [Symptoms](#symptoms)
- [How to apply](#how-to-apply)
- [Undo](#undo)
- [FAQ](#faq)
- [Other games](#other-games)
- [Technical details: cause](#technical-details-cause)
- [Technical details: the fix](#technical-details-the-fix)
- [Tested version](#tested-version)
- [Disclaimer](#disclaimer)

## Symptoms

- The game **freezes** after some time, typically 10–60 minutes. The mouse cursor still moves, but nothing else reacts, and the game has to be killed.
- Sometimes it **crashes to the desktop** instead.
- It happens in single player and in multiplayer.
- It happens on **Windows 11** and **Windows 10**. On Windows 11 it usually comes much sooner. On Windows 10 it may take an hour or more, typically on larger maps and in late game, or it may not show at all. In multiplayer, often only some of the players are affected.
- It is **not** caused by running out of memory: the game uses only about 1.5–2 GB at the moment of the freeze.
- Changing graphics settings, DirectX 9/10, DXVK, compatibility mode, CPU affinity or `Multithreading=0` does **not** help.

## How to apply

### Option A: double-click (recommended)

1. Close the game.
2. [Download the ZIP](https://github.com/martrr/anno1404-freeze-fix/archive/refs/heads/main.zip) and extract it, or download `Fix-Anno1404-Granny2.bat` and `Fix-Anno1404-Granny2.ps1` from this repository into the same folder. Any folder works.
3. Double-click **`Fix-Anno1404-Granny2.bat`**.
4. Choose **`1`** for Anno 1404, or **`2`** for another game. For another game, the script asks for its folder.
5. You should see `[OK] Patched: …\bin\granny2.dll`.

If Anno 1404 is not found automatically, the script asks for the game folder (the folder that contains `Anno4.exe` / `Addon.exe`). You can also **drag the game folder onto the `.bat` file**, and the script then skips the menu.

What the script does:

- **Finds the game.** For Anno 1404 it looks up the GOG installation in the registry and checks common GOG, Steam and Ubisoft folders.
- **Patches only what it recognizes.** It scans the `.dll` and `.exe` files in the game folder for the exact original byte sequence (19 bytes) and patches only that. Any other file is left untouched.
- **Asks before patching another game.** It first tells you whether the bug can occur there at all, see [Other games](#other-games).
- **Keeps the original.** Every changed file is backed up next to it as `<file>.original`, for Anno 1404 `bin\granny2.dll.original`.
- **Checks its work.** It verifies the result and rolls back if anything went wrong.
- **Asks for administrator rights only when needed.** That happens only if the game folder is not writable, for example under `Program Files`.
- **Is safe to run again.** It reports when the file is already patched.

### Option B: PowerShell

```powershell
powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1
powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Path "D:\Games\Anno 1404 Gold Edition"
powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Path "D:\Games\Another Game" -Yes
```

`-Path` skips the menu, and `-Yes` skips the confirmation.

### Option C: by hand with a hex editor

1. Back up `<game folder>\bin\granny2.dll`.
2. Open the file in a hex editor, for example HxD.
3. Go to offset **`0x42954`** and check that it contains the original bytes. If it does not, your version is different, so do not patch.
4. Overwrite them with the patched bytes and save.

| | Bytes at offset `0x42954` |
|---|---|
| Original | `8B C7 99 F7 FE 85 D2 74 04 2B F2 03 FE` |
| Patched  | `8B C7 F7 D8 33 D2 F7 F6 03 FA 90 90 90` |

## Undo

```powershell
powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Restore
powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Path "D:\Games\Another Game" -Restore
```

The script restores every file that has a `.original` backup in the game folder. You can also do it by hand: copy `<file>.original` back over `<file>`, for Anno 1404 `bin\granny2.dll.original` over `bin\granny2.dll`.

## FAQ

**Do all players in a multiplayer game need the patch?**
No. The patch changes only how memory is padded, not any game calculation. Patched and unpatched players can play together. Only the players whose game freezes need it.

**The game froze again after an update or "Verify / Repair files".**
*Verify / Repair game files* in GOG Galaxy, Steam or Ubisoft Connect restores the original `granny2.dll`. Run the script again.

**Windows shows "Windows protected your PC" when I start the `.bat` file.**
Windows SmartScreen shows this warning for files downloaded from the internet. Click *More info → Run anyway*, or use Option B. The script is plain text, so you can read it before running it.

**The script says "Unknown granny2.dll version".**
Your edition ships a different `granny2.dll`, and nothing was changed.

**Does it affect saves, achievements or performance?**
No.

## Other games

The bug is not in Anno itself but in the **Granny 3D** animation runtime by RAD Game Tools, which hundreds of games used between about 2000 and 2012. The same faulty code was found in:

| Game | Granny version | Bug present | Can it occur? |
|---|---|---|---|
| Anno 1404 Gold Edition (GOG) | 2.8.12.0 | yes | **yes**, the game is Large Address Aware |
| Anno 1701 A.D. (GOG) | 2.7.0.11 | yes | no, unless the game is patched to be Large Address Aware |

The bug can occur only if **all** of these are true:

1. The game is **32-bit**. 64-bit builds of Granny use 64-bit arithmetic and are not affected.
2. The game is **Large Address Aware**, so it can get memory above 2 GB. This is often added later by the publisher or by a community **"4GB patch"**. Ironically, such a patch, meant to prevent out-of-memory crashes, can trigger this bug in a Granny game.
3. The game uses Granny's **built-in allocator** (games can replace it with their own).
4. Its Granny version contains this code. The script recognizes it, whether it is in a separate `granny2.dll` or built into the game's `.exe`.

To check another game, run the script and choose **`2`**, then enter the game folder. The script:

- scans the game's `.dll` and `.exe` files for the faulty code;
- tells you whether the game is Large Address Aware, which says whether the bug can occur at all;
- **asks before changing anything** and makes a `.original` backup of every changed file.

If the code is inside an `.exe`, be careful: patching an `.exe` can trip DRM, anti-cheat or launcher file checks. Use `-Restore` if the game then refuses to start.

Only Anno 1404 was tested in actual play. For other games the patch is the same, but it is **untested**. If you try it, please open an issue with the game name, its edition and the result.

---

## Technical details: cause

`granny2.dll` (the Granny 3D animation runtime used by the game) has its own *aligned allocator*. It allocates `size + align + 0x1F` bytes with `HeapAlloc`, leaves room for a 32-byte header, then moves the pointer forward to the requested alignment. The padding is computed like this (at RVA `0x42951`, image base `0x50000000`):

```asm
lea  edi, [ecx+20h]     ; ecx = block returned by HeapAlloc, skip header
mov  eax, edi
cdq                     ; sign-extend the POINTER
idiv esi                ; SIGNED division by the alignment
test edx, edx
je   skip
sub  esi, edx           ; pad = align - remainder
add  edi, esi
skip:
```

The pointer is divided as a **signed** number. The game is *Large Address Aware*, so it can get memory above 2 GB (addresses `0x80000000` and higher).

- For such addresses the pointer is "negative", and the remainder of `idiv` is negative too.
- The padding then becomes `align + |remainder|` instead of `|remainder|`, which is more than the space reserved for it.
- The allocation **overruns the end of its heap block by up to 32 bytes**. In the captured cases the overrun was 9 and 17 bytes of animation data (floats).

The overrun overwrites whatever lies right after the block. Usually that is the metadata of the Windows heap. The next allocation or free then either:

- spins forever on a corrupted heap structure while holding the heap lock, which is the **freeze**: every thread that touches the heap blocks, but the mouse cursor is drawn by Windows, so it still moves; or
- hits an access violation inside `ntdll`, which is the **crash**.

Whether the overrun does damage depends on how often the game gets addresses above 2 GB and on what the heap places right after the block. In practice the bug shows up much sooner on current Windows 11 builds, typically within 10–60 minutes. On Windows 10 it takes longer, often an hour or more on larger maps, or does not show at all. The difference most likely comes from changes in the heap implementation and in the way Windows places memory. The bug itself is in the game and is the same on every Windows version.

**How it was confirmed:**

- Every hang and crash dump showed a call stack going from `granny2.dll` into `RtlAllocateHeap` / `RtlFreeHeap`.
- With Application Verifier / full page heap enabled for `Addon.exe`, the game stopped within minutes with `APPLICATION_VERIFIER_HEAPS_CORRUPTED_HEAP_BLOCK_SUFFIX` on blocks allocated by `granny2.dll`. The Granny header magic `0xCA5ECA5E` was present.
- In both captured dumps the block address was above `0x80000000`, and the size of the overrun matched the formula above byte for byte.

## Technical details: the fix

The 13 bytes of the alignment calculation are replaced with an unsigned version of the same size:

```asm
mov  eax, edi
neg  eax
xor  edx, edx
div  esi                ; edx = (-ptr) mod align   (unsigned)
add  edi, edx           ; pad is always 0 .. align-1
nop
nop
nop
```

| | Bytes at file offset `0x42954` (= RVA `0x42954`, `.text`) |
|---|---|
| Original | `8B C7 99 F7 FE 85 D2 74 04 2B F2 03 FE` |
| Patched  | `8B C7 F7 D8 33 D2 F7 F6 03 FA 90 90 90` |

- The padding is now always in the range `0 … align-1`, and that always fits into the reserved space, so the allocation never leaves its block.
- For power-of-two alignments, which are the ones Granny uses, the result is exactly the intended alignment. For addresses below 2 GB the behaviour is identical to the original code.
- Nothing else changes: the header layout, the free path and all game logic stay the same.

The script does not rely on the fixed offset. It searches for the original 13 bytes together with 3 bytes of context on each side, 19 bytes in total, so it also works if the same code sits at a different offset in another build.

## Tested version

| | |
|---|---|
| Game | Anno 1404 Gold Edition (GOG), `Addon.exe` (Venice), multiplayer over LAN |
| OS | Windows 11 26H2 (build 26300) and Windows 10 |
| Result | Before: freeze or crash every 10–60 minutes on Windows 11, after about an hour on larger maps on Windows 10. After: stable on both. |
| `granny2.dll` original SHA-256 | `A1F1FEFB47240F29D71D7EBFA3D756681AC1FA111DDBCF1FB9DB96398F89A799` |
| `granny2.dll` patched SHA-256 | `A2B1361323A0D41F67D159764F5593D2A96078D7FC85A1F75B68C4EEA8804117` |

The patch was made for the **GOG DRM-free version**. Other editions, such as the Steam or Ubisoft *History Edition*, may ship a different `granny2.dll`. If it contains the same code, the script patches it. If not, it stops without changing anything. Reports from other editions are welcome.

## Disclaimer

This is an unofficial community fix, not affiliated with Ubisoft, GOG, Related Designs or RAD Game Tools. Use it at your own risk; a backup of the original file is always created.

`granny2.dll` is proprietary software, so this repository contains **only the patch script, not the DLL**.
