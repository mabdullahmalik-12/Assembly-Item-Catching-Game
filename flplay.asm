;25L-0583 MUHAMMAD UMAR IMRAN
;25L-0815 MUHAMMAD ABDULLAH MALIK

MAX_OBJECTS equ 6
OBJ_SIZE    equ 6

; Object slot field offsets (6 bytes per falling object)
OBJ_ACTIVE  equ 0               ; 1 = falling, 0 = empty slot
OBJ_TYPE    equ 1               ; 0=Dollar, 1=Suitcase, 2=Diamond, 3=Bomb, 4=Mine
OBJ_ROW     equ 2               ; top row (4..19)
OBJ_COL     equ 3               ; left column (1..76)
OBJ_SPEED   equ 4               ; ticks between each downward step (2..4)
OBJ_TICKS   equ 5               ; tick counter since last step

; Keyboard & screen constants
KEY_ESC     equ 0x1B
KEY_LEFT    equ 0x4B
KEY_RIGHT   equ 0x4D
VIDEO_SEG   equ 0xB800
BG_CELL     equ 0x08B0          ; dark grey dot on black
HEART_CELL  equ 0x0C03          ; light red heart on black
EMPTY_CELL  equ 0x0020          ; black space

; ============================================================
;  gameScreen : draws the static frame (HUD, gold line, stage)
; ============================================================
gameScreen:
    push ax
    push cx
    push si
    push di
    push es
    mov ax, 0xb800
    mov es, ax

    ; background : dark grey dots on black
    mov di, 0
    mov cx, 2000
    mov ax, 0x08B0
    cld
    rep stosw

    mov si, game_table
    call draw_shapes

    mov si, score_label
    mov di, 166                 ; row 1, column 3
    mov cx, 6
    mov ah, 0x0E
    call print_text

    mov si, score_value
    mov di, 180                 ; row 1, column 10
    mov cx, 4
    mov ah, 0x0F
    call print_text

    mov si, time_label
    mov di, 228                 ; row 1, column 34
    mov cx, 5
    mov ah, 0x0E
    call print_text

    mov si, time_value
    mov di, 240                 ; row 1, column 40
    mov cx, 5
    mov ah, 0x0F
    call print_text

    mov si, lives_label
    mov di, 284                 ; row 1, column 62
    mov cx, 6
    mov ah, 0x0E
    call print_text

    pop es
    pop di
    pop si
    pop cx
    pop ax
    ret

; ============================================================
;  install_int08 / uninstall_int08 : hook system timer (INT 8)
; ============================================================
install_int08:
    push ax
    push es
    xor ax, ax
    mov es, ax
    cli
    mov ax, [es:8*4]
    mov [old_isr08], ax
    mov ax, [es:8*4+2]
    mov [old_isr08+2], ax
    mov word [es:8*4], isr08
    mov [es:8*4+2], cs
    sti
    pop es
    pop ax
    ret

uninstall_int08:
    push ax
    push es
    xor ax, ax
    mov es, ax
    cli
    mov ax, [old_isr08]
    mov [es:8*4], ax
    mov ax, [old_isr08+2]
    mov [old_isr08+2], ax
    sti
    pop es
    pop ax
    ret

isr08:
    inc byte [cs:game_ticks]
    cmp byte [cs:timer_active], 1
    jne .chain
    inc byte [cs:sec_ticks]
    cmp byte [cs:sec_ticks], 18
    jb .chain
    mov byte [cs:sec_ticks], 0
    cmp word [cs:time_left], 0
    je .chain
    dec word [cs:time_left]
    mov byte [cs:time_dirty], 1
.chain:
    jmp far [cs:old_isr08]

