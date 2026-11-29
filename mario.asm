; =====================================================================
; MARIO.COM - Modules 1 to 10
; Build:  nasm -f bin mario.asm -o MARIO.COM
; Keys:   Left/Right move, Left Shift runs, Space jumps, ESC quits
; =====================================================================
[BITS 16]
[ORG 100h]

; ---------------------------------------------------------------------
; CONSTANTS (Module 1 & Appendix A)
; ---------------------------------------------------------------------
SCREEN_W        equ     320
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

; Tile codes (Appendix A.2)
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

; Scan codes (Appendix A.3)
SC_ESC          equ     01h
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

; 8.8 Fixed-Point Physics Constants (Appendix A.5)
FP_WALK_ACCEL   equ     0020h           ; 0.125 px/frame
FP_FRICTION     equ     0010h           ; 0.0625 px/frame
FP_MAX_WALK     equ     0180h           ; 1.5 px/frame
FP_MAX_RUN      equ     0280h           ; 2.5 px/frame
FP_GRAVITY      equ     0040h           ; 0.25 px/frame
FP_JUMP_START   equ     0FA80h          ; -5.5 px/frame
FP_JUMP_CUTOFF  equ     0FE00h          ; -2.0 px/frame
FP_MAX_FALL     equ     0400h           ; 4.0 px/frame
FP_STOMP_BOUNCE equ     0FD00h          ; -3.0 px/frame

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

        ; Module 2 test screen (drawn straight to video memory)
        call    ShowTestScreen
        xor     ah, ah
        int     16h

        ; Level + game state
        call    InitMap
        call    ResetLevelState

        ; Module 4 sprite demo, now drawn through the frame buffer
        call    ClearFrame
        call    DrawMap
        call    DrawSpriteDemo
        call    Present
        xor     ah, ah
        int     16h

        ; Install hardware keyboard and timer handlers (Modules 7 & 8)
        call    InstallKeyboard
        call    InstallTimer
        call    GameLoop
        call    RestoreTimer
        call    RestoreKeyboard

        mov     ax, 0003h
        int     10h
        mov     ax, 4C00h
        int     21h


; =====================================================================
; MODULE 2 - TEST SCREEN
; =====================================================================
ShowTestScreen:
        ; Sky
        mov     ax, VIDEO_SEG
        mov     es, ax
        xor     di, di
        mov     cx, 64000
        mov     al, 09h
        rep     stosb

        ; Ground
        mov     di, 176 * 320
        mov     cx, 320 * 24
        mov     al, 06h
        rep     stosb

        ; Green line on ground
        mov     di, 176 * 320
        mov     cx, 320 * 2
        mov     al, 02h
        rep     stosb

        ; 8 colour swatches
        mov     bx, 16
        mov     dx, 60

.swatch_loop:
        cmp     bx, 272
        jge     .draw_cross

        mov     bp, 40
        mov     si, dx

.swatch_row:
        mov     ax, si
        mov     cx, 320
        mul     cx
        add     ax, bx
        mov     di, ax

        push    cx
        mov     cx, 32
        mov     al, 04h

        cmp     bx, 16
        je      .do_draw
        cmp     bx, 48
        jne     .c2
        mov     al, 02h
        jmp     .do_draw
.c2:    cmp     bx, 80
        jne     .c3
        mov     al, 04h
        jmp     .do_draw
.c3:    cmp     bx, 112
        jne     .c4
        mov     al, 0Eh
        jmp     .do_draw
.c4:    cmp     bx, 144
        jne     .c5
        mov     al, 06h
        jmp     .do_draw
.c5:    cmp     bx, 176
        jne     .c6
        mov     al, 0Eh
        jmp     .do_draw
.c6:    cmp     bx, 208
        jne     .c7
        mov     al, 0Fh
        jmp     .do_draw
.c7:    mov     al, 0Eh

.do_draw:
        rep     stosb
        pop     cx

        inc     si
        dec     bp
        jnz     .swatch_row

        add     bx, 32
        jmp     .swatch_loop

