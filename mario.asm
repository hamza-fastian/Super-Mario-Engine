; =====================================================================
; MARIO.COM - Modules 1 to 15
; Build:  nasm -f bin mario.asm -o MARIO.COM
; Keys:   Left/Right move, Left Shift runs, Space jumps, P pauses, ESC back/exit, Enter selects
; =====================================================================
[BITS 16]
[ORG 100h]

; ---------------------------------------------------------------------
; CONSTANTS
; ---------------------------------------------------------------------
SCREEN_W        equ     320
TICKS_PER_SEC   equ     30              ; timer speed used by the game
PIT_DIVISOR     equ     39773           ; 1193182 / 30
SCREEN_H        equ     200
VIDEO_SEG       equ     0A000h
FRAME_WORDS     equ     32000           ; 64000 bytes as words

TILE_SIZE       equ     16
MAP_WIDTH       equ     60
MAP_HEIGHT      equ     12
MAP_SIZE        equ     MAP_WIDTH * MAP_HEIGHT
LEVEL_W_PX      equ     MAP_WIDTH * TILE_SIZE       ; 960
LEVEL_H_PX      equ     MAP_HEIGHT * TILE_SIZE      ; 192
VIEW_COLS       equ     21              ; 20 columns + 1 partial column

CAM_FOLLOW_X    equ     160             ; camera follows once screen_x > 160
CAM_MAX_X       equ     LEVEL_W_PX - SCREEN_W       ; 640

COL_SKY         equ     09h

; Tile codes
TILE_SKY        equ     0
TILE_GROUND     equ     1
TILE_BRICK      equ     2
TILE_Q_COIN     equ     3
TILE_Q_MUSH     equ     4
TILE_EMPTY      equ     5
TILE_PIPE_TL    equ     6
TILE_PIPE_TR    equ     7
TILE_PIPE_BL    equ     8
TILE_PIPE_BR    equ     9
TILE_STAIR      equ     10
TILE_COIN       equ     11
TILE_FLAG       equ     12

; Scan codes
SC_ESC          equ     01h
SC_T            equ     14h
SC_P            equ     19h
SC_ENTER        equ     1Ch
SC_A            equ     1Eh
SC_D            equ     20h
SC_LSHIFT       equ     2Ah
SC_SPACE        equ     39h
SC_UP           equ     48h
SC_LEFT         equ     4Bh
SC_RIGHT        equ     4Dh
SC_DOWN         equ     50h

HERO_START_X    equ     32
HERO_START_Y    equ     144

; 8.8 Fixed-Point Physics Constants
FP_WALK_ACCEL   equ     0020h           ; 0.125 px/frame
FP_FRICTION     equ     0010h           ; 0.0625 px/frame
FP_MAX_WALK     equ     0180h           ; 1.5 px/frame
FP_MAX_RUN      equ     0280h           ; 2.5 px/frame
FP_GRAVITY      equ     0040h           ; 0.25 px/frame
FP_JUMP_START   equ     0FA80h          ; -5.5 px/frame
FP_JUMP_CUTOFF  equ     0FE00h          ; -2.0 px/frame
FP_MAX_FALL     equ     0400h           ; 4.0 px/frame
FP_STOMP_BOUNCE equ     0FD00h          ; -3.0 px/frame

; Enemy, shell and timer values
FP_STOMP_BOUNCE_HI equ  0FB00h          ; -5.0 px/frame (Space held)
FP_GOOMBA_SPEED equ     0080h           ; 0.5 px/frame
FP_KOOPA_SPEED  equ     00C0h           ; 0.75 px/frame
FP_SHELL_SPEED  equ     0300h           ; 3.0 px/frame

FLAT_FRAMES     equ     30              ; flat Goomba stays about 1 s
KICK_GRACE      equ     8               ; frames a kicked shell ignores Mario
INVULN_FRAMES   equ     60              ; about 2 s after being hurt

; Heart colours
HUD_RED         equ     04h
HUD_DARK        equ     08h

; Row 1 positions

; Row 2 positions

; Game states (index into state_table)
ST_TITLE        equ     0
ST_PLAYING      equ     1
ST_PAUSED       equ     2
ST_DYING        equ     3
ST_LIFE_LOST    equ     4
ST_WIN          equ     5
ST_LEVEL_DONE   equ     6
ST_GAME_OVER    equ     7
ST_EXIT         equ     8

LIFE_LOST_FRAMES equ     60              ; Life-lost screen, about 2 s
WIN_FRAMES      equ     60              ; slide down the pole and walk off
DEATH_GRAVITY   equ     0080h           ; stronger gravity for the death fall
DEATH_HOP       equ     0F900h          ; -7.0 px/frame, rises about 48 px
FLAG_COL        equ     58              ; map column of the flag pole

; Enemy record (10 words)
ENEMY_COUNT     equ     6
ENEMY_SIZE      equ     20
E_TYPE          equ     0
E_STATE         equ     2
E_X             equ     4               ; world X in pixels
E_Y             equ     6               ; 8.8 fixed point
E_VY            equ     8               ; 8.8 fixed point
E_SPEED         equ     10              ; 8.8 fixed point
E_DIR           equ     12              ; 1 = right, -1 = left
E_TIMER         equ     14
E_GRACE         equ     16
E_XFRAC         equ     18

ET_GOOMBA       equ     0
ET_KOOPA        equ     1

ES_WAIT         equ     0
ES_WALK         equ     1
ES_FLAT         equ     2
ES_SHELL        equ     3
ES_SLIDE        equ     4
ES_GONE         equ     5

; Mushroom record (5 words)
MUSH_COUNT      equ     2
MUSH_SIZE       equ     10
M_ACTIVE        equ     0
M_X             equ     2
M_Y             equ     4
M_VY            equ     6
M_DIR           equ     8

; Macros: each one is just push parameters, call, then add sp.
%macro FILL 5                            ; x, y, width, height, colour -> FillRect
        push    word %5
        push    word %4
        push    word %3
        push    word %2
        push    word %1
        call    FillRect
        add     sp, 10
%endmacro

%macro FRAME 5                          ; x, y, width, height, colour -> DrawBorder
        push    word %5
        push    word %4
        push    word %3
        push    word %2
        push    word %1
        call    DrawBorder
        add     sp, 10
%endmacro

%macro TEXT 4                           ; x, y, string, colour -> DrawString
        push    word %4
        push    word %3
        push    word %2
        push    word %1
        call    DrawString
        add     sp, 8
%endmacro

%macro CTEXT 3                          ; y, string, colour -> DrawCentered
        push    word %3
        push    word %2
        push    word %1
        call    DrawCentered
        add     sp, 6
%endmacro

%macro DEC 5                            ; x, y, value, digits, colour -> DrawDecimal
        push    word %5
        push    word %4
        push    word %3
        push    word %2
        push    word %1
        call    DrawDecimal
        add     sp, 10
%endmacro

%macro SPRITE 4                         ; x, y, sprite, flags -> DrawSprite
        push    word %4
        push    word %3
        push    word %2
        push    word %1
        call    DrawSprite
        add     sp, 8
%endmacro

%macro TILE 3                           ; x, y, tile code -> DrawTile
        push    word %3
        push    word %2
        push    word %1
        call    DrawTile
        add     sp, 6
%endmacro

%macro SETSTATE 1                       ; new state -> SetState
        push    word %1
        call    SetState
        add     sp, 2
%endmacro

%macro KEY 1                            ; scan code -> AL = 1 on a fresh press
        push    word %1
        call    KeyPressed
        add     sp, 2
        cmp     al, 0
%endmacro

start:
        cli
        mov     ax, cs
        mov     ds, ax
        mov     es, ax
        mov     ss, ax
        mov     sp, 0FFFEh
        sti

        ; Frame buffer = the 64 KB segment right after our own segment
        mov     ax, cs
        add     ax, 1000h
        mov     [frame_seg], ax

        ; VGA Mode 13h
        mov     ax, 0013h
        int     10h

        ; Level + game state (the title screen is the first thing shown)
        call    InitMap
        call    ResetLevelState

        ; Install hardware keyboard and timer handlers
        call    InstallKeyboard
        call    InstallTimer
        push    word PIT_DIVISOR
        call    SetTimerRate
        add     sp, 2
        call    GameLoop
        push    word 0                  ; 0 = normal 18.2 Hz
        call    SetTimerRate
        add     sp, 2
        call    RestoreTimer
        call    RestoreKeyboard

        mov     ax, 0003h
        int     10h
        mov     ax, 4C00h
        int     21h


; =====================================================================
; MODULE 2 - TEST SCREEN
; =====================================================================
; ------------------------------------------
; PutPixel
; Purpose: Draws one pixel in the frame buffer.
; Inputs: [BP+4]=X, [BP+6]=Y, [BP+8]=colour
; Outputs: One pixel written
; Registers changed: None
; ------------------------------------------
PutPixel:
        push    bp
        mov     bp, sp
        push    ax
        push    di
        push    es

        cmp     word [bp+4], SCREEN_W       ; skip if off screen
        jae     .done
        cmp     word [bp+6], SCREEN_H
        jae     .done

        mov     ax, [frame_seg]
        mov     es, ax
        mov     di, [bp+6]
        mov     ax, di
        shl     di, 8                       ; y * 256
        shl     ax, 6                       ; y * 64
        add     di, ax                      ; y * 320
        add     di, [bp+4]
        mov     al, [bp+8]
        mov     [es:di], al
.done:
        pop     es
        pop     di
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; ShowTestScreen
; Purpose: Shows 16 colour boxes and a pixel line (press T on the title).
; Inputs: None
; Outputs: Test picture in the frame buffer
; Registers changed: None
; ------------------------------------------
ShowTestScreen:
        push    ax
        push    bx
        push    cx

        call    ClearFrame
        xor     cx, cx                      ; CX = colour number
        mov     bx, 32                      ; BX = X of the box
.box:
        FILL    bx, 60, 14, 40, cx
        add     bx, 16
        inc     cx
        cmp     cx, 16
        jb      .box

        mov     bx, 32
.dot:
        push    word 0Fh
        push    word 120
        push    bx
        call    PutPixel
        add     sp, 6
        add     bx, 2
        cmp     bx, 288
        jb      .dot

        pop     cx
        pop     bx
        pop     ax
        ret


; =====================================================================
; MODULE 3 - LEVEL MAP AND TILE DRAWING
; =====================================================================

; ------------------------------------------
; InitMap
; Purpose: Builds the original 60x12 level map in level_original.
; Inputs: None
; Outputs: level_original populated with tile codes
; Registers changed: None (all preserved)
; ------------------------------------------
InitMap:
        push ax
        push cx
        push di
        push es

        mov ax, cs
        mov es, ax

        mov di, level_original
        xor al, al
        mov cx, MAP_SIZE
        cld
        rep stosb

        ; Ground rows 10 and 11
        mov di, level_original + 600
        mov al, 1
        mov cx, 120
        rep stosb

        ; Two pits
        mov byte [level_original+610], 0
        mov byte [level_original+611], 0
        mov byte [level_original+670], 0
        mov byte [level_original+671], 0

        mov byte [level_original+630], 0
        mov byte [level_original+631], 0
        mov byte [level_original+632], 0
        mov byte [level_original+690], 0
        mov byte [level_original+691], 0
        mov byte [level_original+692], 0

        ; First brick group
        mov byte [level_original+427], 2
        mov byte [level_original+428], 2
        mov byte [level_original+429], 2

        ; Second brick group
        mov byte [level_original+441], 2
        mov byte [level_original+442], 2
        mov byte [level_original+443], 2

        ; Three coin question blocks
        mov byte [level_original+365], 3
        mov byte [level_original+378], 3
        mov byte [level_original+386], 3

        ; Two mushroom question blocks
        mov byte [level_original+372], 4
        mov byte [level_original+400], 4

        ; First pipe - 2 tiles high
        mov byte [level_original+494], 6
        mov byte [level_original+495], 7
        mov byte [level_original+554], 8
        mov byte [level_original+555], 9

        ; Second pipe - 3 tiles high
        mov byte [level_original+458], 6
        mov byte [level_original+459], 7
        mov byte [level_original+518], 8
        mov byte [level_original+519], 9
        mov byte [level_original+578], 8
        mov byte [level_original+579], 9

        ; Ten free coins
        mov byte [level_original+303], 11
        mov byte [level_original+304], 11
        mov byte [level_original+254], 11
        mov byte [level_original+316], 11
        mov byte [level_original+265], 11
        mov byte [level_original+328], 11
        mov byte [level_original+275], 11
        mov byte [level_original+342], 11
        mov byte [level_original+347], 11
        mov byte [level_original+350], 11

        ; Four ascending stair steps
        mov byte [level_original+591], 10

        mov byte [level_original+532], 10
        mov byte [level_original+592], 10

        mov byte [level_original+473], 10
        mov byte [level_original+533], 10
        mov byte [level_original+593], 10

        mov byte [level_original+414], 10
        mov byte [level_original+474], 10
        mov byte [level_original+534], 10
        mov byte [level_original+594], 10

        ; Seven-tile flag pole
        mov byte [level_original+178], 12
        mov byte [level_original+238], 12
        mov byte [level_original+298], 12
        mov byte [level_original+358], 12
        mov byte [level_original+418], 12
        mov byte [level_original+478], 12
        mov byte [level_original+538], 12

        ; Flag pole base
        mov byte [level_original+598], 1

        pop es
        pop di
        pop cx
        pop ax
        ret


; ------------------------------------------
; ResetMap
; Purpose: Copies level_original into level_working using REP MOVSB.
; Inputs: None
; Outputs: level_working restored to initial level state
; Registers changed: None
; ------------------------------------------
ResetMap:
        push ax
        push cx
        push si
        push di
        push ds
        push es

        push cs
        pop ds
        push cs
        pop es

        mov si, level_original
        mov di, level_working
        mov cx, MAP_SIZE
        cld
        rep movsb

        pop es
        pop ds
        pop di
        pop si
        pop cx
        pop ax
        ret


; ------------------------------------------
; ResetLevelState
; Purpose: Resets working map, camera, clock, and Mario 8.8 state.
; Inputs: None
; Outputs: Game/hero state reset for start of level or new life
; Registers changed: None
; ------------------------------------------
ResetLevelState:
        push    ax

        call    ResetMap
        mov     word [camera_x], 0
        mov     word [game_clock], 300
        mov     byte [sec_ticks], 0

        ; Mario position: X is 12.4 (pixels << 4), Y is 8.8 (pixels << 8)
        mov     ax, HERO_START_X
        shl     ax, 4
        mov     [hero_x], ax

        mov     ax, HERO_START_Y
        shl     ax, 8
        mov     [hero_y], ax

        mov     word [hero_vx], 0
        mov     word [hero_vy], 0
        mov     byte [hero_flip], 1
        mov     byte [hero_moving], 0
        mov     byte [on_ground], 1
        mov     byte [hero_form], 0     ; 0 = Small Mario, 1 = Super Mario
        mov     byte [hero_hp], 1
        mov     word [invuln_timer], 0
        mov     byte [stomp_chain], 0
        mov     byte [hero_dead], 0
        mov     byte [level_won], 0
        mov     byte [space_was_down], 0
        call    ResetEnemies
        call    ResetMushrooms

        pop     ax
        ret


; ------------------------------------------
; DrawTile
; Purpose: Draws one 16x16 tile into frame buffer, clipped horizontally.
; Inputs: [BP+4] = screen X (signed), [BP+6] = screen Y, [BP+8] = tile code
; Outputs: Pixels written to frame_seg
; Registers changed: None
; ------------------------------------------
DrawTile:
        push bp
        mov bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push es

        ; Horizontal clipping: si = first visible x, dx = visible width
        mov si, [bp+4]
        mov ax, si
        add ax, TILE_SIZE               ; right edge
        cmp si, 0
        jge .left_ok
        xor si, si