; ============================================================
;  run_game : initializes state and runs the main game loop
; ============================================================
run_game:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; seed PRNG from BIOS clock + tick counter
    mov ah, 0x00
    int 0x1A                    ; CX:DX = clock ticks
    xor dl, [cs:game_ticks]
    or dx, 1
    mov [rand_seed], dx

    ; reset game state
    mov word [score], 0
    mov word [time_left], 120   ; 2 minutes = 120 seconds
    mov byte [sec_ticks], 0
    mov byte [lives], 3         ; 3 lives (hearts)
    mov byte [player_x], 39     ; center of screen
    mov byte [game_over], 0
    mov byte [score_dirty], 1
    mov byte [time_dirty], 1
    mov byte [spawn_timer], 6

    ; clear all falling object slots
    mov si, objects
    mov cx, MAX_OBJECTS * OBJ_SIZE
.clr_objs:
    mov byte [si], 0
    inc si
    loop .clr_objs

    ; format initial HUD strings before drawing gameScreen
    mov ax, [score]
    mov di, score_value
    call format_score
    call format_time_str

    call gameScreen
    call draw_player

    mov al, [cs:game_ticks]
    mov [last_tick], al
    mov byte [cs:timer_active], 1

.game_loop:
    ; check end conditions (timer == 0 or all lives lost)
    cmp byte [game_over], 1
    jne .chk_time
    jmp .end_game
.chk_time:
    cmp word [cs:time_left], 0
    jne .chk_key
    jmp .end_game
.chk_key:
    ; poll keyboard without blocking
    mov ah, 0x01
    int 0x16
    jz .check_tick

    mov ah, 0x00
    int 0x16
    cmp al, KEY_ESC             ; ESC -> end game
    jne .chk_left
    jmp .force_end
.chk_left:
    cmp ah, KEY_LEFT            ; Left Arrow
    je .move_left
    cmp ah, KEY_RIGHT           ; Right Arrow
    je .move_right
    jmp .check_tick

.move_left:
    cmp byte [player_x], 2
    jbe .check_tick
    call erase_player
    dec byte [player_x]
    call draw_player
    jmp .check_tick

.move_right:
    cmp byte [player_x], 77
    jae .check_tick
    call erase_player
    inc byte [player_x]
    call draw_player
    jmp .check_tick

.check_tick:
    mov al, [cs:game_ticks]
    cmp al, [last_tick]
    je .game_loop
    mov [last_tick], al

    ; update HUD if needed
    cmp byte [cs:time_dirty], 1
    jne .skip_time_hud
    mov byte [cs:time_dirty], 0
    call update_time_hud
.skip_time_hud:
    cmp byte [score_dirty], 1
    jne .skip_score_hud
    mov byte [score_dirty], 0
    call update_score_hud
.skip_score_hud:

    ; update all falling objects
    call update_objects
    cmp byte [game_over], 1
    je .end_game

    ; spawn new object when spawn_timer hits 0
    dec byte [spawn_timer]
    jnz .redraw_p
    call spawn_object
    call rand16
    and al, 0x07
    add al, 7                   ; next spawn in 7..14 ticks
    mov [spawn_timer], al

.redraw_p:
    call draw_player
    jmp .game_loop

.force_end:
    mov byte [game_over], 1

.end_game:
    mov byte [cs:timer_active], 0
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================
;  update_objects : moves objects down, checks catch/hazard
; ============================================================
update_objects:
    push ax
    push bx
    push cx
    push si
    mov si, objects
    mov cx, MAX_OBJECTS

.next_obj:
    cmp byte [si + OBJ_ACTIVE], 1
    je .is_active
    jmp .skip_obj
.is_active:
    inc byte [si + OBJ_TICKS]
    mov al, [si + OBJ_TICKS]
    cmp al, [si + OBJ_SPEED]    ; time to fall 1 row?
    jae .do_fall
    jmp .skip_obj
.do_fall:
    mov byte [si + OBJ_TICKS], 0

    ; erase at old position
    mov dh, [si + OBJ_ROW]
    mov dl, [si + OBJ_COL]
    call erase_object

    ; advance row
    inc byte [si + OBJ_ROW]
    mov dh, [si + OBJ_ROW]
    cmp dh, 19                  ; bottom row is dh+1 = 20 (above stage row 21)
    jbe .in_bounds
    jmp .deactivate