.draw_cross:
        mov     di, (130 * 320) + 150
        mov     cx, 21
        mov     al, 04h
        rep     stosb

        mov     di, (120 * 320) + 160
        mov     cx, 21
        mov     al, 04h
.v_line:
        stosb
        add     di, 319
        dec     cx
        jnz     .v_line

        mov     ax, cs
        mov     es, ax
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
        mov byte [level_original+287], 11
        mov byte [level_original+350], 11

        ; Four ascending stair steps
        mov byte [level_original+594], 10

        mov byte [level_original+535], 10
        mov byte [level_original+595], 10

        mov byte [level_original+476], 10
        mov byte [level_original+536], 10
        mov byte [level_original+596], 10

        mov byte [level_original+417], 10
        mov byte [level_original+477], 10
        mov byte [level_original+537], 10
        mov byte [level_original+597], 10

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

        ; Mario position in 8.8 fixed-point (whole pixels << 8)
        mov     ax, HERO_START_X
        shl     ax, 8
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

        xor bx, bx
        mov bl, [bp+8]
        mov al, [tile_colors+bx]

        mov bx, TILE_SIZE
.tile_row_loop:
        mov cx, dx
        rep stosb
        add di, SCREEN_W
        sub di, dx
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
; DrawSpriteDemo
; Purpose: Draws all Module 4 sprites in one row for visual verification.
; Inputs: None
; Outputs: Sprites drawn into frame_seg
; Registers changed: None
; ------------------------------------------
DrawSpriteDemo:
        push word 0
        push word mario_stand
        push word 24
        push word 8
        call DrawSprite
        add sp, 8

        push word 1
        push word mario_run
        push word 24
        push word 32
        call DrawSprite
        add sp, 8

        push word 0
        push word mario_jump
        push word 24
        push word 56
        call DrawSprite
        add sp, 8

        push word 0
        push word goomba_walk
        push word 24
        push word 80
        call DrawSprite
        add sp, 8

        push word 0
        push word goomba_flat
        push word 24
        push word 104
        call DrawSprite
        add sp, 8

        push word 1
        push word koopa_walk
        push word 24
        push word 128
        call DrawSprite
        add sp, 8

        push word 0
        push word shell_sprite
        push word 24
        push word 152
        call DrawSprite
        add sp, 8

        push word 0
        push word mushroom_sprite
        push word 24
        push word 176
        call DrawSprite
        add sp, 8

        push word 2
        push word coin_sprite
        push word 24
        push word 200
        call DrawSprite
        add sp, 8

        push word 4
        push word super_stand
        push word 24
        push word 224
        call DrawSprite
        add sp, 8

        push word 5
        push word super_run
        push word 24
        push word 248
        call DrawSprite
        add sp, 8

        push word 4
        push word super_jump
        push word 24
        push word 272
        call DrawSprite
        add sp, 8

        ret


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
; Inputs: hero_x (8.8), camera_x
; Outputs: camera_x updated
; Registers changed: None
; ------------------------------------------
UpdateCamera:
        push ax

        mov ax, [hero_x]
        sar ax, 8                       ; whole-pixel world X
        sub ax, [camera_x]              ; screen_x
        cmp ax, CAM_FOLLOW_X
        jbe .done                       ; not past 160 yet

        mov ax, [hero_x]
        sar ax, 8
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
; DrawEntities
; Purpose: Draws sample world entities to verify scrolling and culling.
; Inputs: None
; Outputs: Demo entities drawn into frame buffer
; Registers changed: None
; ------------------------------------------
DrawEntities:
        push word 0
        push word goomba_walk
        push word 144
        push word 400
        call DrawWorldSprite
        add sp, 8

        push word 1
        push word koopa_walk
        push word 144
        push word 560
        call DrawWorldSprite
        add sp, 8

        push word 0
        push word mushroom_sprite
        push word 144
        push word 700
        call DrawWorldSprite
        add sp, 8

        push word 0
        push word coin_sprite
        push word 100
        push word 600
        call DrawWorldSprite
        add sp, 8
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
        push cx

        ; Blink on alternate frames while invulnerable (Section 5.7)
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
        sar bx, 8                       ; whole-pixel Y
        mov dx, [hero_x]
        sar dx, 8                       ; whole-pixel X

        push cx
        push ax
        push bx
        push dx
        call DrawWorldSprite
        add sp, 8