.left_ok:
        cmp ax, SCREEN_W
        jle .right_ok
        mov ax, SCREEN_W
.right_ok:
        sub ax, si
        jle .done                       ; fully off-screen
        mov dx, ax

        ; di = y*320 + x  (y*256 + y*64)
        mov ax, [bp+6]
        mov di, ax
        shl ax, 8
        shl di, 6
        add di, ax
        add di, si

        mov ax, [frame_seg]
        mov es, ax

        ; SI = tile_gfx + code * 256 + number of columns cut off on the left
        mov bx, si
        sub bx, [bp+4]
        xor ax, ax
        mov al, [bp+8]
        shl ax, 8
        add ax, bx
        add ax, tile_gfx
        mov si, ax

        mov bx, TILE_SIZE
.tile_row_loop:
        mov cx, dx
        push si
        push di
.pixel_loop:
        mov al, [si]
        cmp al, 0                       ; 0 = see-through
        je .skip_pixel
        mov [es:di], al
.skip_pixel:
        inc si
        inc di
        loop .pixel_loop
        pop di
        pop si
        add si, TILE_SIZE
        add di, SCREEN_W
        dec bx
        jnz .tile_row_loop

.done:
        pop es
        pop di
        pop si
        pop dx
        pop cx
        pop bx
        pop ax
        pop bp
        ret


; ------------------------------------------
; DrawMap
; Purpose: Draws visible map columns (camera_x/16) with pixel offset (mod 16).
; Inputs: camera_x, level_working
; Outputs: Visible tiles drawn into frame_seg
; Registers changed: None
; ------------------------------------------
DrawMap:
        push ax
        push bx
        push cx
        push dx
        push si
        push di

        mov ax, [camera_x]
        shr ax, 4
        mov [map_start], ax
        mov ax, [camera_x]
        and ax, 15
        mov [map_off], ax

        mov word [map_row], 0

.row_loop:
        mov word [map_col], 0

.col_loop:
        mov ax, [map_start]
        add ax, [map_col]               ; world column
        cmp ax, MAP_WIDTH
        jae .next_col

        mov si, ax
        mov ax, [map_row]
        mov bx, MAP_WIDTH
        mul bx
        add si, ax

        xor ax, ax
        mov al, [level_working+si]
        cmp al, 0
        je .next_col
        mov dx, ax                      ; tile code

        mov ax, [map_col]
        shl ax, 4
        sub ax, [map_off]               ; screen x = col*16 - offset
        mov bx, [map_row]
        shl bx, 4                       ; screen y

        push dx
        push bx
        push ax
        call DrawTile
        add sp, 6

.next_col:
        inc word [map_col]
        cmp word [map_col], VIEW_COLS
        jne .col_loop

        inc word [map_row]
        cmp word [map_row], MAP_HEIGHT
        jne .row_loop

        pop di
        pop si
        pop dx
        pop cx
        pop bx
        pop ax
        ret


; ------------------------------------------
; GetTile
; Purpose: Returns tile code at world pixel coordinate (px, py).
; Inputs: [BP+4] = world X, [BP+6] = world Y
; Outputs: AL = tile code (0 if outside level bounds)
; Registers changed: AL
; ------------------------------------------
GetTile:
        push bp
        mov bp, sp
        push bx
        push dx
        push si

        mov ax, [bp+4]
        cmp ax, LEVEL_W_PX
        jae .outside                    ; also catches negative X
        mov ax, [bp+6]
        cmp ax, LEVEL_H_PX
        jae .outside

        mov ax, [bp+4]
        shr ax, 4
        mov si, ax

        mov ax, [bp+6]
        shr ax, 4
        mov bx, MAP_WIDTH
        mul bx
        add si, ax

        mov al, [level_working+si]
        jmp .done

.outside:
        xor al, al

.done:
        pop si
        pop dx
        pop bx
        pop bp
        ret


; ------------------------------------------
; IsSolidTile
; Purpose: Checks whether tile code in AL is solid (blocks movement).
; Inputs: AL = tile code
; Outputs: CF = 1 if solid, CF = 0 if non-solid (sky, coin, flag pole)
; Registers changed: Flags (CF)
; ------------------------------------------
IsSolidTile:
        cmp     al, TILE_SKY
        je      .not_solid
        cmp     al, TILE_COIN
        je      .not_solid
        cmp     al, TILE_FLAG
        je      .not_solid
        stc
        ret
.not_solid:
        clc
        ret


; =====================================================================
; MODULE 4 - SPRITES
; =====================================================================

; ------------------------------------------
; DrawSprite
; Purpose: Draws a 16x16 or 16x32 sprite with 4-edge clipping, mirror,
;          and half-transparency flags.
; Inputs: [BP+4]=screen X, [BP+6]=screen Y, [BP+8]=addr, [BP+10]=flags
; Outputs: Sprite pixels written to frame_seg
; Registers changed: None
; ------------------------------------------
DrawSprite:
        push bp
        mov bp, sp
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push es

        mov ax, [bp+4]
        mov [sprite_x], ax
        mov ax, [bp+6]
        mov [sprite_y], ax
        mov ax, [bp+8]
        mov [sprite_addr], ax
        mov ax, [bp+10]
        mov [sprite_flags], al

        mov byte [sprite_height], 16
        test byte [sprite_flags], 4
        jz .height_ready
        mov byte [sprite_height], 32
.height_ready:
        mov ax, [frame_seg]
        mov es, ax
        mov byte [sprite_row], 0

.row_loop:
        mov ax, [sprite_y]
        xor bx, bx
        mov bl, [sprite_row]
        add ax, bx
        cmp ax, 0
        jge .check_bottom
        jmp near .next_row
.check_bottom:
        cmp ax, 200
        jl .row_visible
        jmp near .next_row
.row_visible:
        mov [sprite_screen_y], ax

        mov byte [sprite_col], 0
.col_loop:
        mov ax, [sprite_x]
        xor bx, bx
        mov bl, [sprite_col]
        add ax, bx
        cmp ax, 0
        jge .check_right
        jmp near .next_col
.check_right:
        cmp ax, 320
        jl .x_visible
        jmp near .next_col
.x_visible:
        mov [sprite_screen_x], ax

        ; Destination pixel position
        mov ax, [sprite_screen_y]
        mov bx, 320
        mul bx
        add ax, [sprite_screen_x]
        mov [sprite_dest], ax

        ; Source column (reversed when mirrored)
        xor ax, ax
        mov al, [sprite_col]
        test byte [sprite_flags], 1
        jz .source_col_ready
        mov ax, 15
        xor bx, bx
        mov bl, [sprite_col]
        sub ax, bx
.source_col_ready:
        mov bx, ax
        xor ax, ax
        mov al, [sprite_row]
        shl ax, 4
        add ax, bx
        add ax, [sprite_addr]
        mov si, ax
        mov al, [si]
        mov [sprite_pixel], al
        cmp al, 0
        je .next_col

        ; Bit 1 skips alternate pixels (half transparent)
        test byte [sprite_flags], 2
        jz .put_pixel
        mov ax, [sprite_screen_x]
        add ax, [sprite_screen_y]
        test ax, 1
        jnz .next_col

.put_pixel:
        mov di, [sprite_dest]
        mov al, [sprite_pixel]
        mov [es:di], al

.next_col:
        inc byte [sprite_col]
        cmp byte [sprite_col], 16
        jae .next_row
        jmp near .col_loop

.next_row:
        inc byte [sprite_row]
        mov al, [sprite_row]
        cmp al, [sprite_height]
        jae .draw_done
        jmp near .row_loop

.draw_done:
        pop es
        pop di
        pop si
        pop dx
        pop cx
        pop bx
        pop ax
        pop bp
        ret


; =====================================================================
; MODULE 5 - FRAME BUFFER AND BLOCK OPERATIONS
; =====================================================================

; ------------------------------------------
; ClearFrame
; Purpose: Fills the off-screen buffer with COL_SKY using REP STOSW.
; Inputs: frame_seg
; Outputs: Off-screen buffer cleared to sky colour
; Registers changed: None
; ------------------------------------------
ClearFrame:
        push ax
        push cx
        push di
        push es

        mov ax, [frame_seg]
        mov es, ax
        xor di, di
        mov ax, (COL_SKY << 8) | COL_SKY
        mov cx, FRAME_WORDS
        cld
        rep stosw

        pop es
        pop di
        pop cx
        pop ax
        ret


; ------------------------------------------
; Present
; Purpose: Copies the frame buffer to VGA video memory via REP MOVSW.
; Inputs: frame_seg
; Outputs: Screen updated at 0A000h
; Registers changed: None
; ------------------------------------------
Present:
        push ax
        push cx
        push si
        push di
        push ds
        push es

        mov ax, [frame_seg]
        mov ds, ax
        mov ax, VIDEO_SEG
        mov es, ax
        xor si, si
        xor di, di
        mov cx, FRAME_WORDS
        cld
        rep movsw

        pop es
        pop ds
        pop di
        pop si
        pop cx
        pop ax
        ret


; =====================================================================
; MODULE 6 - CAMERA AND SCROLLING
; =====================================================================

; ------------------------------------------
; UpdateCamera
; Purpose: Scrolls camera right when Mario passes screen X = 160,
;          clamped to 0..640, never scrolling left.
; Inputs: hero_x (12.4), camera_x
; Outputs: camera_x updated
; Registers changed: None
; ------------------------------------------
UpdateCamera:
        push ax

        mov ax, [hero_x]
        sar ax, 4                       ; whole-pixel world X
        sub ax, [camera_x]              ; screen_x
        cmp ax, CAM_FOLLOW_X
        jbe .done                       ; not past 160 yet

        mov ax, [hero_x]
        sar ax, 4
        sub ax, CAM_FOLLOW_X            ; camera that puts Mario at 160
        cmp ax, CAM_MAX_X
        jbe .clamped
        mov ax, CAM_MAX_X
.clamped:
        cmp ax, [camera_x]
        jbe .done                       ; never scroll back left
        mov [camera_x], ax
.done:
        pop ax
        ret


; ------------------------------------------
; DrawWorldSprite
; Purpose: Converts world X to screen X and draws if -16 < screen_x < 320.
; Inputs: [BP+4]=world X, [BP+6]=Y, [BP+8]=sprite addr, [BP+10]=flags
; Outputs: Sprite drawn if inside screen window
; Registers changed: None
; ------------------------------------------
DrawWorldSprite:
        push bp
        mov bp, sp
        push ax

        mov ax, [bp+4]
        sub ax, [camera_x]              ; screen_x (signed)
        cmp ax, -15
        jl .skip                        ; screen_x <= -16
        cmp ax, SCREEN_W
        jge .skip                       ; screen_x >= 320

        push word [bp+10]
        push word [bp+8]
        push word [bp+6]
        push ax
        call DrawSprite
        add sp, 8
.skip:
        pop ax
        pop bp
        ret


; ------------------------------------------
; DrawHero
; Purpose: Draws Mario at his whole-pixel world position with pose
;          (stand, run, jump) and form (Small 16x16 / Super 16x32).
; Inputs: hero_x, hero_y, on_ground, hero_moving, hero_flip, hero_form
; Outputs: Mario sprite drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawHero:
        push ax
        push bx
        push    cx
        push    dx

        ; Blink on alternate frames while invulnerable
        cmp word [invuln_timer], 0
        je .not_blinking
        test word [invuln_timer], 1
        jnz .done
.not_blinking:

        xor cx, cx
        mov cl, [hero_flip]             ; bit 0 = mirror

        cmp byte [hero_form], 0
        jne .super_sprites

        ; Small Mario (16x16)
        cmp byte [on_ground], 0
        jne .small_ground
        mov ax, mario_jump
        jmp .pose_done
.small_ground:
        mov ax, mario_stand
        cmp byte [hero_moving], 0
        je .pose_done
        inc byte [anim_cnt]
        test byte [anim_cnt], 1
        jz .pose_done
        mov ax, mario_run
        jmp .pose_done

.super_sprites:
        or cx, 4                        ; bit 2 = 16x32 sprite
        cmp byte [on_ground], 0
        jne .super_ground
        mov ax, super_jump
        jmp .pose_done
.super_ground:
        mov ax, super_stand
        cmp byte [hero_moving], 0
        je .pose_done
        inc byte [anim_cnt]
        test byte [anim_cnt], 1
        jz .pose_done
        mov ax, super_run

.pose_done:
        mov bx, [hero_y]
        shr bx, 8                       ; whole-pixel Y
        mov dx, [hero_x]
        sar dx, 4                       ; whole-pixel X

        push cx
        push ax
        push bx
        push dx
        call DrawWorldSprite
        add sp, 8

.done:
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret


; =====================================================================
; MODULE 8 - TIMER INTERRUPT AND GAME CLOCK
; =====================================================================

; ------------------------------------------
; SetTimerRate
; Purpose: Sets how often the timer interrupt happens.
; Inputs: [BP+4] = divisor for the timer chip (0 = normal speed)
; Outputs: Timer channel 0 reprogrammed
; Registers changed: None
; ------------------------------------------
SetTimerRate:
        push    bp
        mov     bp, sp
        push    ax

        cli
        mov     al, 36h                 ; channel 0, low byte then high byte
        out     43h, al
        mov     ax, [bp+4]
        out     40h, al
        mov     al, ah
        out     40h, al
        sti

        pop     ax
        pop     bp
        ret


; ------------------------------------------
; InstallTimer
; Purpose: Saves old INT 1Ch vector and installs Int1ChHandler.
; Inputs: None
; Outputs: INT 1Ch hooked
; Registers changed: None
; ------------------------------------------
InstallTimer:
        push    ax
        push    bx
        push    dx
        push    es

        mov     ax, 351Ch
        int     21h
        mov     [old_int1c_off], bx
        mov     [old_int1c_seg], es

        mov     dx, Int1ChHandler
        mov     ax, 251Ch
        int     21h

        pop     es
        pop     dx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; RestoreTimer
; Purpose: Restores the original INT 1Ch interrupt vector on exit.
; Inputs: old_int1c_off, old_int1c_seg
; Outputs: INT 1Ch restored
; Registers changed: None
; ------------------------------------------
RestoreTimer:
        push    ax
        push    dx
        push    ds

        mov     dx, [old_int1c_off]
        mov     ax, [old_int1c_seg]
        mov     ds, ax
        mov     ax, 251Ch
        int     21h

        pop     ds
        pop     dx
        pop     ax
        ret


; ------------------------------------------
; Int1ChHandler
; Purpose: Increments tick_counter on every timer tick (30 Hz),
;          decrements game_clock once per second, and chains to old ISR.
; Inputs: Hardware timer interrupt
; Outputs: tick_counter and game_clock updated
; Registers changed: None
; ------------------------------------------
Int1ChHandler:
        push    ax

        inc     word [cs:tick_counter]

        cmp     byte [cs:clock_running], 0
        je      .chain

        ; Count 30 ticks (~1 second) to decrement 300s clock
        cmp     word [cs:game_clock], 0
        je      .chain
        inc     byte [cs:sec_ticks]
cmp     byte [cs:sec_ticks], TICKS_PER_SEC
        jb      .chain
        mov     byte [cs:sec_ticks], 0
        dec     word [cs:game_clock]

.chain:
        pop     ax
        jmp     far [cs:old_int1c_off]


; ------------------------------------------
; WaitTick
; Purpose: Waits for tick_counter to advance, then syncs vertical retrace.
; Inputs: tick_counter, last_tick
; Outputs: last_tick updated
; Registers changed: None
; ------------------------------------------
WaitTick:
        push    ax
        push    dx