.in_bounds:

    ; collision check:
    ;   vertical:   object bottom (row+1) >= 18  =>  row >= 17
    ;   horizontal: object (col..col+2) overlaps player (player_x-2..player_x+2)
    ;               iff col + 4 >= player_x  AND  col <= player_x + 2
    cmp dh, 17
    jb .draw_it

    mov al, [si + OBJ_COL]
    mov bl, [player_x]
    mov ah, al
    add ah, 4
    cmp ah, bl
    jb .draw_it
    mov ah, bl
    add ah, 2
    cmp al, ah
    ja .draw_it

    ; collision detected!
    mov byte [si + OBJ_ACTIVE], 0
    mov al, [si + OBJ_TYPE]
    cmp al, 3                   ; Bomb (3) or Mine (4)?
    jae .hit_hazard

    ; collectible! look up points from item_pts[type]
    xor bh, bh
    mov bl, al
    mov al, [item_pts + bx]
    xor ah, ah
    add [score], ax
    cmp word [score], 9999
    jbe .mark_score
    mov word [score], 9999
.mark_score:
    mov byte [score_dirty], 1
    jmp .skip_obj

.hit_hazard:
    dec byte [lives]
    call update_lives_hud
    cmp byte [lives], 0
    jne .skip_obj
    mov byte [game_over], 1
    jmp .done

.draw_it:
    mov al, [si + OBJ_TYPE]
    mov dh, [si + OBJ_ROW]
    mov dl, [si + OBJ_COL]
    call draw_object
    jmp .skip_obj

.deactivate:
    mov byte [si + OBJ_ACTIVE], 0

.skip_obj:
    add si, OBJ_SIZE
    dec cx
    jz .done
    jmp .next_obj

.done:
    pop si
    pop cx
    pop bx
    pop ax
    ret

; ============================================================
;  spawn_object : activates a free slot at row 4
; ============================================================
spawn_object:
    push ax
    push bx
    push cx
    push dx
    push si

    mov si, objects
    mov cx, MAX_OBJECTS
.find_free:
    cmp byte [si], 0
    je .found
    add si, OBJ_SIZE
    loop .find_free
    jmp .done                   ; pool full

.found:
    mov byte [si + OBJ_ACTIVE], 1
    mov byte [si + OBJ_ROW], 4  ; start just below gold line
    mov byte [si + OBJ_TICKS], 0

    ; random col in 1..76 (width 3 -> cols 1..78)
    mov bx, 76
    call rand_range
    inc dl                      ; 1..76
    mov [si + OBJ_COL], dl

    ; random type in 0..4 (Dollar, Suitcase, Diamond, Bomb, Mine)
    mov bx, 5
    call rand_range
    mov [si + OBJ_TYPE], dl

    ; random speed in 2..4 ticks per row
    mov bx, 3
    call rand_range
    add dl, 2                   ; 2..4
    mov [si + OBJ_SPEED], dl

    mov al, [si + OBJ_TYPE]
    mov dh, [si + OBJ_ROW]
    mov dl, [si + OBJ_COL]
    call draw_object

.done:
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================
;  draw_object : AL = type (0..4), DH = row, DL = col
; ============================================================
draw_object:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    mov bx, 0xb800
    mov es, bx
    cld

    ; SI = sprite_table + type * 12 (each 2x3 sprite = 6 words = 12 bytes)
    xor ah, ah
    mov bl, 12
    mul bl
    mov si, sprite_table
    add si, ax

    call calc_pos

    ; row 0 (3 cells)
    mov cx, 3
    rep movsw
    ; row 1 (3 cells)
    add di, 154                 ; 160 - 6
    mov cx, 3
    rep movsw

    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================
;  erase_object : DH = row, DL = col (restores 2x3 background)
; ============================================================
erase_object:
    push ax
    push cx
    push di
    push es

    mov ax, 0xb800
    mov es, ax
    cld

    call calc_pos

    mov ax, 0x08B0
    mov cx, 3
    rep stosw
    add di, 154
    mov cx, 3
    rep stosw

    pop es
    pop di
    pop cx
    pop ax
    ret