.done:
        pop cx
        pop bx
        pop ax
        ret


; =====================================================================
; MODULE 8 - TIMER INTERRUPT AND GAME CLOCK
; =====================================================================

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
; Purpose: Increments tick_counter on every timer tick (~18.2 Hz),
;          decrements game_clock once per second, and chains to old ISR.
; Inputs: Hardware timer interrupt
; Outputs: tick_counter and game_clock updated
; Registers changed: None
; ------------------------------------------
Int1ChHandler:
        push    ax

        inc     word [cs:tick_counter]

        ; Count 18 ticks (~1 second) to decrement 300s clock (Section 5.10)
        cmp     word [cs:game_clock], 0
        je      .chain
        inc     byte [cs:sec_ticks]
        cmp     byte [cs:sec_ticks], 18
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
; UpdatePhysics
; Purpose: Updates Mario's 8.8 horizontal and vertical velocities
;          (walk, run, friction, braking, ground-only jump, variable
;          jump cut-off, gravity, max fall speed) per Section 5.2.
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
        mov     al, [key_state+SC_SPACE]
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
        mov     al, [key_state+SC_SPACE]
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

        ; Record previous frame's foot Y for stomp check (Section 5.6)
        call    GetHeroHeight
        mov     bx, [hero_y]
        sar     bx, 8
        add     bx, ax
        dec     bx
        mov     [prev_feet_y], bx

        ; =============================================================
        ; STEP 1: HORIZONTAL AXIS MOVEMENT & TILE COLLISION
        ; =============================================================
        mov     ax, [hero_x]
        add     ax, [hero_vx]
        mov     [hero_x], ax

        sar     ax, 8
        cmp     ax, [camera_x]
        jge     .check_level_right
        mov     ax, [camera_x]
        shl     ax, 8
        mov     [hero_x], ax
        mov     word [hero_vx], 0
        jmp     .horiz_finished

.check_level_right:
        cmp     ax, LEVEL_W_PX - TILE_SIZE
        jle     .check_horizontal_tiles
        mov     ax, LEVEL_W_PX - TILE_SIZE
        shl     ax, 8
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
        sar     cx, 8
        add     cx, 13

        mov     dx, [hero_y]
        sar     dx, 8
        add     dx, 2
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_right_wall

        call    GetHeroHeight
        mov     dx, [hero_y]
        sar     dx, 8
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
        shl     ax, 8
        mov     [hero_x], ax
        mov     word [hero_vx], 0
        jmp     .horiz_finished

.moving_left:
        mov     cx, [hero_x]
        sar     cx, 8
        add     cx, 2

        mov     dx, [hero_y]
        sar     dx, 8
        add     dx, 2
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .snap_left_wall

        call    GetHeroHeight
        mov     dx, [hero_y]
        sar     dx, 8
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
        shl     ax, 8
        mov     [hero_x], ax
        mov     word [hero_vx], 0