.wait_tick:
        mov     ax, [tick_counter]
        cmp     ax, [last_tick]
        je      .wait_tick
        mov     [last_tick], ax

        mov     dx, 03DAh
.wait_end:
        in      al, dx
        test    al, 8
        jnz     .wait_end
.wait_start:
        in      al, dx
        test    al, 8
        jz      .wait_start

        pop     dx
        pop     ax
        ret


; =====================================================================
; MODULE 9 - PLAYER MOVEMENT AND PHYSICS (8.8 FIXED POINT)
; =====================================================================

; ------------------------------------------
; JumpKeyHeld
; Purpose: Checks the jump keys (Up arrow or Space).
; Inputs: key_state
; Outputs: AL = 1 if a jump key is held
; Registers changed: AL
; ------------------------------------------
JumpKeyHeld:
        mov     al, [key_state+SC_UP]
        or      al, [key_state+SC_SPACE]
        ret


; ------------------------------------------
; UpdatePhysics
; Purpose: Updates Mario's 8.8 horizontal and vertical velocities
;          (walk, run, friction, braking, ground-only jump, variable
;          jump cut-off, gravity, max fall speed)
; Inputs: key_state, hero_vx, hero_vy, on_ground, space_was_down
; Outputs: hero_vx, hero_vy, hero_flip, hero_moving, on_ground updated
; Registers changed: None
; ------------------------------------------
UpdatePhysics:
        push    ax
        push    bx
        push    cx

        ; Decrement invulnerability timer if active
        cmp     word [invuln_timer], 0
        je      .horiz_input
        dec     word [invuln_timer]

.horiz_input:
        mov     byte [hero_moving], 0

        ; Determine current max horizontal speed (walk vs run with Left Shift)
        mov     cx, FP_MAX_WALK
        cmp     byte [key_state+SC_LSHIFT], 0
        je      .speed_limit_set
        mov     cx, FP_MAX_RUN
.speed_limit_set:

        mov     bl, [key_state+SC_RIGHT]
        or      bl, [key_state+SC_D]
        mov     bh, [key_state+SC_LEFT]
        or      bh, [key_state+SC_A]

        cmp     bl, 0
        je      .check_left
        cmp     bh, 0
        jne     .apply_friction           ; both directions held -> friction

        ; Accelerate right (faster braking if currently moving left)
        mov     byte [hero_flip], 1
        mov     byte [hero_moving], 1
        mov     ax, [hero_vx]
        cmp     ax, 0
        jge     .accel_right
        add     ax, FP_WALK_ACCEL * 2     ; faster braking
        jmp     .clamp_right
.accel_right:
        add     ax, FP_WALK_ACCEL
.clamp_right:
        cmp     ax, cx
        jle     .store_vx
        mov     ax, cx
        jmp     .store_vx

.check_left:
        cmp     bh, 0
        je      .apply_friction

        ; Accelerate left (faster braking if currently moving right)
        mov     byte [hero_flip], 0
        mov     byte [hero_moving], 1
        mov     ax, [hero_vx]
        cmp     ax, 0
        jle     .accel_left
        sub     ax, FP_WALK_ACCEL * 2     ; faster braking
        jmp     .clamp_left
.accel_left:
        sub     ax, FP_WALK_ACCEL
.clamp_left:
        neg     cx
        cmp     ax, cx
        jge     .store_vx
        mov     ax, cx
        jmp     .store_vx

.apply_friction:
        mov     ax, [hero_vx]
        cmp     ax, 0
        jg      .fric_pos
        jl      .fric_neg
        jmp     .store_vx
.fric_pos:
        sub     ax, FP_FRICTION
        jge     .store_vx
        xor     ax, ax
        jmp     .store_vx
.fric_neg:
        add     ax, FP_FRICTION
        jle     .store_vx
        xor     ax, ax

.store_vx:
        mov     [hero_vx], ax

        ; Jump on Space (39h) only when standing on solid ground (no double jump)
        call    JumpKeyHeld
        cmp     al, 0
        je      .space_released

        cmp     byte [space_was_down], 0
        jne     .update_gravity
        cmp     byte [on_ground], 0
        je      .update_gravity

        mov     word [hero_vy], FP_JUMP_START
        mov     byte [on_ground], 0
        jmp     .update_gravity

.space_released:
        ; Variable jump height: cut upward speed if Space released while rising
        cmp     byte [space_was_down], 0
        je      .update_gravity
        mov     ax, [hero_vy]
        cmp     ax, FP_JUMP_CUTOFF
        jge     .update_gravity
        mov     word [hero_vy], FP_JUMP_CUTOFF

.update_gravity:
        call    JumpKeyHeld
        mov     [space_was_down], al

        mov     ax, [hero_vy]
        add     ax, FP_GRAVITY
        cmp     ax, FP_MAX_FALL
        jle     .store_vy
        mov     ax, FP_MAX_FALL
.store_vy:
        mov     [hero_vy], ax

        pop     cx
        pop     bx
        pop     ax
        ret


; =====================================================================
; MODULE 10 - COLLISION DETECTION
; =====================================================================

; ------------------------------------------
; GetHeroHeight
; Purpose: Returns Mario's current sprite height in AX (16 Small, 32 Super).
; Inputs: hero_form
; Outputs: AX = 16 or 32
; Registers changed: AX
; ------------------------------------------
GetHeroHeight:
        mov     ax, 16
        cmp     byte [hero_form], 0
        je      .done
        mov     ax, 32
.done:
        ret


; ------------------------------------------
; UpdateCollision
; Purpose: Moves Mario one axis at a time (X then Y) using 8.8 fixed-point
;          velocities, resolves solid tiles via GetTile, checks head block
;          hits, landing (resets stomp_chain), pit (y >= 192), and flag pole.
; Inputs: hero_x, hero_y, hero_vx, hero_vy, camera_x
; Outputs: Updated hero_x, hero_y, hero_vx, hero_vy, on_ground, stomp_chain,
;          hero_dead, level_won, hit_block_col, hit_block_row, hit_block_code
; Registers changed: None
; ------------------------------------------
UpdateCollision:
        push    ax
        push    bx
        push    cx
        push    dx

        ; Record previous frame's foot Y for stomp check
        call    GetHeroHeight
        mov     bx, [hero_y]
        shr     bx, 8
        add     bx, ax
        dec     bx
        mov     [prev_feet_y], bx

        ; =============================================================
        ; STEP 1: HORIZONTAL AXIS MOVEMENT & TILE COLLISION
        ; =============================================================
        mov     ax, [hero_vx]
        sar     ax, 4                   ; 8.8 speed -> 12.4 position units
        add     ax, [hero_x]
        mov     [hero_x], ax

        sar     ax, 4
        cmp     ax, [camera_x]
        jge     .check_level_right
        mov     ax, [camera_x]
        shl     ax, 4
        mov     [hero_x], ax
        mov     word [hero_vx], 0
        jmp     .horiz_finished

.check_level_right:
        cmp     ax, LEVEL_W_PX - TILE_SIZE
        jle     .check_horizontal_tiles
        mov     ax, LEVEL_W_PX - TILE_SIZE
        shl     ax, 4
        mov     [hero_x], ax
        mov     word [hero_vx], 0
        jmp     .horiz_finished

.check_horizontal_tiles:
        cmp     word [hero_vx], 0
        jg      .moving_right
        jl      .moving_left
        jmp     .horiz_finished

.moving_right:
        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 13

        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, 2
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_right_wall

        cmp     byte [hero_form], 0     ; Super Mario also checks his middle
        je      .right_feet
        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, 16
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_right_wall
.right_feet:
        call    GetHeroHeight
        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, ax
        sub     dx, 2
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_right_wall
        jmp     .horiz_finished

.snap_right_wall:
        mov     ax, cx
        and     ax, 0FFF0h
        sub     ax, 14
        shl     ax, 4
        mov     [hero_x], ax
        mov     word [hero_vx], 0
        jmp     .horiz_finished

.moving_left:
        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 2

        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, 2
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_left_wall

        cmp     byte [hero_form], 0     ; Super Mario also checks his middle
        je      .left_feet
        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, 16
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_left_wall
.left_feet:
        call    GetHeroHeight
        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, ax
        sub     dx, 2
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_left_wall
        jmp     .horiz_finished

.snap_left_wall:
        mov     ax, cx
        and     ax, 0FFF0h
        add     ax, TILE_SIZE
        sub     ax, 2
        shl     ax, 4
        mov     [hero_x], ax
        mov     word [hero_vx], 0

.horiz_finished:
        ; =============================================================
        ; STEP 2: VERTICAL AXIS MOVEMENT & TILE COLLISION
        ; =============================================================
        mov     ax, [hero_y]
        cmp     word [hero_vy], 0
        jge     .move_down
        add     ax, [hero_vy]           ; moving up (vy is negative)
        jc      .store_y                ; carry = did not pass the top
        xor     ax, ax                  ; stop at the top of the screen
        mov     word [hero_vy], 0
        jmp     .store_y
.move_down:
        add     ax, [hero_vy]
.store_y:
        mov     [hero_y], ax

        ; Pit: Mario's TOP is below the map
        shr     ax, 8
        cmp     ax, LEVEL_H_PX
        jae     near .pit_death

        cmp     word [hero_vy], 0
        jl      .rising_head_check

        ; Falling or standing: test left and right feet below Mario
        mov     byte [on_ground], 0
        call    GetHeroHeight
        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, ax

        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 3
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .landed_on_tile

        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 12
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .landed_on_tile
        jmp     .check_special_tiles

.landed_on_tile:
        call    GetHeroHeight
        mov     bx, ax
        mov     ax, dx
        and     ax, 0FFF0h
        sub     ax, bx
        shl     ax, 8
        mov     [hero_y], ax
        mov     word [hero_vy], 0
        mov     byte [on_ground], 1
        mov     byte [stomp_chain], 0
        jmp     .check_special_tiles

.rising_head_check:
        mov     dx, [hero_y]
        shr     dx, 8

        ; centre of the head first, then the two sides
        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 8
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .hit_ceiling

        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 3
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .hit_ceiling

        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 12
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .hit_ceiling
        jmp     .check_special_tiles

.hit_ceiling:
        mov     [hit_block_code], al
        mov     ax, cx
        shr     ax, 4
        mov     [hit_block_col], al
        mov     ax, dx
        shr     ax, 4
        mov     [hit_block_row], al

        mov     ax, dx
        and     ax, 0FFF0h
        add     ax, TILE_SIZE
        shl     ax, 8
        mov     [hero_y], ax
        mov     word [hero_vy], 0
        jmp     .check_special_tiles

.pit_death:
        mov     byte [hero_dead], 1
        jmp     .done

.check_special_tiles:
        cmp     word [game_clock], 0
        jne     .check_flag
        mov     byte [hero_dead], 1
        jmp     .done

.check_flag:
        mov     cx, [hero_x]
        sar     cx, 4
        add     cx, 8

        call    GetHeroHeight
        shr     ax, 1
        mov     dx, [hero_y]
        shr     dx, 8
        add     dx, ax

        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        cmp     al, TILE_FLAG
        jne     .done
        mov     byte [level_won], 1

.done:
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; RectOverlap
; Purpose: Tests whether two axis-aligned rectangles A and B overlap.
; Inputs: [BP+4]=ax, [BP+6]=ay, [BP+8]=aw, [BP+10]=ah,
;         [BP+12]=bx, [BP+14]=by, [BP+16]=bw, [BP+18]=bh
; Outputs: AL = 1 if overlapping, AL = 0 otherwise
; Registers changed: AL
; ------------------------------------------
RectOverlap:
        push    bp
        mov     bp, sp

        mov     ax, [bp+4]
        add     ax, [bp+8]
        cmp     ax, [bp+12]
        jle     .no_hit

        mov     ax, [bp+12]
        add     ax, [bp+16]
        cmp     [bp+4], ax
        jge     .no_hit

        mov     ax, [bp+6]
        add     ax, [bp+10]
        cmp     ax, [bp+14]
        jle     .no_hit

        mov     ax, [bp+14]
        add     ax, [bp+18]
        cmp     [bp+6], ax
        jge     .no_hit

        mov     al, 1
        jmp     .done

.no_hit:
        xor     al, al

.done:
        pop     bp
        ret


; ------------------------------------------
; CheckStompOrHurt
; Purpose: Given an overlapping enemy rectangle, decides whether Mario
;          stomps it (moving down & prev_feet_y <= enemy upper half)
;          or gets hurt.
; Inputs: [BP+4]=enemy_x, [BP+6]=enemy_y, [BP+8]=enemy_h
; Outputs: AL = 1 if stomp (Mario bounces, stomp_chain++), AL = 0 if hurt
; Registers changed: AL
; ------------------------------------------
CheckStompOrHurt:
        push    bp
        mov     bp, sp
        push    bx

        cmp     byte [stomped_now], 0   ; already stomped one this frame
        jne     .check_height
        cmp     word [hero_vy], 0
        jle     .hurt
.check_height:

        mov     ax, [bp+6]
        mov     bx, [bp+8]
        shr     bx, 1
        add     ax, bx                  ; upper half threshold
        cmp     [prev_feet_y], ax
        jg      .hurt

        mov     word [hero_vy], FP_STOMP_BOUNCE
        mov     byte [on_ground], 0
        inc     byte [stomp_chain]
        mov     byte [stomped_now], 1
        mov     al, 1
        jmp     .done

.hurt:
        xor     al, al

.done:
        pop     bx
        pop     bp
        ret


; =====================================================================
; MODULE 11 - ENEMIES AND SHELLS
; =====================================================================

; ------------------------------------------
; GetHeroX
; Purpose: Returns Mario's whole-pixel world X.
; Inputs: hero_x
; Outputs: AX = world X
; Registers changed: AX
; ------------------------------------------
GetHeroX:
        mov     ax, [hero_x]
        shr     ax, 4
        ret


; ------------------------------------------
; GetHeroY
; Purpose: Returns Mario's whole-pixel Y (top of sprite).
; Inputs: hero_y
; Outputs: AX = Y
; Registers changed: AX
; ------------------------------------------
GetHeroY:
        mov     ax, [hero_y]
        shr     ax, 8
        ret


; ------------------------------------------
; AddScore
; Purpose: Adds points to the 32-bit score (ADD/ADC), clamped to 999999.
; Inputs: [BP+4] = points
; Outputs: score_lo, score_hi
; Registers changed: None
; ------------------------------------------
AddScore:
        push    bp
        mov     bp, sp
        push    ax

        mov     ax, [bp+4]
        add     [score_lo], ax
        adc     word [score_hi], 0
        cmp     word [score_hi], 0Fh
        jb      .done
        ja      .clamp
        cmp     word [score_lo], 423Fh
        jbe     .done
.clamp:
        mov     word [score_hi], 0Fh
        mov     word [score_lo], 423Fh
.done:
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; AddLife
; Purpose: Adds one life (never above 99).
; Inputs: lives
; Outputs: lives
; Registers changed: None
; ------------------------------------------
AddLife:
        cmp     byte [lives], 99
        jae     .done
        inc     byte [lives]
.done:
        ret


; ------------------------------------------
; ResetEnemies
; Purpose: Fills the enemy table from enemy_init (all enemies waiting).
; Inputs: enemy_init
; Outputs: enemy_table
; Registers changed: None
; ------------------------------------------
ResetEnemies:
        push    ax
        push    bx
        push    cx
        push    si
        push    di

        cld
        mov     si, enemy_init
        mov     di, enemy_table
        mov     cx, ENEMY_COUNT
.next:
        lodsw
        mov     [di+E_TYPE], ax
        mov     bx, FP_GOOMBA_SPEED
        cmp     ax, ET_KOOPA
        jne     .speed_ready
        mov     bx, FP_KOOPA_SPEED