; DH = row, DL = col -> DI = (DH * 80 + DL) * 2
calc_pos:
    push ax
    push bx
    push dx
    mov al, dh
    mov bl, 80
    mul bl
    xor dh, dh
    add ax, dx
    shl ax, 1
    mov di, ax
    pop dx
    pop bx
    pop ax
    ret

; ============================================================
;  draw_player / erase_player : James Bond at [player_x]
; ============================================================
draw_player:
    push ax
    push bx
    push di
    push es

    mov ax, 0xb800
    mov es, ax

    xor bh, bh
    mov bl, [player_x]

    ; row 18: (18*80 + player_x - 1) * 2
    mov ax, 18 * 80
    add ax, bx
    dec ax
    shl ax, 1
    mov di, ax
    mov word [es:di],   0x0FFE
    mov word [es:di+2], 0x0F5F
    mov word [es:di+4], 0x0FFE

    ; row 19: (19*80 + player_x - 2) * 2
    mov ax, 19 * 80
    add ax, bx
    sub ax, 2
    shl ax, 1
    mov di, ax
    mov word [es:di],   0x0FFE  ; left hand
    mov word [es:di+2], 0x0FDB  ; suit
    mov word [es:di+4], 0x04DB  ; red tie
    mov word [es:di+6], 0x0FDB  ; suit
    mov word [es:di+8], 0x0FFE  ; right hand

    ; row 20: (20*80 + player_x - 1) * 2
    mov ax, 20 * 80
    add ax, bx
    dec ax
    shl ax, 1
    mov di, ax
    mov word [es:di],   0x08DB  ; left leg
    mov word [es:di+2], 0x0820  ; gap
    mov word [es:di+4], 0x08DB  ; right leg

    pop es
    pop di
    pop bx
    pop ax
    ret

erase_player:
    push ax
    push bx
    push cx
    push di
    push es

    mov ax, 0xb800
    mov es, ax
    cld

    xor bh, bh
    mov bl, [player_x]
    mov ax, 18 * 80
    add ax, bx
    sub ax, 2
    shl ax, 1
    mov di, ax

    mov ax, 0x08B0
    mov cx, 5
    rep stosw
    add di, 150                 ; 160 - 10
    mov cx, 5
    rep stosw
    add di, 150
    mov cx, 5
    rep stosw

    pop es
    pop di
    pop cx
    pop bx
    pop ax
    ret

; ============================================================
;  HUD helpers : score & timer formatting and screen updates
; ============================================================
update_score_hud:
    push ax
    push cx
    push si
    push di
    push es
    mov ax, 0xb800
    mov es, ax
    mov ax, [score]
    mov di, score_value
    call format_score
    mov si, score_value
    mov di, 180
    mov cx, 4
    mov ah, 0x0F
    call print_text
    pop es
    pop di
    pop si
    pop cx
    pop ax
    ret

update_time_hud:
    push ax
    push cx
    push si
    push di
    push es
    mov ax, 0xb800
    mov es, ax
    call format_time_str
    mov si, time_value
    mov di, 240
    mov cx, 5
    mov ah, 0x0F
    call print_text
    pop es
    pop di
    pop si
    pop cx
    pop ax
    ret

; draws remaining [lives] hearts (0..3) at row 1, cols 69, 71, 73
update_lives_hud:
    push ax
    push cx
    push di
    push es
    mov ax, VIDEO_SEG
    mov es, ax
    mov di, 298                 ; row 1, col 69
    mov cl, 1                   ; heart slot 1..3
.loop:
    mov ax, HEART_CELL          ; draw red heart if slot <= lives
    cmp cl, [lives]
    jbe .draw
    mov ax, EMPTY_CELL          ; otherwise erase with black space
.draw:
    mov [es:di], ax
    add di, 4
    inc cl
    cmp cl, 3
    jbe .loop
    pop es
    pop di
    pop cx
    pop ax
    ret

sync_final_score:
    push ax
    push di
    mov ax, [score]
    mov di, final_value
    call format_score
    pop di
    pop ax
    ret

