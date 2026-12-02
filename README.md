# 007: First Light (8086 Assembly Game)

An 8086 real-mode DOS arcade game written in NASM assembly for 80×25 text mode (`0xB800` video memory). Play as James Bond (`007`), dodge falling bombs and mines, and collect valuables before the 2-minute timer runs out or all 3 lives are lost.

**Authors:**
- `25L-0583` — Muhammad Umar Imran
- `25L-0815` — Muhammad Abdullah Malik

---

## Screenshots

| Start Screen | Gameplay | Game Over |
| :---: | :---: | :---: |
| ![Start Screen](screenshots/start_screen.png) | ![Gameplay](screenshots/gameplay.png) | ![Game Over](screenshots/game_over.png) |

---

## Project Structure & File Linking

[flgame.asm](flgame.asm) is the main `.COM` entry point (`[org 0x0100]`). It links the other modules into a single binary using `%include`:

| File | Role | Key Routines / Data |
|---|---|---|
| `flgame.asm` | Entry point & screen flow | `start`, `wait_start`, `play_again`, `wait_end`, `exit_program` |
| `flstart.asm` | Start screen & shared drawing helpers | `startScreen`, `print_text`, `draw_shapes`, `data_table` (`007` logo) |
| `flclr.asm` | Screen clearer | `clrscr` (fills `0xB800` with `0x0720`) |
| `flplay.asm` | Core gameplay engine | `gameScreen`, `install_int08`, `uninstall_int08`, `isr08`, `run_game`, `update_objects`, `spawn_object`, `draw_object`, `erase_object`, `calc_pos`, `draw_player`, `erase_player`, `update_score_hud`, `update_time_hud`, `update_lives_hud`, `sync_final_score`, `rand16`, `rand_range` |
| `flend.asm` | Game Over screen | `endScreen`, `print_big` (5×5 bitmap font `big_font`), `final_value` |

---

## How to Assemble and Run

Use NASM (e.g., `nasm_2` in DOSBox) to assemble `flgame.asm` into a flat `.COM` executable:

```bat
nasm_2 flgame.asm -o flgame.com
flgame.com
```

*(If using standard modern NASM: `nasm -f bin flgame.asm -o flgame.com`)*

---

## Controls

| Screen | Key | Action |
|---|---|---|
| **Start Screen** | `Enter` | Start the game |
| **Start Screen** | `ESC` | Exit to DOS |
| **In-Game** | `Left Arrow` (`0x4B`) | Move James Bond left (columns `2..77`) |
| **In-Game** | `Right Arrow` (`0x4D`) | Move James Bond right (columns `2..77`) |
| **In-Game** | `ESC` (`0x1B`) | End current game |
| **Game Over Screen** | `Enter` | Play again |
| **Game Over Screen** | `ESC` | Exit to DOS |

---

## Gameplay Rules

- **Timer**: Starts at `02:00` (120 seconds). When it reaches `00:00`, the game ends.
- **Lives**: You start with **3 lives** shown as 3 red hearts (`♥`) in the top-right HUD.
  - Getting hit by a **Bomb** or **Mine** removes **1 life** and erases one heart from the HUD.
  - When all 3 lives are lost (`lives == 0`), the game ends.
- **Collectibles & Scoring** (capped at `9999`):
  - **Dollar Note** (`0`): `+10` points
  - **Suitcase** (`1`): `+25` points
  - **Diamond** (`2`): `+50` points
- **Hazards**:
  - **Bomb** (`3`): `-1` life
  - **Mine** (`4`): `-1` life

---

## Technical Architecture

### 1. Interrupts Used

| Interrupt | Usage |
|---|---|
| `INT 08h` | Hardware timer (~18.2 ticks/sec). `isr08` increments `game_ticks` every tick, counts 18 ticks per second in `sec_ticks` when `timer_active == 1`, decrements `time_left`, sets `time_dirty = 1`, and chains to `old_isr08`. |
| `INT 16h` | BIOS keyboard input. `AH = 01h` polls without blocking during gameplay; `AH = 00h` reads the pressed key. |
| `INT 1Ah` | BIOS clock (`AH = 00h`) reads system ticks into `CX:DX` at the start of `run_game` to seed `rand_seed`. |
| `INT 21h` | DOS exit (`AX = 4C00h`) after `uninstall_int08` restores the original `INT 08h` vector. |

### 2. Video Memory (`0xB800`, 80×25 Text Mode)

Each character cell is 2 bytes: `[character, attribute]`. `calc_pos` converts `(DH = row, DL = col)` to byte offset `DI`:

```text
DI = (row * 80 + col) * 2
```

- HUD is drawn on rows `0..3` with a gold divider line at row `3`.
  - Score value at `DI = 180` (row 1, col 10)
  - Timer value at `DI = 240` (row 1, col 40)
  - Hearts at `DI = 298`, `302`, `306` (row 1, cols 69, 71, 73)
- Playable area is rows `4..20`; bottom stage occupies rows `21..24`.

### 3. Object Pool, Spawn Timing & Fall Timing

Up to `MAX_OBJECTS` (`6`) falling items are stored in `objects`, each `OBJ_SIZE` (`6`) bytes:

| Offset | Constant | Description |
|---|---|---|
| `+0` | `OBJ_ACTIVE` | `1` = falling, `0` = empty slot |
| `+1` | `OBJ_TYPE` | `0` Dollar, `1` Suitcase, `2` Diamond, `3` Bomb, `4` Mine |
| `+2` | `OBJ_ROW` | Top row (`4..19`) |
| `+3` | `OBJ_COL` | Left column (`1..76`) |
| `+4` | `OBJ_SPEED` | Ticks per downward step (`2..4`) |
| `+5` | `OBJ_TICKS` | Ticks elapsed since last step |

- **Spawn timing**: `spawn_timer` counts down each tick (initial `6`, then `(rand16() & 7) + 7` = `7..14` ticks) before calling `spawn_object`.
- **Fall timing**: Each tick, `update_objects` increments `OBJ_TICKS`. When `OBJ_TICKS >= OBJ_SPEED`, it resets `OBJ_TICKS = 0`, erases the 2×3 sprite (`erase_object`), increments `OBJ_ROW`, and either deactivates (if `row > 19`), checks collision, or redraws (`draw_object`).

### 4. Randomization (`rand16` & `rand_range`)

`rand16` implements a 16-bit Linear Congruential Generator:

```text
rand_seed = (rand_seed * 25173 + 13849) mod 65536
```

`rand_range` divides `AX` by `BX` and uses the remainder in `DX` to pick:
- Column: `1..76` (`rand_range(76) + 1`)
- Type: `0..4` (`rand_range(5)`)
- Speed: `2..4` (`rand_range(3) + 2`)

### 5. Collision Detection

James Bond occupies rows `18..20` and columns `player_x - 2 .. player_x + 2`. Falling objects are 2 rows tall (`row .. row+1`) and 3 columns wide (`col .. col+2`). A collision occurs when:
- **Vertical**: `OBJ_ROW >= 17` (object bottom `row + 1 >= 18`)
- **Horizontal**: `OBJ_COL + 4 >= player_x` AND `OBJ_COL <= player_x + 2`

### 6. Dirty Flags (`time_dirty`, `score_dirty`)

Instead of formatting strings and writing to video memory inside `isr08` or on every frame, `time_dirty` and `score_dirty` are set to `1` only when `time_left` or `score` changes. `.game_loop` checks these flags once per tick and updates the HUD only when needed.