.speed_ready:
        mov     [di+E_SPEED], bx
        lodsw
        mov     [di+E_X], ax
        lodsw
        shl     ax, 8
        mov     [di+E_Y], ax
        mov     word [di+E_STATE], ES_WAIT
        mov     word [di+E_VY], 0
        mov     word [di+E_DIR], -1
        mov     word [di+E_TIMER], 0
        mov     word [di+E_GRACE], 0
        mov     word [di+E_XFRAC], 0
        add     di, ENEMY_SIZE
        loop    .next

        pop     di
        pop     si
        pop     cx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; TryStepX
; Purpose: Moves an entity one pixel sideways unless a wall or the level
;          edge is in the way.
; Inputs: [BP+4] = address of X word, [BP+6] = direction (1 or -1),
;         [BP+8] = Y in pixels
; Outputs: AL = 1 if moved, 0 if blocked
; Registers changed: AL
; ------------------------------------------
TryStepX:
        push    bp
        mov     bp, sp
        push    bx
        push    cx
        push    dx

        mov     bx, [bp+4]
        mov     dx, [bp+6]
        mov     ax, [bx]
        add     ax, dx                  ; new X
        cmp     ax, 0
        jl      .blocked
        cmp     ax, LEVEL_W_PX - TILE_SIZE
        jg      .blocked

        mov     cx, ax                  ; probe the leading edge
        cmp     dx, 0
        jl      .probe
        add     cx, 15
.probe:
        mov     ax, [bp+8]
        add     ax, 8
        push    ax
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .blocked

        mov     ax, [bx]
        add     ax, dx
        mov     [bx], ax
        mov     al, 1
        jmp     .done

.blocked:
        xor     al, al
.done:
        pop     dx
        pop     cx
        pop     bx
        pop     bp
        ret


; ------------------------------------------
; FallStep
; Purpose: Gravity for an entity: lands on solid tiles, falls into pits.
; Inputs: [BP+4] = address of X word, [BP+6] = address of Y word (8.8),
;         [BP+8] = address of vertical speed word (8.8)
; Outputs: AL = 0 in the air, 1 on the ground, 2 below the map
; Registers changed: AL
; ------------------------------------------
FallStep:
        push    bp
        mov     bp, sp
        push    bx
        push    cx
        push    dx
        push    si
        push    di

        mov     si, [bp+4]
        mov     bx, [bp+6]
        mov     di, [bp+8]
        xor     cx, cx                  ; 0 = before moving, 1 = after

.check:
        mov     dx, [bx]
        shr     dx, 8
        add     dx, TILE_SIZE           ; feet Y
        mov     ax, [si]
        add     ax, 4                   ; left foot
        push    dx
        push    ax
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .grounded
        mov     ax, [si]
        add     ax, 11                  ; right foot
        push    dx
        push    ax
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jnc     .airborne

.grounded:
        and     dx, 0FFF0h
        sub     dx, TILE_SIZE
        shl     dx, 8
        mov     [bx], dx
        mov     word [di], 0
        mov     al, 1
        jmp     .done

.airborne:
        cmp     cx, 0
        jne     .still_air
        inc     cx
        mov     ax, [di]
        add     ax, FP_GRAVITY
        cmp     ax, FP_MAX_FALL
        jle     .speed_ok
        mov     ax, FP_MAX_FALL
.speed_ok:
        mov     [di], ax
        add     [bx], ax
        mov     ax, [bx]
        shr     ax, 8
        cmp     ax, LEVEL_H_PX
        jb      .check
        mov     al, 2
        jmp     .done

.still_air:
        xor     al, al
.done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     bp
        ret


; ------------------------------------------
; EnemiesTouch
; Purpose: Overlap test for two 16x16 enemy records (A shifted by an X offset).
; Inputs: [BP+4] = record A, [BP+6] = record B, [BP+8] = X offset for A
; Outputs: AL = 1 if overlapping
; Registers changed: AL
; ------------------------------------------
EnemiesTouch:
        push    bp
        mov     bp, sp
        push    bx
        push    si

        mov     si, [bp+4]
        mov     bx, [bp+6]
        mov     ax, [si+E_X]
        add     ax, [bp+8]
        sub     ax, [bx+E_X]
        add     ax, 15
        cmp     ax, 30                  ; |dx| < 16
        ja      .no
        mov     ax, [si+E_Y]
        sub     ax, [bx+E_Y]
        add     ax, 0FFFh
        cmp     ax, 1FFEh               ; |dy| < 16 pixels (8.8)
        ja      .no
        mov     al, 1
        jmp     .done
.no:
        xor     al, al
.done:
        pop     si
        pop     bx
        pop     bp
        ret


; ------------------------------------------
; BlockedByEnemy
; Purpose: Checks if the next pixel step would hit another walking enemy
;          or a stationary shell (walkers turn around there).
; Inputs: [BP+4] = enemy record
; Outputs: AL = 1 if blocked
; Registers changed: AL
; ------------------------------------------
BlockedByEnemy:
        push    bp
        mov     bp, sp
        push    bx
        push    si

        mov     si, [bp+4]
        mov     bx, enemy_table
.next:
        cmp     bx, si
        je      .skip
        mov     ax, [bx+E_STATE]
        cmp     ax, ES_WALK
        je      .test
        cmp     ax, ES_SHELL
        jne     .skip
.test:
        push    word [si+E_DIR]
        push    bx
        push    si
        call    EnemiesTouch
        add     sp, 6
        cmp     al, 0
        jne     .done
.skip:
        add     bx, ENEMY_SIZE
        cmp     bx, enemy_table_end
        jb      .next
        xor     al, al
.done:
        pop     si
        pop     bx
        pop     bp
        ret


; ------------------------------------------
; ShellKills
; Purpose: A sliding shell removes every walking enemy it touches (+500).
; Inputs: enemy_table
; Outputs: Enemies removed, score updated
; Registers changed: None
; ------------------------------------------
ShellKills:
        push    ax
        push    bx
        push    si

        mov     bx, enemy_table
.outer:
        cmp     word [bx+E_STATE], ES_SLIDE
        jne     .next_outer
        mov     si, enemy_table
.inner:
        cmp     word [si+E_STATE], ES_WALK
        jne     .next_inner
        push    word 0
        push    si
        push    bx
        call    EnemiesTouch
        add     sp, 6
        cmp     al, 0
        je      .next_inner
        mov     word [si+E_STATE], ES_GONE
        push    word 500
        call    AddScore
        add     sp, 2
.next_inner:
        add     si, ENEMY_SIZE
        cmp     si, enemy_table_end
        jb      .inner
.next_outer:
        add     bx, ENEMY_SIZE
        cmp     bx, enemy_table_end
        jb      .outer

        pop     si
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; UpdateEnemies
; Purpose: For every enemy: wake up near the screen, walk (turn at walls,
;          enemies and Koopa platform edges), fall, flatten timer, removal.
;          Then resolves shell kills.
; Inputs: enemy_table, camera_x
; Outputs: enemy_table updated
; Registers changed: None
; ------------------------------------------
UpdateEnemies:
        push    ax
        push    bx
        push    cx
        push    dx

        mov     bx, enemy_table
.next_enemy:
        cmp     word [bx+E_STATE], ES_GONE
        je      near .skip

        mov     ax, [bx+E_X]
        sub     ax, [camera_x]          ; screen X
        cmp     ax, -32
        jl      near .remove

        cmp     word [bx+E_STATE], ES_WAIT
        jne     .awake
        cmp     ax, SCREEN_W + TILE_SIZE
        jge     near .skip
        mov     word [bx+E_STATE], ES_WALK

.awake:
        cmp     word [bx+E_STATE], ES_FLAT
        jne     .not_flat
        dec     word [bx+E_TIMER]
        jnz     near .skip
        jmp     .remove

.not_flat:
        cmp     word [bx+E_GRACE], 0
        je      .grace_done
        dec     word [bx+E_GRACE]
.grace_done:
        cmp     word [bx+E_STATE], ES_SHELL
        je      .fall                   ; a stopped shell only falls

        mov     ax, [bx+E_XFRAC]        ; speed accumulates in 8.8
        add     ax, [bx+E_SPEED]
        mov     cl, ah
        xor     ch, ch                  ; CX = whole pixels to move
        xor     ah, ah
        mov     [bx+E_XFRAC], ax

.step_loop:
        jcxz    .fall
        cmp     word [bx+E_STATE], ES_WALK
        jne     .try_step
        cmp     word [bx+E_TYPE], ET_KOOPA
        jne     .check_enemies
        cmp     word [bx+E_VY], 0
        jne     .check_enemies

        mov     ax, [bx+E_X]            ; Koopa: look for ground ahead
        cmp     word [bx+E_DIR], 0
        jl      .edge_left
        add     ax, TILE_SIZE
        jmp     .edge_probe
.edge_left:
        dec     ax
.edge_probe:
        mov     dx, [bx+E_Y]
        shr     dx, 8
        add     dx, TILE_SIZE
        push    dx
        push    ax
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jnc     .turn

.check_enemies:
        push    bx
        call    BlockedByEnemy
        add     sp, 2
        cmp     al, 0
        jne     .turn

.try_step:
        mov     dx, [bx+E_Y]
        shr     dx, 8
        push    dx
        push    word [bx+E_DIR]
        lea     ax, [bx+E_X]
        push    ax
        call    TryStepX
        add     sp, 6
        cmp     al, 0
        je      .turn
        dec     cx
        jmp     .step_loop

.turn:
        neg     word [bx+E_DIR]

.fall:
        lea     ax, [bx+E_VY]
        push    ax
        lea     ax, [bx+E_Y]
        push    ax
        lea     ax, [bx+E_X]
        push    ax
        call    FallStep
        add     sp, 6
        cmp     al, 2
        jne     .skip

.remove:
        mov     word [bx+E_STATE], ES_GONE
.skip:
        add     bx, ENEMY_SIZE
        cmp     bx, enemy_table_end
        jb      near .next_enemy

        call    ShellKills

        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; HeroVsEnemies
; Purpose: Mario against every enemy: stomp with
;          chain points, hurt (Super shrinks, Small dies), kick a shell.
; Inputs: enemy_table, hero state
; Outputs: Enemy states, score, lives, hero_form, hero_hp, hero_dead
; Registers changed: None
; ------------------------------------------
HeroVsEnemies:
        push    ax
        push    bx
        push    dx
        push    si

        mov     byte [stomped_now], 0
        mov     bx, enemy_table
.next_enemy:
        mov     ax, [bx+E_STATE]
        cmp     ax, ES_WALK
        jb      near .skip
        cmp     ax, ES_FLAT
        je      near .skip
        cmp     ax, ES_GONE
        je      near .skip

        push    word 16                 ; enemy rectangle
        push    word 16
        mov     ax, [bx+E_Y]
        shr     ax, 8
        push    ax
        push    word [bx+E_X]
        call    GetHeroHeight           ; Mario rectangle (12 wide, centred)
        push    ax
        push    word 12
        call    GetHeroY
        push    ax
        call    GetHeroX
        add     ax, 2
        push    ax
        call    RectOverlap
        add     sp, 16
        cmp     al, 0
        je      near .skip

        cmp     word [bx+E_STATE], ES_SHELL
        je      near .shell_touch
        cmp     word [bx+E_STATE], ES_SLIDE
        jne     .stomp_test
        cmp     word [bx+E_GRACE], 0
        jne     near .skip

.stomp_test:
        mov     ax, [bx+E_Y]
        shr     ax, 8
        push    word 16
        push    ax
        push    word [bx+E_X]
        call    CheckStompOrHurt
        add     sp, 6
        cmp     al, 0
        je      .hurt

        mov     al, [stomp_chain]       ; chain points, 1-UP from the 11th
        cmp     al, 11
        jae     .one_up
        xor     ah, ah
        dec     ax
        shl     ax, 1
        mov     si, ax
        push    word [stomp_points+si]
        call    AddScore
        add     sp, 2
        jmp     .rewarded
.one_up:
        call    AddLife
.rewarded:
        call    JumpKeyHeld
        cmp     al, 0
        je      .bounce_done
        mov     word [hero_vy], FP_STOMP_BOUNCE_HI
.bounce_done:
        cmp     word [bx+E_STATE], ES_SLIDE
        je      .to_shell
        cmp     word [bx+E_TYPE], ET_KOOPA
        je      .to_shell
        mov     word [bx+E_STATE], ES_FLAT
        mov     word [bx+E_TIMER], FLAT_FRAMES
        jmp     .skip
.to_shell:
        mov     word [bx+E_STATE], ES_SHELL
        mov     word [bx+E_SPEED], 0
        mov     word [bx+E_GRACE], KICK_GRACE
        jmp     .skip

.hurt:
        cmp     word [invuln_timer], 0
        jne     .skip                   ; invulnerable: nothing happens
        cmp     byte [hero_form], 0
        jne     .shrink
        mov     byte [hero_dead], 1
        jmp     .skip
.shrink:
        mov     byte [hero_form], 0
        mov     byte [hero_hp], 1
        mov     word [invuln_timer], INVULN_FRAMES
        add     word [hero_y], 1000h    ; feet stay put, top moves down 16
        jmp     .skip

.shell_touch:
        cmp     word [bx+E_GRACE], 0
        jne     .skip
        push    word 400
        call    AddScore
        add     sp, 2
        mov     word [bx+E_STATE], ES_SLIDE
        mov     word [bx+E_SPEED], FP_SHELL_SPEED
        mov     word [bx+E_GRACE], KICK_GRACE
        mov     word [bx+E_DIR], 1      ; slide away from Mario
        call    GetHeroX
        add     ax, 8
        mov     dx, [bx+E_X]
        add     dx, 8
        cmp     ax, dx
        jl      .skip
        mov     word [bx+E_DIR], -1

.skip:
        add     bx, ENEMY_SIZE
        cmp     bx, enemy_table_end
        jb      near .next_enemy

        pop     si
        pop     dx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; DrawEnemies
; Purpose: Draws every enemy that is not removed (mirrored by direction).
; Inputs: enemy_table, camera_x
; Outputs: Sprites drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawEnemies:
        push    ax
        push    bx
        push    cx
        push    dx

        mov     bx, enemy_table
        mov     cx, ENEMY_COUNT
.next:
        mov     ax, [bx+E_STATE]
        cmp     ax, ES_GONE
        je      .skip

        mov     dx, goomba_walk
        cmp     ax, ES_FLAT
        jne     .not_flat
        mov     dx, goomba_flat
        jmp     .flags
.not_flat:
        cmp     ax, ES_SHELL
        jb      .by_type
        mov     dx, shell_sprite
        jmp     .flags
.by_type:
        cmp     word [bx+E_TYPE], ET_KOOPA
        jne     .flags
        mov     dx, koopa_walk
.flags:
        xor     ax, ax                  ; art faces left, mirror when going right
        cmp     word [bx+E_DIR], 0
        jl      .draw
        mov     ax, 1
.draw:
        push    ax
        push    dx
        mov     ax, [bx+E_Y]
        shr     ax, 8
        push    ax
        push    word [bx+E_X]
        call    DrawWorldSprite
        add     sp, 8
.skip:
        add     bx, ENEMY_SIZE
        loop    .next

        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret


; =====================================================================
; MODULE 12 - BLOCKS, COINS AND POWER-UPS
; =====================================================================

; ------------------------------------------
; AddCoin
; Purpose: Coins +1; at 100 coins the counter resets and Mario gets a life.
; Inputs: coins
; Outputs: coins, lives
; Registers changed: None
; ------------------------------------------
AddCoin:
        inc     byte [coins]
        cmp     byte [coins], 100
        jb      .done
        mov     byte [coins], 0
        call    AddLife