; AX = 0..9999, DI = 4-byte ASCII buffer
format_score:
    push ax
    push bx
    push cx
    push dx
    push di
    add di, 3
    mov cx, 4
    mov bx, 10
.loop:
    xor dx, dx
    div bx
    add dl, '0'
    mov [di], dl
    dec di
    loop .loop
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; formats [cs:time_left] (0..120) into time_value 'MM:SS'
format_time_str:
    push ax
    push bx
    push dx
    mov ax, [cs:time_left]
    mov bl, 60
    div bl                      ; AL = minutes, AH = seconds
    add al, '0'
    mov byte [time_value], '0'
    mov [time_value+1], al
    mov byte [time_value+2], ':'
    mov al, ah
    xor ah, ah
    mov bl, 10
    div bl                      ; AL = tens, AH = ones
    add al, '0'
    add ah, '0'
    mov [time_value+3], al
    mov [time_value+4], ah
    pop dx
    pop bx
    pop ax
    ret

; returns 16-bit pseudo-random number in AX
rand16:
    push dx
    mov ax, [rand_seed]
    mov dx, 25173
    mul dx
    add ax, 13849
    mov [rand_seed], ax
    pop dx
    ret

; returns random number 0..BX-1 in DL (modifies AX, DX)
rand_range:
    call rand16
    xor dx, dx
    div bx
    ret

; ============================================================
;  Game data & sprites
; ============================================================
old_isr08:    dd 0
game_ticks:   db 0
last_tick:    db 0
sec_ticks:    db 0
timer_active: db 0
time_left:    dw 120
time_dirty:   db 0
score:        dw 0
score_dirty:  db 0
lives:        db 3
player_x:     db 39
game_over:    db 0
spawn_timer:  db 6
rand_seed:    dw 0xACE1

objects:      times (MAX_OBJECTS * OBJ_SIZE) db 0
item_pts:     db 10, 25, 50     ; Dollar, Suitcase, Diamond

; 5 compact 2x3 sprites (6 words each: high byte = attr, low byte = char)
sprite_table:
    ; 0: Dollar note (+10) - green bill with white $
    dw 0x2ADA, 0x2F24, 0x2ABF
    dw 0x2AC0, 0x2AC4, 0x2AD9
    ; 1: Suitcase (+25) - brown briefcase with gold handle & lock
    dw 0x08B0, 0x0EDC, 0x08B0
    dw 0x06DB, 0x6EFE, 0x06DB
    ; 2: Diamond (+50) - bright cyan & white shine
    dw 0x08B0, 0x0BDC, 0x08B0
    dw 0x0BDF, 0x0FDB, 0x0BDF
    ; 3: Bomb (-1 life) - dark grey body, red core & fuse spark
    dw 0x08B0, 0x0C2A, 0x08B0
    dw 0x07DB, 0x04DB, 0x07DB
    ; 4: Mine (-1 life) - spiky red mine
    dw 0x0C2A, 0x08B0, 0x0C2A
    dw 0x0C2A, 0x4F58, 0x0C2A

score_label: db 'SCORE:'
score_value: db '0000'
time_label:  db 'TIME:'
time_value:  db '02:00'
lives_label: db 'LIVES:'

; ------------------------------------------------------------
;  game_table : row, column, height, width, character, colour
;  colour = background * 16 + text colour
; ------------------------------------------------------------
game_table:
    ; ---- top bar (black) with gold line ----
    db  0,  0,  3, 80, 0x20, 0x00       ; black bar
    db  3,  0,  1, 80, 0xC4, 0x0E       ; gold line

    db  0, 24,  3,  1, 0xB3, 0x08
    db  0, 56,  3,  1, 0xB3, 0x08
    db  1, 69,  1,  1, 0x03, 0x0C
    db  1, 71,  1,  1, 0x03, 0x0C
    db  1, 73,  1,  1, 0x03, 0x0C

    ; ---- bottom stage ----
    db 21,  0,  1, 80, 0xB0, 0x07
    db 22,  0,  3, 80, 0xB0, 0x01
    db 0xFF