.horiz_finished:
        ; =============================================================
        ; STEP 2: VERTICAL AXIS MOVEMENT & TILE COLLISION
        ; =============================================================
        mov     ax, [hero_y]
        add     ax, [hero_vy]
        mov     [hero_y], ax

        ; Pit death check using feet Y >= LEVEL_H_PX (192)
        call    GetHeroHeight
        mov     dx, [hero_y]
        sar     dx, 8
        add     dx, ax
        cmp     dx, LEVEL_H_PX
        jge     near .pit_death

        cmp     word [hero_vy], 0
        jl      .rising_head_check

        ; Falling or standing: test left and right feet below Mario
        mov     byte [on_ground], 0
        call    GetHeroHeight
        mov     dx, [hero_y]
        sar     dx, 8
        add     dx, ax

        mov     cx, [hero_x]
        sar     cx, 8
        add     cx, 3
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .landed_on_tile

        mov     cx, [hero_x]
        sar     cx, 8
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
        sar     dx, 8

        mov     cx, [hero_x]
        sar     cx, 8
        add     cx, 3
        push    dx
        push    cx
        call    GetTile
        add     sp, 4
        call    IsSolidTile
        jc      .hit_ceiling

        mov     cx, [hero_x]
        sar     cx, 8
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
        sar     cx, 8
        add     cx, 8

        call    GetHeroHeight
        shr     ax, 1
        mov     dx, [hero_y]
        sar     dx, 8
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
;          or gets hurt (Section 5.6).
; Inputs: [BP+4]=enemy_x, [BP+6]=enemy_y, [BP+8]=enemy_h
; Outputs: AL = 1 if stomp (Mario bounces, stomp_chain++), AL = 0 if hurt
; Registers changed: AL
; ------------------------------------------
CheckStompOrHurt:
        push    bp
        mov     bp, sp
        push    bx

        cmp     word [hero_vy], 0
        jle     .hurt

        mov     ax, [bp+6]
        mov     bx, [bp+8]
        shr     bx, 1
        add     ax, bx                  ; upper half threshold
        cmp     [prev_feet_y], ax
        jg      .hurt

        mov     word [hero_vy], FP_STOMP_BOUNCE
        mov     byte [on_ground], 0
        inc     byte [stomp_chain]
        mov     al, 1
        jmp     .done

.hurt:
        xor     al, al

.done:
        pop     bx
        pop     bp
        ret


; ------------------------------------------
; GameLoop
; Purpose: Runs one frame per timer tick until ESC is pressed.
; Inputs: None
; Outputs: Frame updated on screen
; Registers changed: None
; ------------------------------------------
GameLoop:
        mov     ax, [tick_counter]
        mov     [last_tick], ax

.frame:
        call    UpdatePhysics
        call    UpdateCollision
        cmp     byte [hero_dead], 0
        je      .alive
        call    ResetLevelState
.alive:
        call    UpdateCamera
        call    ClearFrame
        call    DrawMap
        call    DrawEntities
        call    DrawHero
        call    WaitTick
        call    Present
        cmp     byte [key_state+SC_ESC], 0
        je      .frame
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

; --- frame buffer / timer / clock (Module 8)
frame_seg       dw 0
old_int1c_off   dw 0
old_int1c_seg   dw 0
tick_counter    dw 0
last_tick       dw 0
sec_ticks       db 0
game_clock      dw 300

; --- hero (Modules 9 & 10)
hero_x          dw HERO_START_X << 8    ; 8.8 fixed-point world X
hero_y          dw HERO_START_Y << 8    ; 8.8 fixed-point world Y
hero_vx         dw 0                    ; 8.8 fixed-point horizontal velocity
hero_vy         dw 0                    ; 8.8 fixed-point vertical velocity
hero_flip       db 1                    ; 1 = mirror sprite (see note: art faces left)
hero_moving     db 0
on_ground       db 1
hero_form       db 0                    ; 0 = Small Mario, 1 = Super Mario
hero_hp         db 1
invuln_timer    dw 0
stomp_chain     db 0
hero_dead       db 0
level_won       db 0
space_was_down  db 0
prev_feet_y     dw 0
hit_block_col   db 0
hit_block_row   db 0
hit_block_code  db 0
anim_cnt        db 0

; --- keys
old_int9_off    dw 0
old_int9_seg    dw 0
key_state       times 128 db 0

; One VGA colour for each tile code (0 to 12)
tile_colors:
        db 09h, 06h, 04h, 0Eh, 0Eh, 06h, 02h
        db 02h, 02h, 02h, 04h, 0Eh, 07h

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

; ==========================================
; MODULE 4 SPRITE DATA
; ==========================================

mario_stand:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,00h,00h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,00h,00h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
mario_run:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,04h,04h,00h,00h,00h,00h,04h,04h,00h,00h,00h,00h
        db 00h,00h,00h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,00h,00h,00h
        db 00h,00h,06h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,06h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