.done:
        ret


; ------------------------------------------
; ResetMushrooms
; Purpose: Removes every mushroom.
; Inputs: None
; Outputs: mush_table cleared
; Registers changed: None
; ------------------------------------------
ResetMushrooms:
        push    ax
        push    cx
        push    di
        push    es

        push    cs
        pop     es
        cld
        mov     di, mush_table
        mov     cx, MUSH_COUNT * MUSH_SIZE / 2
        xor     ax, ax
        rep     stosw

        pop     es
        pop     di
        pop     cx
        pop     ax
        ret


; ------------------------------------------
; SpawnMushroom
; Purpose: Puts a mushroom on top of a block, moving right.
; Inputs: [BP+4] = block column, [BP+6] = block row
; Outputs: A free mushroom record is filled (nothing if all are used)
; Registers changed: None
; ------------------------------------------
SpawnMushroom:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        push    cx

        mov     bx, mush_table
        mov     cx, MUSH_COUNT
.find:
        cmp     word [bx+M_ACTIVE], 0
        je      .free
        add     bx, MUSH_SIZE
        loop    .find
        jmp     .done
.free:
        mov     word [bx+M_ACTIVE], 1
        mov     ax, [bp+4]
        shl     ax, 4
        mov     [bx+M_X], ax
        mov     ax, [bp+6]
        dec     ax
        shl     ax, 4
        shl     ax, 8
        mov     [bx+M_Y], ax
        mov     word [bx+M_VY], 0
        mov     word [bx+M_DIR], 1
.done:
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; UpdateMushrooms
; Purpose: Moves each mushroom 1 px/frame, turns at walls, applies gravity,
;          removes it in a pit or when left far behind.
; Inputs: mush_table, camera_x
; Outputs: mush_table updated
; Registers changed: None
; ------------------------------------------
UpdateMushrooms:
        push    ax
        push    bx
        push    dx

        mov     bx, mush_table
.next:
        cmp     word [bx+M_ACTIVE], 0
        je      .skip

        mov     ax, [bx+M_X]
        sub     ax, [camera_x]
        cmp     ax, -32
        jl      .remove

        mov     dx, [bx+M_Y]
        shr     dx, 8
        push    dx
        push    word [bx+M_DIR]
        lea     ax, [bx+M_X]
        push    ax
        call    TryStepX
        add     sp, 6
        cmp     al, 0
        jne     .fall
        neg     word [bx+M_DIR]

.fall:
        lea     ax, [bx+M_VY]
        push    ax
        lea     ax, [bx+M_Y]
        push    ax
        lea     ax, [bx+M_X]
        push    ax
        call    FallStep
        add     sp, 6
        cmp     al, 2
        jne     .skip
.remove:
        mov     word [bx+M_ACTIVE], 0
.skip:
        add     bx, MUSH_SIZE
        cmp     bx, mush_table_end
        jb      .next

        pop     dx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; HeroVsMushrooms
; Purpose: Collects a touched mushroom: +1000, and Small Mario becomes
;          Super with his feet kept in place (HP never above 2).
; Inputs: mush_table, hero state
; Outputs: Score, hero_form, hero_hp, hero_y, mush_table
; Registers changed: None
; ------------------------------------------
HeroVsMushrooms:
        push    ax
        push    bx

        mov     bx, mush_table
.next:
        cmp     word [bx+M_ACTIVE], 0
        je      .skip

        push    word 16
        push    word 16
        mov     ax, [bx+M_Y]
        shr     ax, 8
        push    ax
        push    word [bx+M_X]
        call    GetHeroHeight
        push    ax
        push    word 12
        call    GetHeroY
        push    ax
        call    GetHeroX
        add     ax, 2
        push    ax
        call    RectOverlap
        add     sp, 16
        cmp     al, 0
        je      .skip

        mov     word [bx+M_ACTIVE], 0
        push    word 1000
        call    AddScore
        add     sp, 2
        cmp     byte [hero_form], 0
        jne     .skip
        mov     byte [hero_form], 1
        mov     byte [hero_hp], 2
        sub     word [hero_y], 1000h    ; feet stay put, top moves up 16
.skip:
        add     bx, MUSH_SIZE
        cmp     bx, mush_table_end
        jb      .next

        pop     bx
        pop     ax
        ret


; ------------------------------------------
; ProcessBlockHit
; Purpose: Reacts to the block Mario hit with his head:
;          brick (Super breaks it, +50), "?" coin (+200), "?" mushroom.
;          Changes only the working map.
; Inputs: hit_block_code, hit_block_col, hit_block_row, hero_form
; Outputs: level_working, score, coins, mushrooms; hit_block_code cleared
; Registers changed: None
; ------------------------------------------
ProcessBlockHit:
        push    ax
        push    cx
        push    dx
        push    si

        cmp     byte [hit_block_code], 0
        je      .done

        xor     cx, cx
        mov     cl, [hit_block_col]
        xor     dx, dx
        mov     dl, [hit_block_row]
        mov     ax, dx
        imul    ax, ax, MAP_WIDTH
        add     ax, cx
        mov     si, ax                  ; map offset of the block

        mov     al, [level_working+si]
        cmp     al, TILE_BRICK
        je      .brick
        cmp     al, TILE_Q_COIN
        je      .coin
        cmp     al, TILE_Q_MUSH
        je      .mushroom
        jmp     .clear

.brick:
        cmp     byte [hero_form], 0
        je      .clear                  ; Small Mario only bumps it
        mov     byte [level_working+si], TILE_SKY
        push    word 50
        call    AddScore
        add     sp, 2
        jmp     .clear

.coin:
        mov     byte [level_working+si], TILE_EMPTY
        call    AddCoin
        push    word 200
        call    AddScore
        add     sp, 2
        jmp     .clear

.mushroom:
        mov     byte [level_working+si], TILE_EMPTY
        push    dx
        push    cx
        call    SpawnMushroom
        add     sp, 4

.clear:
        mov     byte [hit_block_code], 0
.done:
        pop     si
        pop     dx
        pop     cx
        pop     ax
        ret


; ------------------------------------------
; CollectMapCoins
; Purpose: Collects every coin tile that Mario's hitbox overlaps
;          (+200, coins +1, tile becomes sky).
; Inputs: hero_x, hero_y, hero_form
; Outputs: level_working, coins, score
; Registers changed: None
; ------------------------------------------
CollectMapCoins:
        push    ax
        push    cx
        push    dx
        push    si

        call    GetHeroY
        cmp     ax, LEVEL_H_PX
        jae     .done                   ; fell out of the map
        mov     dx, ax
        call    GetHeroHeight
        add     ax, dx
        dec     ax
        shr     ax, 4
        cmp     ax, MAP_HEIGHT - 1
        jbe     .row_ok
        mov     ax, MAP_HEIGHT - 1
.row_ok:
        mov     [scan_row1], ax
        shr     dx, 4                   ; first row

        call    GetHeroX
        mov     cx, ax
        add     ax, 2
        shr     ax, 4
        mov     [scan_col0], ax
        add     cx, 13
        shr     cx, 4
        mov     [scan_col1], cx

.row_loop:
        mov     cx, [scan_col0]
.col_loop:
        mov     ax, dx
        imul    ax, ax, MAP_WIDTH
        add     ax, cx
        mov     si, ax
        cmp     byte [level_working+si], TILE_COIN
        jne     .next_col
        mov     byte [level_working+si], TILE_SKY
        call    AddCoin
        push    word 200
        call    AddScore
        add     sp, 2
.next_col:
        inc     cx
        cmp     cx, [scan_col1]
        jbe     .col_loop
        inc     dx
        cmp     dx, [scan_row1]
        jbe     .row_loop

.done:
        pop     si
        pop     dx
        pop     cx
        pop     ax
        ret


; ------------------------------------------
; DrawMushrooms
; Purpose: Draws every active mushroom.
; Inputs: mush_table, camera_x
; Outputs: Sprites drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawMushrooms:
        push    ax
        push    bx

        mov     bx, mush_table
.next:
        cmp     word [bx+M_ACTIVE], 0
        je      .skip
        push    word 0
        push    word mushroom_sprite
        mov     ax, [bx+M_Y]
        shr     ax, 8
        push    ax
        push    word [bx+M_X]
        call    DrawWorldSprite
        add     sp, 8
.skip:
        add     bx, MUSH_SIZE
        cmp     bx, mush_table_end
        jb      .next

        pop     bx
        pop     ax
        ret

; =====================================================================
; MODULE 13 - SCORE, HEALTH, LIVES AND HUD
; =====================================================================

; ------------------------------------------
; DrawChar
; Purpose: Draws one 8x8 glyph into the frame buffer at (x, y).
; Inputs: [BP+4]=screen X, [BP+6]=screen Y, [BP+8]=glyph index, [BP+10]=colour
; Outputs: 8x8 pixels written into frame_seg
; Registers changed: None
; ------------------------------------------
DrawChar:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    es

        mov     ax, [bp+4]
        cmp     ax, 0
        jl      .done
        cmp     ax, SCREEN_W - 8
        jg      .done
        mov     ax, [bp+6]
        cmp     ax, 0
        jl      .done
        cmp     ax, SCREEN_H - 8
        jg      .done

        mov     ax, [bp+8]
        shl     ax, 3
        mov     si, font_8x8
        add     si, ax

        mov     ax, [bp+6]
        mov     bx, 320
        mul     bx
        add     ax, [bp+4]
        mov     di, ax

        mov     ax, [frame_seg]
        mov     es, ax
        mov     dl, [bp+10]
        mov     cx, 8
.row:
        mov     al, [si]
        mov     bx, 8
.col:
        test    al, 80h
        jz      .skip
        mov     [es:di], dl
.skip:
        shl     al, 1
        inc     di
        dec     bx
        jnz     .col
        add     di, 320 - 8
        inc     si
        dec     cx
        jnz     .row

.done:
        pop     es
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; DrawNumber
; Purpose: Draws N ASCII digits at (X,Y) using the font.
; Inputs: [BP+4]=X, [BP+6]=Y, [BP+8]=digit pointer, [BP+10]=len, [BP+12]=colour
; Outputs: digits drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawNumber:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        push    cx
        push    si

        mov     si, [bp+8]
        mov     cx, [bp+10]
        mov     bx, [bp+4]
.loop:
        jcxz    .done
        xor     ah, ah
        lodsb
        sub     al, '0'
        push    word [bp+12]
        push    ax
        push    word [bp+6]
        push    bx
        call    DrawChar
        add     sp, 8
        add     bx, 8
        dec     cx
        jmp     .loop
.done:
        pop     si
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; ScoreToDecimal
; Purpose: 32-bit score_hi:score_lo -> 6 ASCII digits in digit_buf.
; Inputs: score_hi, score_lo
; Outputs: digit_buf[0..5] = '0'..'9'
; Registers changed: None
; ------------------------------------------
ScoreToDecimal:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di

        mov     dx, [score_hi]
        mov     ax, [score_lo]
        mov     bx, 10
        mov     si, digit_buf + 5
        mov     cx, 6
.loop:
        push    ax                      ; keep the low word
        mov     ax, dx
        xor     dx, dx
        div     bx                      ; divide the high word first
        mov     di, ax
        pop     ax
        div     bx                      ; then remainder:low word
        add     dl, '0'
        mov     [si], dl
        dec     si
        mov     dx, di                  ; DX:AX = new quotient
        loop    .loop

        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; DrawHeart
; Purpose: Draws filled or empty heart at (X,Y).
; Inputs: [BP+4]=X, [BP+6]=Y, [BP+8]=1 filled / 0 empty
; Outputs: heart glyph into frame buffer
; Registers changed: None
; ------------------------------------------
DrawHeart:
        push    bp
        mov     bp, sp
        mov     ax, [bp+8]
        cmp     ax, 0
        je      .empty
        push    word HUD_RED
        jmp     .draw
.empty:
        push    word HUD_DARK
.draw:
        push    word 38
        push    word [bp+6]
        push    word [bp+4]
        call    DrawChar
        add     sp, 8
        pop     bp
        ret


; ------------------------------------------
; DrawHUD
; Purpose: Draws the HUD in the top 16 pixels.
;          Row 1: SCORE, COINS, WORLD.  Row 2: LIVES, hearts, TIME.
; Inputs: score, coins, lives, hero_hp, game_clock
; Outputs: HUD drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawHUD:
        push    ax

        TEXT    4, 0, s_score, 0Fh
        call    ScoreToDecimal
        push    word 0Fh
        push    word 6
        push    word digit_buf
        push    word 0
        push    word 52
        call    DrawNumber
        add     sp, 10

        TEXT    120, 0, s_coins, 0Fh
        TEXT    168, 0, s_times, 0Fh
        xor     ax, ax
        mov     al, [coins]
        DEC     176, 0, ax, 2, 0Fh

        TEXT    240, 0, s_world, 0Fh

        TEXT    4, 8, s_lives, 0Fh
        TEXT    52, 8, s_times, 0Fh
        xor     ax, ax
        mov     al, [lives]
        DEC     60, 8, ax, 2, 0Fh

        xor     ax, ax                  ; first heart: filled if HP >= 1
        cmp     byte [hero_hp], 1
        jb      .heart1
        inc     ax
.heart1:
        push    ax
        push    word 8
        push    word 120
        call    DrawHeart
        add     sp, 6

        xor     ax, ax                  ; second heart: filled if HP = 2
        cmp     byte [hero_hp], 2
        jb      .heart2
        inc     ax
.heart2:
        push    ax
        push    word 8
        push    word 130
        call    DrawHeart
        add     sp, 6

        TEXT    240, 8, s_time, 0Fh
        DEC     280, 8, [game_clock], 3, 0Fh

        pop     ax
        ret

; =====================================================================
; MODULES 14 AND 15 - STATES, SCREENS, WIN, LOSE AND RESTART
; =====================================================================

; ------------------------------------------
; FillRect
; Purpose: Fills a rectangle in the frame buffer with one colour.
; Inputs: [BP+4]=X, [BP+6]=Y, [BP+8]=width, [BP+10]=height, [BP+12]=colour
; Outputs: Pixels written to frame_seg
; Registers changed: None
; ------------------------------------------
FillRect:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        push    cx
        push    dx
        push    di
        push    es

        mov     ax, [frame_seg]
        mov     es, ax
        mov     ax, [bp+6]
        mov     bx, SCREEN_W
        mul     bx
        add     ax, [bp+4]
        mov     di, ax
        mov     dx, [bp+10]
        mov     al, [bp+12]
        cld
.row:
        mov     cx, [bp+8]
        push    di
        rep     stosb
        pop     di
        add     di, SCREEN_W
        dec     dx
        jnz     .row

        pop     es
        pop     di
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; DrawBorder
; Purpose: Draws a 2-pixel rectangle outline.
; Inputs: [BP+4]=X, [BP+6]=Y, [BP+8]=width, [BP+10]=height, [BP+12]=colour
; Outputs: Pixels written to frame_seg
; Registers changed: None
; ------------------------------------------
DrawBorder:
        push    bp
        mov     bp, sp
        push    ax
        push    bx

        FILL     [bp+4], [bp+6], [bp+8], 2, [bp+12]          ; top
        mov     ax, [bp+6]
        add     ax, [bp+10]
        sub     ax, 2
        FILL     [bp+4], ax, [bp+8], 2, [bp+12]              ; bottom
        FILL     [bp+4], [bp+6], 2, [bp+10], [bp+12]         ; left
        mov     bx, [bp+4]
        add     bx, [bp+8]
        sub     bx, 2
        FILL     bx, [bp+6], 2, [bp+10], [bp+12]             ; right

        pop     bx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; DrawString
; Purpose: Draws a zero-terminated string with the 8x8 font (A-Z, 0-9, space,
;          ':', '-', '>', '+'; anything else is drawn as a blank).
; Inputs: [BP+4]=X, [BP+6]=Y, [BP+8]=string address, [BP+10]=colour
; Outputs: Text drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawString:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        push    si

        mov     si, [bp+8]
        mov     bx, [bp+4]
.next:
        lodsb
        cmp     al, 0
        je      .done
        cmp     al, 'A'
        jb      .not_letter
        cmp     al, 'Z'
        ja      .punct
        sub     al, 'A' - 12
        jmp     .draw
.not_letter:
        cmp     al, '0'
        jb      .punct
        cmp     al, '9'
        ja      .punct
        sub     al, '0'
        jmp     .draw
.punct:
        mov     ah, 11                  ; default: blank glyph
        cmp     al, ':'
        jne     .p1
        mov     ah, 10
.p1:
        cmp     al, '-'
        jne     .p2
        mov     ah, 39
.p2:
        cmp     al, '>'
        jne     .p3
        mov     ah, 40
.p3:
        cmp     al, '+'
        jne     .p4
        mov     ah, 41
.p4:
        cmp     al, ','
        jne     .p5
        mov     ah, 42
.p5:
        mov     al, ah
.draw:
        xor     ah, ah
        push    word [bp+10]
        push    ax
        push    word [bp+6]
        push    bx
        call    DrawChar
        add     sp, 8
        add     bx, 8
        jmp     .next

.done:
        pop     si
        pop     bx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; DrawCentered
; Purpose: Draws a string centred horizontally on the screen.
; Inputs: [BP+4]=Y, [BP+6]=string address, [BP+8]=colour
; Outputs: Text drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawCentered:
        push    bp
        mov     bp, sp
        push    ax
        push    si

        mov     si, [bp+6]
        xor     ax, ax
.len:
        cmp     byte [si], 0
        je      .got_len
        inc     si
        inc     ax
        jmp     .len
.got_len:
        shl     ax, 2
        neg     ax
        add     ax, SCREEN_W / 2        ; X = 160 - 4 * length
        push    word [bp+8]
        push    word [bp+6]
        push    word [bp+4]
        push    ax
        call    DrawString
        add     sp, 8

        pop     si
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; DrawDecimal
; Purpose: Draws a number with a fixed count of digits. Divides by 10, pushes
;          the remainders on the stack and pops them back in reverse order.
; Inputs: [BP+4]=X, [BP+6]=Y, [BP+8]=value, [BP+10]=digits, [BP+12]=colour
; Outputs: Digits drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawDecimal:
        push    bp
        mov     bp, sp
        push    ax
        push    bx
        push    cx
        push    dx

        mov     ax, [bp+8]
        mov     cx, [bp+10]
        mov     bx, 10
.split:
        xor     dx, dx
        div     bx
        push    dx
        loop    .split

        mov     cx, [bp+10]
        mov     bx, [bp+4]
.show:
        pop     ax
        push    word [bp+12]
        push    ax
        push    word [bp+6]
        push    bx
        call    DrawChar
        add     sp, 8
        add     bx, 8
        loop    .show

        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; KeyPressed
; Purpose: Detects a fresh key press. The keyboard handler sets key_latch when
;          a key goes down; reading it here clears it, so a press is seen once
;          even if it is shorter than a frame.
; Inputs: [BP+4] = scan code
; Outputs: AL = 1 if the key was pressed since the last check, otherwise 0
; Registers changed: AL
; ------------------------------------------
KeyPressed:
        push    bp
        mov     bp, sp
        push    bx

        mov     bx, [bp+4]
        xor     al, al
        xchg    al, [key_latch+bx]      ; read and clear in one step

        pop     bx
        pop     bp
        ret


; ------------------------------------------
; SetState
; Purpose: Switches the state machine; the game clock only runs in PLAYING.
; Inputs: [BP+4] = new state number
; Outputs: game_state, state_timer, clock_running
; Registers changed: None
; ------------------------------------------
SetState:
        push    bp
        mov     bp, sp
        push    ax
        push    cx
        push    di
        push    es

        push    cs                      ; forget presses made in the old state
        pop     es
        cld
        mov     di, key_latch
        mov     cx, 64
        xor     ax, ax
        rep     stosw

        mov     ax, [bp+4]
        mov     [game_state], al
        mov     word [state_timer], 0
        mov     byte [clock_running], 0
        cmp     al, ST_PLAYING
        jne     .done
        mov     byte [clock_running], 1
.done:
        pop     es
        pop     di
        pop     cx
        pop     ax
        pop     bp
        ret


; ------------------------------------------
; NewGame
; Purpose: Starts a fresh game: score, coins and lives, then the level.
; Inputs: None
; Outputs: All game variables at their new-game values
; Registers changed: None
; ------------------------------------------
NewGame:
        mov     word [score_lo], 0
        mov     word [score_hi], 0
        mov     byte [coins], 0
        mov     byte [lives], 3
        call    ResetLevelState
        ret


; ------------------------------------------
; DrawWorld
; Purpose: Draws the level, items, enemies, Mario and the HUD.
; Inputs: Game state
; Outputs: Frame buffer holds the playing screen
; Registers changed: None
; ------------------------------------------
DrawWorld:
        call    ClearFrame
        call    DrawMap
        call    DrawMushrooms
        call    DrawEnemies
        call    DrawHero
        call    DrawHUD
        FILL     0, 192, SCREEN_W, 8, 0      ; bottom 8 pixels stay black
        ret


; ------------------------------------------
; DrawTitleScreen
; Purpose: Title screen: brick border, ground, Mario and a Goomba, name,
;          menu box with highlight, and the team line.
; Inputs: menu_sel
; Outputs: Frame buffer holds the title screen
; Registers changed: None
; ------------------------------------------
DrawTitleScreen:
        push    ax
        push    cx

        call    ClearFrame
        FILL     0, 192, SCREEN_W, 8, 0

        xor     cx, cx                  ; top and bottom brick rows
.cols:
        mov     ax, cx
        shl     ax, 4
        TILE    ax, 0, TILE_BRICK
        TILE    ax, 176, TILE_BRICK
        inc     cx
        cmp     cx, 20
        jb      .cols

        mov     cx, 1                   ; left and right brick columns
.rows:
        mov     ax, cx
        shl     ax, 4
        TILE    0, ax, TILE_BRICK
        TILE    304, ax, TILE_BRICK
        inc     cx
        cmp     cx, 11
        jb      .rows

        mov     cx, 1                   ; ground strip
.ground:
        mov     ax, cx
        shl     ax, 4
        TILE    ax, 160, TILE_GROUND
        inc     cx
        cmp     cx, 19
        jb      .ground

        SPRITE  32, 144, mario_stand, 1     ; Mario facing right
        SPRITE  272, 144, goomba_walk, 0

        CTEXT   33, s_title, 0Eh            ; name with a shadow
        CTEXT   34, s_title, 04h
        CTEXT   52, s_engine, 0Fh

        FILL     104, 84, 112, 44, 0         ; menu box
        FRAME   104, 84, 112, 44, 0Fh

        mov     ax, 0Fh                 ; yellow = selected
        cmp     byte [menu_sel], 0
        jne     .start_colour
        mov     ax, 0Eh
.start_colour:
        TEXT    128, 94, s_start, ax
        mov     ax, 0Fh
        cmp     byte [menu_sel], 1
        jne     .exit_colour
        mov     ax, 0Eh
.exit_colour:
        TEXT    128, 110, s_exit, ax

        xor     ax, ax                  ; cursor next to the selection
        mov     al, [menu_sel]
        shl     ax, 4
        add     ax, 94
        TEXT    112, ax, s_cursor, 0Eh

        CTEXT   164, s_team, 0Fh        ; team line (edit s_team in the data)

        pop     cx
        pop     ax
        ret


; ------------------------------------------
; DrawPauseBox
; Purpose: Draws the PAUSED box over the frozen game picture.
; Inputs: None
; Outputs: Box drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawPauseBox:
        FILL     88, 72, 144, 56, 0
        FRAME   88, 72, 144, 56, 0Fh
        CTEXT   84, s_paused, 0Eh
        CTEXT   106, s_resume, 0Fh
        ret


; ------------------------------------------
; DrawLifeLostScreen
; Purpose: Black screen with WORLD 1-1, Mario icon and the lives left.
; Inputs: lives
; Outputs: Frame buffer holds the life-lost screen
; Registers changed: None
; ------------------------------------------
DrawLifeLostScreen:
        push    ax

        FILL     0, 0, SCREEN_W, SCREEN_H, 0
        CTEXT   56, s_world, 0Fh
        SPRITE  112, 84, mario_stand, 1
        TEXT    144, 88, s_times, 0Fh
        xor     ax, ax
        mov     al, [lives]
        DEC     168, 88, ax, 2, 0Fh
        CTEXT   128, s_lives_left, 0Eh

        pop     ax
        ret


; ------------------------------------------
; DrawLevelDoneScreen
; Purpose: Level Complete screen: coins, time left, time bonus, final score.
; Inputs: coins, lvl_time, lvl_bonus, score
; Outputs: Frame buffer holds the level-complete screen
; Registers changed: None
; ------------------------------------------
DrawLevelDoneScreen:
        push    ax

        FILL     0, 0, SCREEN_W, SCREEN_H, 01h
        FRAME   24, 24, 272, 152, 0Eh
        CTEXT   40, s_complete, 0Eh

        TEXT    64, 72, s_coins, 0Fh
        xor     ax, ax
        mov     al, [coins]
        DEC     200, 72, ax, 2, 0Fh

        TEXT    64, 88, s_time_left, 0Fh
        DEC     200, 88, [lvl_time], 3, 0Fh
        TEXT    232, 88, s_x50, 0Fh

        TEXT    64, 104, s_bonus, 0Fh
        DEC     200, 104, [lvl_bonus], 5, 0Fh

        TEXT    64, 128, s_final, 0Eh
        call    ScoreToDecimal
        push    word 0Eh
        push    word 6
        push    word digit_buf
        push    word 128
        push    word 200
        call    DrawNumber
        add     sp, 10

        CTEXT   156, s_enter_cont, 0Ah

        pop     ax
        ret


; ------------------------------------------
; DrawGameOverScreen
; Purpose: Game Over screen with the final score, coins and time.
; Inputs: score, coins, game_clock
; Outputs: Frame buffer holds the game-over screen
; Registers changed: None
; ------------------------------------------
DrawGameOverScreen:
        push    ax

        FILL     0, 0, SCREEN_W, SCREEN_H, 0
        FRAME   32, 32, 256, 136, 04h
        CTEXT   64, s_game_over, 04h

        TEXT    72, 96, s_final, 0Fh
        call    ScoreToDecimal
        push    word 0Fh
        push    word 6
        push    word digit_buf
        push    word 96
        push    word 176
        call    DrawNumber
        add     sp, 10

        TEXT    72, 116, s_coins, 0Eh
        xor     ax, ax
        mov     al, [coins]
        DEC     128, 116, ax, 2, 0Eh
        TEXT    168, 116, s_time, 0Eh
        DEC     208, 116, [game_clock], 3, 0Eh

        CTEXT   144, s_enter_title, 0Ah

        pop     ax
        ret


; ------------------------------------------
; BeginDeath
; Purpose: Mario died: freeze the world and start the death animation
;          (a hop for enemy or clock deaths, none for a pit).
; Inputs: hero state
; Outputs: game_state = DYING
; Registers changed: None
; ------------------------------------------
BeginDeath:
        push    ax
        push    dx

        mov     word [invuln_timer], 0
        mov     byte [on_ground], 0
        mov     word [hero_vx], 0
        mov     word [hero_vy], DEATH_HOP
        call    GetHeroY
        mov     dx, ax
        call    GetHeroHeight
        add     ax, dx
        cmp     ax, LEVEL_H_PX
        jb      .hop
        mov     word [hero_vy], 0       ; pit death: just keep falling
.hop:
        SETSTATE ST_DYING

        pop     dx
        pop     ax
        ret


; ------------------------------------------
; BeginWin
; Purpose: Flag touched: add the flag points for the height of Mario's feet,
;          snap him to the pole and start the win sequence.
; Inputs: hero_x, hero_y, hero_form
; Outputs: score, hero position, game_state = WIN
; Registers changed: None
; ------------------------------------------
BeginWin:
        push    ax
        push    bx
        push    dx

        call    GetHeroY
        mov     dx, ax
        call    GetHeroHeight
        add     ax, dx
        dec     ax
        shr     ax, 4                   ; map row of Mario's feet
        cmp     ax, MAP_HEIGHT - 1
        jbe     .row_ok
        mov     ax, MAP_HEIGHT - 1
.row_ok:
        shl     ax, 1
        mov     bx, ax
        push    word [flag_points+bx]
        call    AddScore
        add     sp, 2

        mov     word [hero_x], (FLAG_COL * TILE_SIZE - 8) << 4
        mov     word [hero_vx], 0
        mov     word [hero_vy], 0
        mov     byte [on_ground], 0
        mov     word [invuln_timer], 0
        SETSTATE ST_WIN

        pop     dx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; StateTitle
; Purpose: TITLE: Up/Down move the highlight, Enter on START begins a new
;          game, Enter on EXIT or Esc leaves the program.
; Inputs: Keys, menu_sel
; Outputs: Screen drawn, state may change
; Registers changed: None
; ------------------------------------------
StateTitle:
        push    ax

        KEY     SC_UP
        je      .not_up
        mov     byte [menu_sel], 0
.not_up:
        KEY     SC_DOWN
        je      .not_down
        mov     byte [menu_sel], 1
.not_down:
        KEY     SC_ESC
        jne     .exit
        KEY     SC_ENTER
        je      .draw
        cmp     byte [menu_sel], 0
        jne     .exit
        call    NewGame
        SETSTATE ST_PLAYING
        jmp     .done
.exit:
        SETSTATE ST_EXIT
        jmp     .done
.draw:
        cmp     byte [key_state+SC_T], 0
        je      .title
        call    ShowTestScreen          ; hold T to see the colour test
        jmp     .done
.title:
        call    DrawTitleScreen
.done:
        pop     ax
        ret


; ------------------------------------------
; StatePlaying
; Purpose: PLAYING: one frame in the order P pauses,
;          Esc returns to the title, death and the flag change the state.
; Inputs: Keys, game state
; Outputs: World updated and drawn, state may change
; Registers changed: None
; ------------------------------------------
StatePlaying:
        push    ax

        KEY     SC_ESC
        jne     .to_title
        KEY     SC_P
        jne     .to_pause

        call    UpdatePhysics           ; steps 3 to 6
        call    UpdateCollision
        call    UpdateEnemies
        call    UpdateMushrooms
        call    HeroVsEnemies
        call    HeroVsMushrooms
        call    CollectMapCoins
        call    ProcessBlockHit

        cmp     byte [hero_dead], 0     ; step 7
        je      .check_flag
        call    BeginDeath
        jmp     .render
.check_flag:
        cmp     byte [level_won], 0
        je      .render
        call    BeginWin

.render:
        call    UpdateCamera            ; steps 8 and 9
        call    DrawWorld
        jmp     .done

.to_title:
        SETSTATE ST_TITLE
        jmp     .done
.to_pause:
        SETSTATE ST_PAUSED
        call    DrawWorld
        call    DrawPauseBox
.done:
        pop     ax
        ret


; ------------------------------------------
; StatePaused
; Purpose: PAUSED: everything frozen, P resumes, Esc returns to the title.
; Inputs: Keys
; Outputs: Frozen picture with the PAUSED box, state may change
; Registers changed: None
; ------------------------------------------
StatePaused:
        push    ax

        KEY     SC_P
        jne     .resume
        KEY     SC_ESC
        jne     .to_title

        call    DrawWorld
        call    DrawPauseBox
        jmp     .done