mario_jump:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,04h,04h,00h,00h,00h,00h,04h,04h,00h,00h,00h,00h
        db 00h,00h,00h,04h,04h,00h,00h,00h,00h,00h,00h,04h,04h,00h,00h,00h
        db 00h,00h,06h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,06h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
goomba_walk:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h
        db 00h,00h,00h,06h,06h,0Fh,0Fh,06h,06h,0Fh,0Fh,06h,06h,00h,00h,00h
        db 00h,00h,00h,06h,06h,0Fh,0Fh,06h,06h,0Fh,0Fh,06h,06h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h
        db 00h,00h,00h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h,00h
        db 00h,00h,06h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,06h,00h,00h
        db 00h,00h,06h,06h,00h,00h,00h,00h,00h,00h,00h,00h,06h,06h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
goomba_flat:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h
        db 00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h
        db 00h,00h,06h,06h,0Fh,0Fh,06h,06h,06h,06h,0Fh,0Fh,06h,06h,00h,00h
        db 00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h
        db 00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
koopa_walk:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,02h,02h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,02h,02h,02h,02h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,02h,02h,02h,02h,02h,02h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,02h,02h,02h,02h,02h,02h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,02h,02h,02h,02h,02h,02h,02h,02h,00h,00h,00h,00h
        db 00h,00h,00h,00h,02h,02h,0Eh,0Eh,0Eh,0Eh,02h,02h,00h,00h,00h,00h
        db 00h,00h,00h,00h,02h,02h,0Eh,0Eh,0Eh,0Eh,02h,02h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,02h,02h,02h,02h,02h,02h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,02h,02h,02h,02h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,00h,00h,00h,00h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
shell_sprite:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,02h,02h,02h,02h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,02h,02h,02h,02h,02h,02h,02h,02h,00h,00h,00h,00h
        db 00h,00h,00h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,00h,00h,00h
        db 00h,00h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,00h,00h
        db 00h,00h,02h,02h,02h,02h,0Eh,0Eh,0Eh,0Eh,02h,02h,02h,02h,00h,00h
        db 00h,00h,02h,02h,02h,02h,0Eh,0Eh,0Eh,0Eh,02h,02h,02h,02h,00h,00h
        db 00h,00h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,00h,00h
        db 00h,00h,00h,02h,02h,02h,02h,02h,02h,02h,02h,02h,02h,00h,00h,00h
        db 00h,00h,00h,00h,02h,02h,02h,02h,02h,02h,02h,02h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,06h,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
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
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,00h,00h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,00h,00h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,00h,00h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,00h,00h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
super_run:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,00h,00h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,04h,04h,00h,00h,00h,00h,04h,04h,00h,00h,00h,00h
        db 00h,00h,00h,00h,04h,04h,00h,00h,00h,00h,04h,04h,00h,00h,00h,00h
        db 00h,00h,00h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,00h,00h,00h
        db 00h,00h,00h,06h,06h,06h,00h,00h,00h,00h,06h,06h,06h,00h,00h,00h
        db 00h,00h,06h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,06h,00h,00h
        db 00h,00h,06h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,06h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
super_jump:
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,04h,04h,04h,04h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,04h,04h,04h,04h,04h,04h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,0Eh,0Fh,0Fh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,0Eh,0Eh,0Eh,0Eh,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,0Eh,06h,06h,06h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,06h,06h,06h,06h,06h,06h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,04h,04h,00h,00h,00h,00h,04h,04h,00h,00h,00h,00h
        db 00h,00h,00h,00h,04h,04h,00h,00h,00h,00h,04h,04h,00h,00h,00h,00h
        db 00h,00h,00h,04h,04h,00h,00h,00h,00h,00h,00h,04h,04h,00h,00h,00h
        db 00h,00h,00h,04h,04h,00h,00h,00h,00h,00h,00h,04h,04h,00h,00h,00h
        db 00h,00h,06h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,06h,00h,00h
        db 00h,00h,06h,06h,06h,00h,00h,00h,00h,00h,00h,06h,06h,06h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h
        db 00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h,00h