.resume:
        SETSTATE ST_PLAYING
        call    DrawWorld
        jmp     .done
.to_title:
        SETSTATE ST_TITLE
.done:
        pop     ax
        ret


; ------------------------------------------
; StateDying
; Purpose: DYING: Mario hops (unless he fell in a pit) and falls off the
;          screen with no collisions; then lives - 1 and the next screen.
; Inputs: hero_y, hero_vy, lives
; Outputs: Animation drawn, state moves to LIFE LOST or GAME OVER
; Registers changed: None
; ------------------------------------------
StateDying:
        push    ax

        mov     ax, [hero_vy]
        add     ax, DEATH_GRAVITY       ; no collisions and no speed limit
        mov     [hero_vy], ax
        add     [hero_y], ax

        call    GetHeroY
        cmp     ax, SCREEN_H
        jb      .draw                   ; still on the screen

        dec     byte [lives]
        jz      .no_lives
        SETSTATE ST_LIFE_LOST
        jmp     .done
.no_lives:
        SETSTATE ST_GAME_OVER
        jmp     .done
.draw:
        call    DrawWorld
.done:
        pop     ax
        ret


; ------------------------------------------
; StateLifeLost
; Purpose: LIFE LOST: shows the lives left for about 2 s, then restarts
;          the level (score and coins are kept).
; Inputs: state_timer
; Outputs: Screen drawn, state returns to PLAYING
; Registers changed: None
; ------------------------------------------
StateLifeLost:
        inc     word [state_timer]
        cmp     word [state_timer], LIFE_LOST_FRAMES
        jb      .draw
        call    ResetLevelState
        SETSTATE ST_PLAYING
        ret
.draw:
        call    DrawLifeLostScreen
        ret


; ------------------------------------------
; StateWin
; Purpose: WIN SEQUENCE: Mario slides down the pole, then disappears; after
;          WIN_FRAMES the time bonus (time x 50) is added.
; Inputs: state_timer, hero_y, game_clock
; Outputs: state moves to LEVEL COMPLETE, lvl_time, lvl_bonus, score
; Registers changed: None
; ------------------------------------------
StateWin:
        push    ax
        push    bx
        push    dx

        inc     word [state_timer]
        call    GetHeroY                ; slide until his feet reach the base block
        mov     dx, ax
        call    GetHeroHeight
        add     ax, dx
        cmp     ax, 9 * TILE_SIZE
        jae     .slid
        add     word [hero_y], 2 << 8
.slid:
        cmp     word [state_timer], WIN_FRAMES
        jb      .draw

        mov     ax, [game_clock]
        cmp     ax, 300
        jbe     .time_ok
        mov     ax, 300
.time_ok:
        mov     [lvl_time], ax
        mov     bx, 50
        mul     bx
        mov     [lvl_bonus], ax
        push    ax
        call    AddScore
        add     sp, 2
        SETSTATE ST_LEVEL_DONE
        jmp     .done
.draw:
        call    ClearFrame              ; Mario is hidden in the second half
        call    DrawMap
        call    DrawMushrooms
        call    DrawEnemies
        cmp     word [state_timer], WIN_FRAMES / 2
        jae     .hidden
        call    DrawHero
.hidden:
        call    DrawHUD
        FILL     0, 192, SCREEN_W, 8, 0
.done:
        pop     dx
        pop     bx
        pop     ax
        ret


; ------------------------------------------
; StateLevelDone
; Purpose: LEVEL COMPLETE: shows the totals, Enter returns to the title.
; Inputs: Keys
; Outputs: Screen drawn, state may change
; Registers changed: None
; ------------------------------------------
StateLevelDone:
        push    ax

        KEY     SC_ENTER
        jne     .to_title
        call    DrawLevelDoneScreen
        jmp     .done
.to_title:
        SETSTATE ST_TITLE
.done:
        pop     ax
        ret


; ------------------------------------------
; StateGameOver
; Purpose: GAME OVER: shows the final score, Enter returns to the title.
; Inputs: Keys
; Outputs: Screen drawn, state may change
; Registers changed: None
; ------------------------------------------
StateGameOver:
        push    ax

        KEY     SC_ENTER
        jne     .to_title
        call    DrawGameOverScreen
        jmp     .done
.to_title:
        SETSTATE ST_TITLE
.done:
        pop     ax
        ret


; ------------------------------------------
; StateExit
; Purpose: EXIT: nothing to do, GameLoop sees the state and returns.
; Inputs: None
; Outputs: None
; Registers changed: None
; ------------------------------------------
StateExit:
        ret


; ------------------------------------------
; RunState
; Purpose: Calls the handler of the current state through the jump table.
; Inputs: game_state
; Outputs: See the state handlers
; Registers changed: None
; ------------------------------------------
RunState:
        push    bx

        xor     bx, bx
        mov     bl, [game_state]
        shl     bx, 1
        call    word [state_table+bx]

        pop     bx
        ret


; ------------------------------------------
; GameLoop
; Purpose: One frame per timer tick: run the current state, wait for the
;          tick, copy the frame buffer to the screen.
;          Returns when the state machine reaches EXIT.
; Inputs: None
; Outputs: Game runs until EXIT
; Registers changed: None
; ------------------------------------------
GameLoop:
        mov     ax, [tick_counter]
        mov     [last_tick], ax

.frame:
        call    RunState
        call    WaitTick
        call    Present
        cmp     byte [game_state], ST_EXIT
        jne     .frame
        ret


; ------------------------------------------
; InstallKeyboard
; Purpose: Saves old INT 09h vector and installs Int9Handler.
; Inputs: None
; Outputs: INT 09h hooked
; Registers changed: None
; ------------------------------------------
InstallKeyboard:
        push ax
        push bx
        push dx
        push es

        mov ax, 3509h
        int 21h
        mov [old_int9_off], bx
        mov [old_int9_seg], es

        mov dx, Int9Handler
        mov ax, 2509h
        int 21h

        pop es
        pop dx
        pop bx
        pop ax
        ret


; ------------------------------------------
; RestoreKeyboard
; Purpose: Restores original INT 09h vector on exit.
; Inputs: old_int9_off, old_int9_seg
; Outputs: INT 09h restored
; Registers changed: None
; ------------------------------------------
RestoreKeyboard:
        push ax
        push dx
        push ds

        mov dx, [old_int9_off]
        mov ax, [old_int9_seg]
        mov ds, ax
        mov ax, 2509h
        int 21h

        pop ds
        pop dx
        pop ax
        ret


; ------------------------------------------
; Int9Handler
; Purpose: Hardware keyboard ISR (INT 09h) maintaining 128-byte key_state
;          table; ignores E0h prefix and strips break bit 7.
; Inputs: Port 60h scan code
; Outputs: key_state updated
; Registers changed: None
; ------------------------------------------
Int9Handler:
        push ax
        push bx

        in al, 60h
        cmp al, 0E0h
        je .e0_ignore

        mov ah, al
        and al, 7Fh
        xor bx, bx
        mov bl, al                      ; scan code without the break bit
        mov al, ah
        shr al, 7
        xor al, 1                       ; 1 = pressed, 0 = released
        cmp al, 0
        je .store
        cmp byte [cs:key_state+bx], 0
        jne .store                      ; already down: auto-repeat
        mov byte [cs:key_latch+bx], 1   ; fresh press, kept until the game reads it
.store:
        mov [cs:key_state+bx], al

.e0_ignore:
        in al, 61h                      ; acknowledge keyboard
        mov ah, al
        or al, 80h
        out 61h, al
        mov al, ah
        out 61h, al

        mov al, 20h                     ; end of interrupt
        out 20h, al

        pop bx
        pop ax
        iret


; ==========================================
; DATA - variables grouped by purpose
; ==========================================

; --- map / camera
level_original:
        times MAP_SIZE db 0
level_working:
        times MAP_SIZE db 0

camera_x        dw 0                    ; PIXELS (world position of left screen edge)
map_row         dw 0
map_col         dw 0
map_start       dw 0
map_off         dw 0

; --- frame buffer / timer / clock
frame_seg       dw 0
old_int1c_off   dw 0
old_int1c_seg   dw 0
tick_counter    dw 0
last_tick       dw 0
sec_ticks       db 0
game_clock      dw 300

; --- hero
hero_x          dw HERO_START_X << 4    ; 12.4 fixed-point world X (960 px does not fit 8.8)
hero_y          dw HERO_START_Y << 8    ; 8.8 fixed-point world Y (read unsigned)
hero_vx         dw 0                    ; 8.8 fixed-point horizontal velocity
hero_vy         dw 0                    ; 8.8 fixed-point vertical velocity
hero_flip       db 1                    ; 1 = mirror sprite (see note: art faces left)
hero_moving     db 0
on_ground       db 1
hero_form       db 0                    ; 0 = Small Mario, 1 = Super Mario
hero_hp         db 1
invuln_timer    dw 0
stomp_chain     db 0
stomped_now     db 0
hero_dead       db 0
level_won       db 0
space_was_down  db 0
prev_feet_y     dw 0
hit_block_col   db 0
hit_block_row   db 0
hit_block_code  db 0
anim_cnt        db 0

; --- score / coins / lives
score_lo        dw 0
score_hi        dw 0
coins           db 0
lives           db 3

; --- enemies
enemy_table:
        times ENEMY_COUNT * ENEMY_SIZE db 0
enemy_table_end:

enemy_init:                             ; type, world X, Y (pixels)
        dw ET_GOOMBA, 288, 144
        dw ET_GOOMBA, 384, 144
        dw ET_KOOPA,  448, 144
        dw ET_GOOMBA, 544, 144
        dw ET_KOOPA,  720, 144
        dw ET_GOOMBA, 800, 144

stomp_points    dw 100, 200, 400, 500, 800, 1000, 2000, 4000, 5000, 8000

; --- mushrooms and coin scan
mush_table:
        times MUSH_COUNT * MUSH_SIZE db 0
mush_table_end:
scan_col0       dw 0
scan_col1       dw 0
scan_row1       dw 0

; --- keys
old_int9_off    dw 0
old_int9_seg    dw 0
key_state       times 128 db 0

; Tile pictures: 16 x 16 bytes for each tile code 0 to 12 (0 = see-through)
tile_gfx:
; sky
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
; ground
        db 0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah,0Ah
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h
        db 0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh
        db 0BAh,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h
        db 0BAh,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h
        db 0BAh,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h
        db 0BAh,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h
        db 06h,06h,06h,06h,06h,06h,06h,06h,0BAh,06h,06h,06h,06h,06h,06h,06h
        db 06h,06h,06h,06h,06h,06h,06h,06h,0BAh,06h,06h,06h,06h,06h,06h,06h
        db 06h,06h,06h,06h,06h,06h,06h,06h,0BAh,06h,06h,06h,06h,06h,06h,06h
        db 0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh
        db 06h,06h,06h,06h,06h,06h,06h,06h,0BAh,06h,06h,06h,06h,06h,06h,06h
        db 06h,06h,06h,06h,06h,06h,06h,06h,0BAh,06h,06h,06h,06h,06h,06h,06h
        db 06h,06h,06h,06h,06h,06h,06h,06h,0BAh,06h,06h,06h,06h,06h,06h,06h
        db 06h,06h,06h,06h,06h,06h,06h,06h,0BAh,06h,06h,06h,06h,06h,06h,06h
; brick
        db 2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h
        db 06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 2Ah,2Ah,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,2Ah,2Ah,2Ah
        db 06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h
        db 06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h
        db 06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 2Ah,2Ah,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,2Ah,2Ah,2Ah
        db 06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h
        db 06h,06h,06h,10h,06h,06h,06h,06h,06h,06h,06h,10h,06h,06h,06h,06h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
; coin_block
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
; mushroom_block
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,0Fh,0Fh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,2Ah,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,2Ah,10h
        db 10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
; empty_block
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,06h,10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h,06h,10h
        db 10h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
; pipe_top_left
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,02h,02h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
; pipe_top_right
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
; pipe_left
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
        db 00h,00h,10h,02h,02h,0Ah,0Ah,0Ah,0Ah,0Ah,02h,02h,02h,02h,02h,02h
; pipe_right
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
        db 02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,10h,00h,00h
; stair
        db 2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,0BAh,0BAh,0BAh,10h
        db 2Ah,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,10h
        db 2Ah,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,10h
        db 2Ah,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,0BAh,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
; coin
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,2Ah,2Ah,2Ah,2Ah,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,2Ah,2Ah,0Eh,0Eh,2Ah,2Ah,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,2Ah,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h,00h
        db 00h,00h,00h,00h,2Ah,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h,00h
        db 00h,00h,00h,2Ah,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h
        db 00h,00h,00h,2Ah,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h
        db 00h,00h,00h,2Ah,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h
        db 00h,00h,00h,2Ah,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h
        db 00h,00h,00h,2Ah,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h
        db 00h,00h,00h,2Ah,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h
        db 00h,00h,00h,00h,2Ah,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h,00h
        db 00h,00h,00h,00h,2Ah,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,2Ah,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,2Ah,2Ah,0Eh,0Eh,2Ah,2Ah,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,2Ah,2Ah,2Ah,2Ah,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
; flag_pole
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,0Fh,07h,00h,00h,00h,00h,00h,00h,00h

; sprite drawing work variables
sprite_x          dw 0
sprite_y          dw 0
sprite_addr       dw 0
sprite_flags      db 0
sprite_height     db 16
sprite_row        db 0
sprite_col        db 0
sprite_screen_x   dw 0
sprite_screen_y   dw 0
sprite_dest       dw 0
sprite_pixel      db 0

; --- HUD digits, font, strings
digit_buf       times 6 db '0'

; 8x8 font: glyph 0..9 = digits, 10 = ':', 11 = blank, 12..37 = 'A'..'Z', 38 = heart, 39 '-', 40 '>', 41 '+', 42 ','
font_8x8:
        db 3Ch,66h,6Eh,76h,66h,66h,3Ch,00h
        db 18h,38h,18h,18h,18h,18h,7Eh,00h
        db 3Ch,66h,06h,0Ch,18h,30h,7Eh,00h
        db 3Ch,66h,06h,1Ch,06h,66h,3Ch,00h
        db 0Ch,1Ch,3Ch,6Ch,7Eh,0Ch,0Ch,00h
        db 7Eh,60h,7Ch,06h,06h,66h,3Ch,00h
        db 1Ch,30h,60h,7Ch,66h,66h,3Ch,00h
        db 7Eh,06h,0Ch,18h,30h,30h,30h,00h
        db 3Ch,66h,66h,3Ch,66h,66h,3Ch,00h
        db 3Ch,66h,66h,3Eh,06h,0Ch,38h,00h
        db 00h,18h,18h,00h,18h,18h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h
        db 18h,3Ch,66h,66h,7Eh,66h,66h,00h
        db 7Ch,66h,66h,7Ch,66h,66h,7Ch,00h
        db 3Ch,66h,60h,60h,60h,66h,3Ch,00h
        db 78h,6Ch,66h,66h,66h,6Ch,78h,00h
        db 7Eh,60h,60h,7Ch,60h,60h,7Eh,00h
        db 7Eh,60h,60h,7Ch,60h,60h,60h,00h
        db 3Ch,66h,60h,6Eh,66h,66h,3Ch,00h
        db 66h,66h,66h,7Eh,66h,66h,66h,00h
        db 3Ch,18h,18h,18h,18h,18h,3Ch,00h
        db 1Eh,0Ch,0Ch,0Ch,0Ch,6Ch,38h,00h
        db 66h,6Ch,78h,70h,78h,6Ch,66h,00h
        db 60h,60h,60h,60h,60h,60h,7Eh,00h
        db 63h,77h,7Fh,6Bh,63h,63h,63h,00h
        db 66h,76h,7Eh,7Eh,6Eh,66h,66h,00h
        db 3Ch,66h,66h,66h,66h,66h,3Ch,00h
        db 7Ch,66h,66h,7Ch,60h,60h,60h,00h
        db 3Ch,66h,66h,66h,6Eh,3Ch,0Eh,00h
        db 7Ch,66h,66h,7Ch,78h,6Ch,66h,00h
        db 3Ch,66h,60h,3Ch,06h,66h,3Ch,00h
        db 7Eh,18h,18h,18h,18h,18h,18h,00h
        db 66h,66h,66h,66h,66h,66h,3Ch,00h
        db 66h,66h,66h,66h,66h,3Ch,18h,00h
        db 63h,63h,63h,6Bh,7Fh,77h,63h,00h
        db 66h,66h,3Ch,18h,3Ch,66h,66h,00h
        db 66h,66h,66h,3Ch,18h,18h,18h,00h
        db 7Eh,06h,0Ch,18h,30h,60h,7Eh,00h
        db 66h,0FFh,0FFh,0FFh,7Eh,3Ch,18h,00h
        db 00h,00h,00h,7Eh,00h,00h,00h,00h      ; 39 '-'
        db 60h,30h,18h,0Ch,18h,30h,60h,00h      ; 40 '>'
        db 00h,18h,18h,7Eh,18h,18h,00h,00h      ; 41 '+'
        db 00h,00h,00h,00h,00h,18h,18h,30h      ; 42 ','

; --- game states and screens
game_state      db ST_TITLE
menu_sel        db 0                    ; 0 = START GAME, 1 = EXIT
clock_running   db 0                    ; the timer handler only counts when 1
state_timer     dw 0
lvl_time        dw 0
lvl_bonus       dw 0
key_latch       times 128 db 0         ; set by the keyboard handler on a fresh press

state_table     dw StateTitle, StatePlaying, StatePaused, StateDying
                dw StateLifeLost, StateWin, StateLevelDone, StateGameOver
                dw StateExit

; flag points by map row of Mario's feet (rows 0 to 11)
flag_points     dw 5000, 5000, 5000, 5000, 2000, 800, 400, 400, 100, 100, 100, 100

s_title         db 'SUPER MARIO', 0
s_engine        db 'E N G I N E', 0
s_start         db 'START GAME', 0
s_exit          db 'EXIT', 0
s_cursor        db '>', 0
s_team          db 'MADE BY: HAMZA, FAROOQ, DANIYAL', 0
s_score         db 'SCORE', 0
s_lives         db 'LIVES', 0
s_paused        db 'P A U S E D', 0
s_resume        db 'PRESS P TO RESUME', 0
s_world         db 'WORLD 1-1', 0
s_times         db 'X', 0
s_lives_left    db 'LIVES LEFT', 0
s_complete      db 'LEVEL COMPLETE', 0
s_coins         db 'COINS', 0
s_time_left     db 'TIME LEFT', 0
s_x50           db 'X 50', 0
s_bonus         db 'TIME BONUS', 0
s_final         db 'FINAL SCORE', 0
s_time          db 'TIME', 0
s_game_over     db 'G A M E   O V E R', 0
s_enter_cont    db 'PRESS ENTER TO CONTINUE', 0
s_enter_title   db 'PRESS ENTER FOR THE TITLE', 0

; ==========================================
; SPRITE DATA
; ==========================================

mario_stand:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,10h,10h,10h,10h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,03h,0Bh,0Bh,03h,03h,03h,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,03h,0Bh,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,0Eh,0Eh,03h,03h,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,10h,42h,42h,42h,42h,42h,06h,06h,06h,10h,00h,00h,00h
        db 00h,00h,00h,42h,10h,42h,42h,42h,42h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,42h,42h,42h,42h,42h,42h,06h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,42h,42h,42h,42h,42h,10h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h
        db 00h,00h,00h,42h,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,42h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,06h,06h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,10h,10h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,10h,10h,10h,10h,00h,00h,10h,10h,10h,10h,00h,00h,00h
mario_run:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,10h,10h,10h,10h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,03h,0Bh,0Bh,03h,03h,03h,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,03h,0Bh,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,0Eh,0Eh,03h,03h,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,10h,42h,42h,42h,42h,42h,06h,06h,06h,10h,00h,00h,00h
        db 00h,00h,00h,42h,10h,42h,42h,42h,42h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,42h,42h,42h,42h,42h,42h,06h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,42h,42h,42h,42h,42h,10h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,42h,10h,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,10h,42h,00h,00h,00h
        db 00h,00h,00h,00h,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,06h,06h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,08h,08h,08h,10h,00h,00h,00h,00h,10h,08h,08h,08h,00h,00h
        db 00h,00h,10h,10h,00h,00h,00h,00h,00h,00h,00h,00h,10h,10h,10h,00h
mario_jump:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,10h,10h,10h,10h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,03h,0Bh,0Bh,03h,03h,03h,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,03h,0Bh,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,0Eh,0Eh,03h,03h,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,10h,42h,42h,42h,42h,42h,06h,06h,06h,10h,00h,00h,00h
        db 00h,00h,00h,42h,10h,42h,42h,42h,42h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,42h,42h,42h,42h,42h,42h,06h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,42h,42h,42h,42h,42h,10h,00h,00h,00h,00h,00h,00h
        db 00h,00h,42h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,10h,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,42h,00h,00h
        db 00h,00h,00h,00h,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h
        db 00h,00h,00h,08h,06h,06h,06h,06h,06h,06h,06h,08h,00h,00h,00h,00h
        db 00h,00h,10h,10h,08h,00h,00h,00h,00h,00h,08h,08h,10h,10h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
goomba_walk:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,10h,00h,00h,10h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,0Dh,10h,00h,10h,0Dh,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,0Dh,0Dh,0Dh,10h,0Dh,0Dh,0Dh,10h,00h,00h,00h
        db 00h,00h,00h,10h,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,10h,00h,00h
        db 00h,00h,10h,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,10h,00h
        db 00h,00h,10h,0Fh,0Fh,10h,0Dh,0Dh,10h,0Fh,0Fh,0Dh,0Dh,0Dh,10h,00h
        db 00h,00h,10h,0Fh,10h,10h,0Dh,0Dh,10h,10h,0Fh,0Dh,0Dh,0Dh,10h,00h
        db 00h,10h,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,10h
        db 00h,10h,0Dh,10h,0Fh,10h,0Fh,10h,0Fh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,10h
        db 00h,10h,05h,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,05h,10h
        db 00h,00h,10h,05h,05h,05h,05h,05h,05h,05h,05h,05h,05h,10h,00h,00h
        db 00h,00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h,00h
        db 00h,00h,10h,0Eh,0Eh,10h,00h,00h,00h,00h,10h,0Eh,0Eh,10h,00h,00h
        db 00h,00h,10h,10h,10h,10h,00h,00h,00h,00h,10h,10h,10h,10h,00h,00h
goomba_flat:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h,00h
        db 00h,10h,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,0Dh,10h,00h
        db 10h,0Dh,0Fh,0Fh,10h,0Dh,0Dh,0Dh,0Dh,10h,0Fh,0Fh,0Dh,0Dh,0Dh,10h
        db 10h,05h,05h,05h,05h,05h,05h,05h,05h,05h,05h,05h,05h,05h,05h,10h
        db 00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h
koopa_walk:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,10h,10h,10h,10h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,10h,0Ah,0Ah,0Ah,0Ah,10h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,10h,0Fh,10h,0Ah,0Ah,10h,00h,00h,10h,10h,10h,10h,00h,00h,00h
        db 00h,10h,10h,10h,0Ah,0Ah,10h,00h,10h,0Bh,03h,0Bh,03h,10h,00h,00h
        db 00h,10h,0Ah,0Ah,0Ah,0Ah,10h,10h,03h,03h,10h,10h,03h,03h,10h,00h
        db 00h,00h,10h,0Ah,0Ah,0Ah,10h,03h,0Bh,03h,03h,03h,0Bh,03h,03h,10h
        db 00h,00h,00h,10h,0Ah,0Ah,10h,10h,03h,10h,10h,10h,03h,10h,10h,00h
        db 00h,00h,00h,10h,0Ah,0Ah,10h,03h,0Bh,03h,03h,03h,0Bh,03h,03h,10h
        db 00h,00h,00h,10h,0Ah,0Ah,10h,03h,03h,10h,10h,10h,03h,03h,10h,00h
        db 00h,00h,00h,10h,0Ah,0Ah,10h,10h,03h,03h,03h,03h,03h,10h,10h,00h
        db 00h,00h,00h,00h,10h,0Fh,0Fh,0Fh,10h,10h,10h,10h,10h,00h,00h,00h
        db 00h,00h,00h,00h,10h,0Ah,0Ah,10h,00h,00h,10h,0Ah,10h,00h,00h,00h
        db 00h,00h,00h,10h,0Eh,0Eh,0Eh,10h,00h,00h,10h,0Eh,0Eh,10h,00h,00h
        db 00h,00h,00h,10h,10h,10h,10h,10h,00h,00h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
shell_sprite:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,10h,10h,10h,10h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,10h,10h,0Bh,03h,03h,0Bh,03h,03h,10h,10h,00h,00h,00h
        db 00h,00h,10h,03h,0Bh,03h,03h,10h,10h,03h,03h,0Bh,03h,10h,00h,00h
        db 00h,10h,03h,03h,03h,10h,10h,0Bh,03h,10h,10h,03h,03h,03h,10h,00h
        db 00h,10h,03h,10h,10h,03h,03h,0Bh,03h,03h,03h,10h,10h,03h,10h,00h
        db 10h,03h,03h,03h,03h,03h,03h,10h,10h,03h,03h,03h,03h,03h,03h,10h
        db 10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h
        db 10h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,10h
        db 00h,10h,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,0Fh,10h,00h
        db 00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
mushroom_sprite:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,04h,04h,04h,04h,04h,04h,04h,04h,04h,04h,00h,00h,00h
        db 00h,00h,04h,04h,04h,04h,0Fh,0Fh,04h,04h,04h,04h,04h,04h,00h,00h
        db 00h,00h,04h,04h,04h,04h,0Fh,0Fh,04h,04h,04h,04h,04h,04h,00h,00h
        db 00h,00h,04h,04h,04h,04h,04h,04h,04h,04h,04h,04h,04h,04h,00h,00h
        db 00h,00h,00h,04h,04h,04h,04h,04h,04h,04h,04h,04h,04h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,0Eh,0Eh,00h,00h,00h,00h,0Eh,0Eh,00h,00h,00h,00h
        db 00h,00h,00h,00h,0Eh,0Eh,00h,00h,00h,00h,0Eh,0Eh,00h,00h,00h,00h
        db 00h,00h,00h,00h,0Eh,0Eh,00h,00h,00h,00h,0Eh,0Eh,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
coin_sprite:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h
        db 00h,00h,00h,0Eh,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
        db 00h,00h,00h,0Eh,0Eh,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
        db 00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
        db 00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
        db 00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
        db 00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h
        db 00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
super_stand:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,10h,10h,10h,10h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,03h,0Bh,0Bh,03h,03h,03h,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,03h,0Bh,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,0Eh,0Eh,03h,03h,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,10h,42h,42h,42h,42h,42h,06h,06h,06h,10h,00h,00h,00h
        db 00h,00h,00h,42h,10h,42h,42h,42h,42h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,42h,42h,42h,42h,42h,42h,06h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,42h,42h,42h,42h,42h,10h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,0Eh,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 00h,00h,42h,42h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,42h,42h,00h,00h
        db 00h,00h,42h,42h,00h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,00h,42h,42h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,0Eh,0Eh,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,06h,06h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,08h,08h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,08h,08h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,10h,10h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,00h,00h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,00h,00h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,00h,00h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,00h,00h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,00h,00h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,10h,06h,06h,06h,00h,00h,06h,06h,06h,10h,00h,00h,00h
        db 00h,00h,10h,06h,06h,06h,10h,00h,00h,10h,06h,06h,06h,10h,00h,00h
        db 00h,00h,10h,10h,10h,10h,10h,00h,00h,10h,10h,10h,10h,10h,00h,00h
super_run:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,10h,10h,10h,10h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,03h,0Bh,0Bh,03h,03h,03h,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,03h,0Bh,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,0Eh,0Eh,03h,03h,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,10h,42h,42h,42h,42h,42h,06h,06h,06h,10h,00h,00h,00h
        db 00h,00h,00h,42h,10h,42h,42h,42h,42h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,42h,42h,42h,42h,42h,42h,06h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,42h,42h,42h,42h,42h,10h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,0Eh,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 00h,00h,42h,42h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,42h,42h,00h,00h
        db 00h,00h,42h,42h,00h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,00h,42h,42h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,0Eh,0Eh,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,06h,06h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,08h,08h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,08h,08h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,08h,08h,08h,08h,10h,10h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,08h,08h,08h,00h,00h,00h,00h,08h,08h,08h,00h,00h,00h
        db 00h,00h,08h,08h,08h,00h,00h,00h,00h,00h,08h,08h,08h,00h,00h,00h
        db 00h,00h,08h,08h,08h,00h,00h,00h,00h,00h,00h,08h,08h,08h,00h,00h
        db 00h,08h,08h,08h,00h,00h,00h,00h,00h,00h,00h,08h,08h,08h,00h,00h
        db 00h,08h,08h,08h,00h,00h,00h,00h,00h,00h,00h,00h,08h,08h,08h,00h
        db 10h,06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,06h,06h,06h,10h
        db 06h,06h,06h,10h,00h,00h,00h,00h,00h,00h,00h,00h,10h,06h,06h,06h
        db 10h,10h,10h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,10h,10h,10h
super_jump:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,10h,10h,10h,10h,10h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,03h,0Bh,0Bh,03h,03h,03h,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,03h,0Bh,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,0Eh,0Eh,03h,03h,03h,03h,03h,03h,03h,03h,10h,00h,00h,00h
        db 00h,00h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,10h,00h,00h
        db 00h,00h,00h,10h,42h,42h,42h,42h,42h,06h,06h,06h,10h,00h,00h,00h
        db 00h,00h,00h,42h,10h,42h,42h,42h,42h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,42h,42h,42h,42h,42h,42h,06h,10h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,42h,42h,42h,42h,42h,10h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,0Eh,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,0Eh,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h
        db 00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h
        db 00h,00h,42h,42h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,42h,42h,00h,00h
        db 00h,00h,42h,42h,00h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,00h,42h,42h,00h,00h
        db 00h,00h,00h,00h,10h,2Ah,2Ah,2Ah,2Ah,2Ah,2Ah,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,0Eh,0Eh,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,10h,06h,06h,06h,06h,06h,06h,10h,00h,00h,00h,00h
        db 00h,00h,00h,00h,08h,08h,08h,08h,08h,08h,08h,08h,00h,00h,00h,00h
        db 00h,00h,00h,08h,08h,08h,08h,08h,08h,08h,08h,08h,08h,00h,00h,00h
        db 00h,00h,08h,08h,08h,08h,00h,00h,00h,00h,08h,08h,08h,08h,00h,00h
        db 00h,08h,08h,08h,08h,00h,00h,00h,00h,00h,00h,08h,08h,08h,08h,00h
        db 00h,08h,08h,08h,00h,00h,00h,00h,00h,00h,00h,00h,08h,08h,08h,00h
        db 10h,06h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,06h,06h,06h,10h
        db 10h,06h,06h,10h,00h,00h,00h,00h,00h,00h,00h,00h,10h,06h,06h,10h
        db 00h,10h,10h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,10h,10h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h