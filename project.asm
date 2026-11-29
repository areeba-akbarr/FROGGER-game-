; FROGGER  -  COAL Project    PHASE III: Interrupts + GRAPHICS MODE
; Fall 2026  |  8088 Assembly  |  NASM  |  runs in DOSBox as a .COM file
; Build:  nasm frogger.asm -f bin -o frogger.com
; Run:    frogger.com   (intro screen, press a key, then play)
; Keys:   arrow keys move the frog,  ESC asks "Are you sure?"  (Y / N)

[org 0x0100]
        jmp start

; constants 
BUFSEG               equ 0x3000      ; hidden screen (64000 bytes, free memory)
SCREENSEG            equ 0xA000      ; real video memory of mode 13h

; colour numbers of the standard VGA palette
BLACK                equ 0
BLUE                 equ 1
GREEN                equ 2
CYAN                 equ 3
RED                  equ 4
PURPLE               equ 5
BROWN                equ 6
GREY                 equ 7
DARKGREY             equ 8
LIGHTBLUE            equ 9
LIGHTGREEN           equ 10
LIGHTCYAN            equ 11
LIGHTRED             equ 12
PINK                 equ 13
YELLOW               equ 14
WHITE                equ 15

HUD_COLOR            equ WHITE
HUD_NUMBER_COLOR     equ YELLOW
HOME_COLOR           equ WHITE
SAFE_COLOR           equ WHITE
ROAD_COLOR           equ DARKGREY
LANE_COUNT           equ 6
CARS_PER_LANE        equ 4
SLOT_COUNT           equ 3
CAR_BYTES            equ 336         ; one car picture: 24 x 14 pixels

; The 8088 cannot push an immediate value, so this macro does
; "mov ax, value" + "push ax". The function using it must save AX.
%macro PUSHI 1
        mov ax, %1
        push ax
%endmacro

; game state 
player_score:      dw 0
lives_left:      dw 3
seconds_left:   dw 30               ; seconds left for this crossing
frog_col:      dw 38               ; frog left column (frog is 4 cells = 16 pixels wide)
frog_row:      dw 21               ; frog top cell row (frog is 2 rows = 16 pixels tall)
current_level: dw 1                ; goes up every time all 3 slots are filled
game_state:    dw 0                ; 0 = playing, 1 = out of lives, 2 = player confirmed exit
paused:        dw 0                ; 1 = game is paused (ESC pressed), the timer stops
exit_asked:    dw 0                ; 1 = ESC was pressed, the Y / N question is due
dirty:         dw 0                ; 1 = the hidden screen changed and must be shown
old_kb:        dw 0, 0             ; original int 9 vector  (offset, segment)
old_timer:     dw 0, 0             ; original int 8 vector  (offset, segment)
tick_in_second: dw 0               ; ticks counted towards one second (18 ticks)
slot_col:      dw 12, 36, 60       ; left cell column of each home slot
slot_filled:   dw 0, 0, 0          ; 1 when that slot already holds a frog
frogs_home:    dw 0                ; frogs that reached home in this game
best_score:    dw 0                ; best score since the program started

; strings 
score_label:   db 'SCORE', 0
lives_label:   db 'LIVES', 0
time_label:    db 'TIME', 0
title_text:   db 'FROGGER', 0
footer_text: db 'ARROW KEYS : MOVE      |      ESC : PAUSE / QUIT', 0
level_label: db 'LEVEL', 0
word_game:  db 'GAME', 0
word_over:  db 'OVER', 0
over_line1: db 'THE CARS WON THIS TIME!', 0
over_press: db 'PRESS ANY KEY', 0
res_title:  db 'FINAL RESULTS', 0
res_score:  db 'FINAL SCORE', 0
res_level:  db 'LEVEL REACHED', 0
res_frogs:  db 'FROGS HOME', 0
res_best:   db 'BEST SCORE', 0
btn_enter:  db '[ ENTER ]', 0
btn_esc:    db '[ ESC ]', 0
btn_home1:  db 'BACK TO', 0
btn_home2:  db 'HOME SCREEN', 0
btn_exit1:  db 'EXIT TO', 0
btn_exit2:  db 'DOS', 0
home_label:  db 'H O M E', 0
safe_label:  db 'S A F E   Z O N E', 0

; text shown on the splash screen
SPLASH_GREEN         equ LIGHTGREEN
SPLASH_YELLOW        equ YELLOW
SPLASH_BLUE          equ LIGHTCYAN
SPLASH_WHITE         equ WHITE
SPLASH_BROWN         equ BROWN
splash_subtitle:       db '~  COAL PROJECT  ~', 0
splash_help_header:       db '----------  HOW TO PLAY  ----------', 0
splash_help_arrows:       db 'ARROW KEYS : MOVE THE FROG', 0
splash_help_esc:       db 'ESC        : PAUSE / EXIT THE GAME', 0
splash_help_goal:       db 'GOAL       : FILL ALL 3 HOME SLOTS', 0
splash_tip_cars:       db 'DODGE THE CARS AND BEAT THE 30 SECOND CLOCK!', 0
splash_tip_score:       db 'HOME SLOT = 50 POINTS + SECONDS LEFT.  3 LIVES.', 0
splash_press_key:      db 'PRESS ANY KEY TO START', 0
splash_names:          db 'Areeba Akbar          Muhammad Hussain', 0
splash_term:           db 'FALL 2026', 0
sure_text:  db 'ARE YOU SURE YOU WANT TO EXIT THE GAME?', 0
sure_keys:  db '[ Y ]  YES            [ N ]  NO', 0
res_exit_only: db 'PRESS ANY KEY TO EXIT TO DOS', 0

; ------------------------------ our own font ------------------------------
; Every letter is 5 pixels wide and 7 rows tall. One byte = one row, the
; left-most pixel is bit 7. font_keys lists the letters in the same order as
; the glyph rows in font_data. Small letters are drawn with the capital shapes.
font_keys:    db ' ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:|/!?[]~-.=+', 0
font_data:
            db 0x00,0x00,0x00,0x00,0x00,0x00,0x00       ; space
            db 0x70,0x88,0x88,0xF8,0x88,0x88,0x88       ; A
            db 0xF0,0x88,0x88,0xF0,0x88,0x88,0xF0       ; B
            db 0x70,0x88,0x80,0x80,0x80,0x88,0x70       ; C
            db 0xF0,0x88,0x88,0x88,0x88,0x88,0xF0       ; D
            db 0xF8,0x80,0x80,0xF0,0x80,0x80,0xF8       ; E
            db 0xF8,0x80,0x80,0xF0,0x80,0x80,0x80       ; F
            db 0x70,0x88,0x80,0xB8,0x88,0x88,0x70       ; G
            db 0x88,0x88,0x88,0xF8,0x88,0x88,0x88       ; H
            db 0x70,0x20,0x20,0x20,0x20,0x20,0x70       ; I
            db 0x38,0x10,0x10,0x10,0x10,0x90,0x60       ; J
            db 0x88,0x90,0xA0,0xC0,0xA0,0x90,0x88       ; K
            db 0x80,0x80,0x80,0x80,0x80,0x80,0xF8       ; L
            db 0x88,0xD8,0xA8,0xA8,0x88,0x88,0x88       ; M
            db 0x88,0xC8,0xA8,0x98,0x88,0x88,0x88       ; N
            db 0x70,0x88,0x88,0x88,0x88,0x88,0x70       ; O
            db 0xF0,0x88,0x88,0xF0,0x80,0x80,0x80       ; P
            db 0x70,0x88,0x88,0x88,0xA8,0x90,0x68       ; Q
            db 0xF0,0x88,0x88,0xF0,0xA0,0x90,0x88       ; R
            db 0x78,0x80,0x80,0x70,0x08,0x08,0xF0       ; S
            db 0xF8,0x20,0x20,0x20,0x20,0x20,0x20       ; T
            db 0x88,0x88,0x88,0x88,0x88,0x88,0x70       ; U
            db 0x88,0x88,0x88,0x88,0x88,0x50,0x20       ; V
            db 0x88,0x88,0x88,0xA8,0xA8,0xD8,0x88       ; W
            db 0x88,0x88,0x50,0x20,0x50,0x88,0x88       ; X
            db 0x88,0x88,0x50,0x20,0x20,0x20,0x20       ; Y
            db 0xF8,0x08,0x10,0x20,0x40,0x80,0xF8       ; Z
            db 0x70,0x88,0x98,0xA8,0xC8,0x88,0x70       ; 0
            db 0x20,0x60,0x20,0x20,0x20,0x20,0x70       ; 1
            db 0x70,0x88,0x08,0x10,0x20,0x40,0xF8       ; 2
            db 0xF8,0x10,0x20,0x10,0x08,0x88,0x70       ; 3
            db 0x10,0x30,0x50,0x90,0xF8,0x10,0x10       ; 4
            db 0xF8,0x80,0xF0,0x08,0x08,0x88,0x70       ; 5
            db 0x30,0x40,0x80,0xF0,0x88,0x88,0x70       ; 6
            db 0xF8,0x08,0x10,0x20,0x40,0x40,0x40       ; 7
            db 0x70,0x88,0x88,0x70,0x88,0x88,0x70       ; 8
            db 0x70,0x88,0x88,0x78,0x08,0x10,0x60       ; 9
            db 0x00,0x20,0x20,0x00,0x20,0x20,0x00       ; :
            db 0x20,0x20,0x20,0x20,0x20,0x20,0x20       ; |
            db 0x08,0x08,0x10,0x20,0x40,0x80,0x80       ; /
            db 0x20,0x20,0x20,0x20,0x20,0x00,0x20       ; !
            db 0x70,0x88,0x08,0x10,0x20,0x00,0x20       ; ?
            db 0x70,0x40,0x40,0x40,0x40,0x40,0x70       ; [
            db 0x70,0x10,0x10,0x10,0x10,0x10,0x70       ; ]
            db 0x00,0x00,0x68,0xB0,0x00,0x00,0x00       ; ~
            db 0x00,0x00,0x00,0xF8,0x00,0x00,0x00       ; -
            db 0x00,0x00,0x00,0x00,0x00,0x60,0x60       ; .
            db 0x00,0x00,0xF8,0x00,0xF8,0x00,0x00       ; =
            db 0x00,0x20,0x20,0xF8,0x20,0x20,0x00       ; +

;pictures 
; A picture is written as text: one character = one pixel.
;   .  see-through     X  the colour given when the picture is built
;   0-9 A-F  the VGA colour number in hexadecimal (A = bright green, F = white)
; The function buildsprite turns these characters into colour bytes once at
; the start, so the drawing functions can copy them quickly.
; car, 24 x 14 pixels (8 = road grey, so the car is a full rectangle)
car_art_right:db '888888888888888888888888'
              db '888888800000000008888888'
              db '8888880BBBBXXBBBB0888888'
              db '8888880BBBBXXBBBB0888888'
              db '8888880BBBBXXBBBB0888888'
              db '800000000000000000000008'
              db '0XXXXXXXXXXXXXXXXXXXXXX0'
              db '044XXXXXXXXXXXXXXXXXXEE0'
              db '044XXXXXXXXXXXXXXXXXXEE0'
              db '0XX000000XXXXXX000000XX0'
              db '000007700000000007700000'
              db '888007700888888007700888'
              db '888007700888888007700888'
              db '888800008888888800008888'
			  
car_art_left: db '888888888888888888888888'
              db '888888800000000008888888'
              db '8888880BBBBXXBBBB0888888'
              db '8888880BBBBXXBBBB0888888'
              db '8888880BBBBXXBBBB0888888'
              db '800000000000000000000008'
              db '0XXXXXXXXXXXXXXXXXXXXXX0'
              db '0EEXXXXXXXXXXXXXXXXXX440'
              db '0EEXXXXXXXXXXXXXXXXXX440'
              db '0XX000000XXXXXX000000XX0'
              db '000007700000000007700000'
              db '888007700888888007700888'
              db '888007700888888007700888'
              db '888800008888888800008888'
			  
; frog, 16 x 16 pixels
frog_art:     db '...FFF....FFF...'
              db '...F0F....F0F...'
              db '222FFF.22.FFF222'
              db '222A.AAAAAA.A222'
              db '222.2AAAAAA2.222'
              db '2222AAAA2AAA2222'
              db '2222AAAAAAAA2222'
              db '...AA2AAAAAAA...'
              db '..2AAAAAAA2AA2..'
              db '..2AAAAAAAAAA2..'
              db '222AAAAAAAAAA222'
              db '2222AAA2AAAA2222'
              db '2222AAAAAAAA2222'
              db '22222AAAAAA22222'
              db '2222.2AAAA2.2222'
              db '2222...22...2222'
			  
; heart, 7 x 6 pixels
heart_art:    db '.XX.XX.'
              db 'XXXXXXX'
              db 'XXXXXXX'
              db '.XXXXX.'
              db '..XXX..'
              db '...X...'
; trophy, 12 x 14 pixels
trophy_art:   db 'EEEEEEEEEEEE'
              db 'E.EEEEEEEE.E'
              db 'E.EFEEEEEE.E'
              db 'E.EFEEEEEE.E'
              db '.EEEEEEEEEE.'
              db '..EEEEEEEE..'
              db '....EEEE....'
              db '.....EE.....'
              db '.....EE.....'
              db '....6666....'
              db '...666666...'
              db '...600006...'
              db '...666666...'
              db '............'

; the ready-to-draw colour bytes are made at the start of the program
car_gfx:      times 6 * CAR_BYTES db 0      ; one coloured car per lane
frog_gfx:     times 256 db 0
heart_red:    times 42 db 0
heart_grey:   times 42 db 0
trophy_gfx:   times 168 db 0

; ---------------------- rectangle table (data driven) ---------------------
; each entry: top cell row, left cell col, height, width, colour
background_table:    dw 0,  0, 1, 80, BLUE         ; HUD bar
            dw 1,  0, 4, 80, LIGHTBLUE   ; river
            dw 5,  0, 6, 80, ROAD_COLOR  ; upper road (3 lanes)
            dw 11, 0, 4, 80, PURPLE      ; median (safe zone)
            dw 15, 0, 6, 80, ROAD_COLOR  ; lower road (3 lanes)
            dw 21, 0, 3, 80, PURPLE      ; start strip
            dw 24, 0, 1, 80, BLACK       ; footer bar
background_table_end:
BACKGROUND_COUNT     equ (background_table_end - background_table) / 10

; small decorations, in pixels
wave_table:  dw 12, 0, 28, 10, 36, 0      ; river waves: y, first x
edge_y:      dw 40, 87, 120, 167          ; white lines at the edge of the roads
dash_y:      dw 55, 71, 135, 151          ; yellow dashes between the lanes

; ------------------------------ lane tables -------------------------------
; one word per lane, lane 0 = nearest home
lane_row:    dw 5, 7, 9, 15, 17, 19          ; top cell row of each lane
lane_direction:    dw 1, -1, 1, -1, 1, -1          ; +1 right, -1 left (neighbours differ)
lane_color:   dw LIGHTRED, YELLOW, LIGHTCYAN, PINK, WHITE, LIGHTBLUE   ; car colour per lane
lane_speed:  dw 2, 3, 4, 5, 6, 7             ; starting delay: ticks per move
                                            ; smaller = faster, so lane 0 is fastest
lane_delay:  dw 0, 0, 0, 0, 0, 0             ; current delay (shrinks as levels go up)
lane_wait:   dw 0, 0, 0, 0, 0, 0             ; ticks since this lane last moved

; left column of every car, 4 cars per lane, lane after lane
car_start_col: dw 3, 23, 43, 63
            dw 12, 32, 52, 72
            dw 6, 26, 46, 66
            dw 5,25,45,65
            dw 14, 34, 54, 74
            dw 2, 22, 42, 62
car_col:    times 24 dw 0               ; live car columns (copied from car_start_col)
CAR_TOTAL   equ LANE_COUNT * CARS_PER_LANE

; initgame - puts the game state variables at their starting values
; Parameters : none
; Registers changed : none
initgame:   push ax
            push cx
            push si
            push di
            mov word [player_score], 0
            mov word [lives_left], 3
            mov word [seconds_left], 30
            mov word [frog_col], 38
            mov word [frog_row], 21
            mov word [current_level], 1
            mov word [game_state], 0
            mov word [paused], 0
            mov word [exit_asked], 0
            mov word [frogs_home], 0
            mov word [tick_in_second], 0
            mov word [dirty], 0
            cld
            mov si, car_start_col
            mov di, car_col
            mov cx, CAR_TOTAL
            rep movsw
            mov si, lane_speed
            mov di, lane_delay
            mov cx, LANE_COUNT
            rep movsw
            xor ax, ax
            mov di, lane_wait
            mov cx, LANE_COUNT
            rep stosw
            mov di, slot_filled
            mov cx, 3
            rep stosw
            pop di
            pop si
            pop cx
            pop ax
            ret

; buildsprite - turns a picture written with characters into colour bytes
; Parameters (pushed in this order): offset of the picture text, offset of the
;            place for the colour bytes, number of pixels, colour for 'X'
; Registers changed : none (ES is saved and restored)
buildsprite:
            push bp
            mov bp, sp
            push ax
            push cx
            push si
            push di
            push es
            mov ax, ds
            mov es, ax              ; we store into our own data
            mov si, [bp+10]
            mov di, [bp+8]
            mov cx, [bp+6]
            cld
bs_next:    lodsb
            cmp al, '.'
            jne bs_notgap
            mov al, 0xFF            ; 0xFF = see-through pixel
            jmp bs_put
bs_notgap:  cmp al, 'X'
            jne bs_hex
            mov al, [bp+4]          ; the colour chosen by the caller
            jmp bs_put
bs_hex:     sub al, '0'
            cmp al, 9
            jbe bs_put
            sub al, 7               ; 'A' - '0' - 7 = 10
bs_put:     stosb
            loop bs_next
            pop es
            pop di
            pop si
            pop cx
            pop ax
            pop bp
            ret 8

; buildgraphics - makes all pictures: a coloured car for every lane (its
;                 direction and colour come from the lane tables), the frog,
;                 the red and grey hearts and the trophy
; Parameters : none
; Registers changed : none
buildgraphics:
            push ax
            push bx
            push cx
            push dx
            push si
            xor si, si              ; si = lane * 2
            mov cx, LANE_COUNT
bg_car:     mov ax, car_art_right
            cmp word [lane_direction+si], 1
            je bg_dir
            mov ax, car_art_left
bg_dir:     push ax                 ; picture text
            mov ax, si
            shr ax, 1
            mov bx, CAR_BYTES
            mul bx
            add ax, car_gfx
            push ax                 ; where the colour bytes go
            PUSHI CAR_BYTES
            push word [lane_color+si]
            call buildsprite
            add si, 2
            loop bg_car
            PUSHI frog_art
            PUSHI frog_gfx
            PUSHI 256
            PUSHI 0
            call buildsprite
            PUSHI heart_art
            PUSHI heart_red
            PUSHI 42
            PUSHI LIGHTRED
            call buildsprite
            PUSHI heart_art
            PUSHI heart_grey
            PUSHI 42
            PUSHI DARKGREY
            call buildsprite
            PUSHI trophy_art
            PUSHI trophy_gfx
            PUSHI 168
            PUSHI 0
            call buildsprite
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            ret

; setgraphicsmode - switches the video card to mode 13h (320 x 200, 256 colours)
; Parameters : none
; Registers changed : none
setgraphicsmode:
            push ax
            mov ax, 0x0013
            int 0x10
            pop ax
            ret

; present - copies the hidden screen to the real video memory (0xA000)
; Parameters : none
; Registers changed : none (DS and ES are saved and restored)
present:    push ax
            push cx
            push si
            push di
            push ds
            push es
            mov ax, BUFSEG
            mov ds, ax
            mov ax, SCREENSEG
            mov es, ax
            xor si, si
            xor di, di
            mov cx, 32000           ; 64000 bytes = 32000 words
            cld
            rep movsw
            pop es
            pop ds
            pop di
            pop si
            pop cx
            pop ax
            mov word [dirty], 0
            ret

; clrscr - clears the hidden screen to black
; Parameters : none
; Registers changed : none (ES, AX, CX, DI saved and restored)
clrscr:     push es
            push ax
            push cx
            push di
            mov ax, BUFSEG
            mov es, ax
            xor di, di
            xor ax, ax
            mov cx, 32000
            cld
            rep stosw
            pop di
            pop cx
            pop ax
            pop es
            ret

; fillpx - fills a rectangle of pixels with one colour
; Parameters (pushed in this order): x, y, width, height, colour
;            (in pixels, height must not be 0)
; Registers changed : none
fillpx:     push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push di
            push es
            mov ax, BUFSEG
            mov es, ax
            mov ax, [bp+10]         ; y
            mov bx, 320
            mul bx                  ; ax = y * 320
            add ax, [bp+12]         ; + x
            mov di, ax
            mov al, [bp+4]
            mov ah, al              ; the colour in both halves of AX
            mov dx, [bp+6]          ; dx = rows left
            cld
fp_row:     mov cx, [bp+8]
            shr cx, 1
            rep stosw               ; two pixels at a time
            jnc fp_next             ; odd width: one pixel is left
            stosb
fp_next:    add di, 320
            sub di, [bp+8]          ; back to the start of the next row
            dec dx
            jnz fp_row
            pop es
            pop di
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; fillrect - fills a rectangle given in cells (1 cell = 4 x 8 pixels)
; Parameters (pushed in this order): top row, left col, height, width, colour
; Registers changed : none
fillrect:   push bp
            mov bp, sp
            push ax
            mov ax, [bp+10]
            shl ax, 1
            shl ax, 1
            push ax                 ; x = col * 4
            mov ax, [bp+12]
            shl ax, 1
            shl ax, 1
            shl ax, 1
            push ax                 ; y = row * 8
            mov ax, [bp+6]
            shl ax, 1
            shl ax, 1
            push ax                 ; width * 4
            mov ax, [bp+8]
            shl ax, 1
            shl ax, 1
            shl ax, 1
            push ax                 ; height * 8
            push word [bp+4]
            call fillpx
            pop ax
            pop bp
            ret 10

; drawrects - draws every rectangle listed in a table using fillrect
; Parameters (pushed in this order): offset of table, number of entries
; Registers changed : none
drawrects:  push bp
            mov bp, sp
            push bx
            push cx
            mov bx, [bp+6]
            mov cx, [bp+4]
dr_next:    push word [bx]
            push word [bx+2]
            push word [bx+4]
            push word [bx+6]
            push word [bx+8]
            call fillrect
            add bx, 10
            loop dr_next
            pop cx
            pop bx
            pop bp
            ret 4

; outline - draws the 1 pixel frame of a rectangle
; Parameters (pushed in this order): x, y, width, height, colour (in pixels)
; Registers changed : none
outline:    push bp
            mov bp, sp
            push ax
            push word [bp+12]       ; top line
            push word [bp+10]
            push word [bp+8]
            PUSHI 1
            push word [bp+4]
            call fillpx
            push word [bp+12]       ; bottom line
            mov ax, [bp+10]
            add ax, [bp+6]
            dec ax
            push ax
            push word [bp+8]
            PUSHI 1
            push word [bp+4]
            call fillpx
            push word [bp+12]       ; left line
            push word [bp+10]
            PUSHI 1
            push word [bp+6]
            push word [bp+4]
            call fillpx
            mov ax, [bp+12]         ; right line
            add ax, [bp+8]
            dec ax
            push ax
            push word [bp+10]
            PUSHI 1
            push word [bp+6]
            push word [bp+4]
            call fillpx
            pop ax
            pop bp
            ret 10

; drawbox - draws a double-line frame (two outlines, 3 pixels apart)
; Parameters (pushed in this order): x, y, width, height (all in cells),
;            colour
; Registers changed : none
drawbox:    push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            mov ax, [bp+12]
            shl ax, 1
            shl ax, 1
            mov bx, ax              ; bx = x in pixels
            mov ax, [bp+10]
            shl ax, 1
            shl ax, 1
            shl ax, 1
            mov cx, ax              ; cx = y in pixels
            mov ax, [bp+8]
            shl ax, 1
            shl ax, 1
            mov dx, ax              ; dx = width in pixels
            mov ax, [bp+6]
            shl ax, 1
            shl ax, 1
            shl ax, 1               ; ax = height in pixels
            push bx
            push cx
            push dx
            push ax
            push word [bp+4]
            call outline            ; outer frame
            add bx, 3
            add cx, 3
            sub dx, 6
            sub ax, 6
            push bx
            push cx
            push dx
            push ax
            push word [bp+4]
            call outline            ; inner frame
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; drawchar - draws one letter of the 5x7 font, any size
; Parameters (pushed in this order): x, y (pixels), colour, scale
;            (1 = normal, 2 = double size ...), the character
; Registers changed : none
drawchar:   push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            push di
            push es
            mov al, [bp+4]
            cmp al, 'a'
            jb dch_find
            cmp al, 'z'
            ja dch_find
            sub al, 32              ; small letter: use the capital shape
dch_find:   xor bx, bx              ; bx = number of the glyph
dch_scan:   mov ah, [font_keys+bx]
            test ah, ah
            jz dch_unknown
            cmp ah, al
            je dch_found
            inc bx
            jmp dch_scan
dch_unknown: xor bx, bx             ; unknown character = space
dch_found:  mov ax, bx
            shl ax, 1
            shl ax, 1
            shl ax, 1
            sub ax, bx              ; ax = glyph number * 7
            add ax, font_data
            mov si, ax              ; si = the 7 rows of this letter
            mov ax, BUFSEG
            mov es, ax
            mov ax, [bp+10]
            mov bx, 320
            mul bx
            add ax, [bp+12]
            mov di, ax              ; di = first pixel of the letter
            mov al, [bp+8]          ; al = colour
            cld
            mov dh, 7               ; 7 rows
dch_row:    mov bl, [si]
            inc si
            mov ah, [bp+6]          ; every row is drawn "scale" times
dch_rep:    mov dl, bl
            push di
            mov bh, 5               ; 5 pixels per row
dch_col:    shl dl, 1               ; next pixel of the row goes into the carry
            jnc dch_gap
            mov cx, [bp+6]
            rep stosb               ; a pixel is "scale" bytes wide
            jmp dch_next
dch_gap:    add di, [bp+6]
dch_next:   dec bh
            jnz dch_col
            pop di
            add di, 320             ; next screen line
            dec ah
            jnz dch_rep
            dec dh
            jnz dch_row
            pop es
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; drawtext - draws a zero-terminated string with the font
; Parameters (pushed in this order): x, y (pixels), colour, scale,
;            offset of the string
; Registers changed : none
drawtext:   push bp
            mov bp, sp
            push ax
            push bx
            push dx
            push si
            mov si, [bp+4]
            mov dx, [bp+12]         ; dx = x of the next letter
            mov ax, [bp+6]
            shl ax, 1
            mov bx, ax
            shl ax, 1
            add bx, ax              ; bx = 6 * scale (5 pixels + 1 gap)
dt_next:    mov al, [si]
            test al, al
            jz dt_done
            push dx
            push word [bp+10]
            push word [bp+8]
            push word [bp+6]
            xor ah, ah
            push ax
            call drawchar
            add dx, bx
            inc si
            jmp dt_next
dt_done:    pop si
            pop dx
            pop bx
            pop ax
            pop bp
            ret 10

; centertext - draws a string so that its middle is at a given x
; Parameters (pushed in this order): x of the middle, y (pixels), colour,
;            scale, offset of the string
; Registers changed : none
centertext:
            push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            mov si, [bp+4]
            xor bx, bx
ct_len:     cmp byte [si+bx], 0
            je ct_done
            inc bx
            jmp ct_len
ct_done:    mov ax, bx
            shl ax, 1
            mov dx, ax
            shl ax, 1
            add ax, dx              ; ax = 6 * length
            dec ax                  ; no gap after the last letter
            mov cx, [bp+6]
            mul cx                  ; ax = width in pixels
            shr ax, 1
            mov dx, [bp+12]
            sub dx, ax              ; dx = x of the first letter
            push dx
            push word [bp+10]
            push word [bp+8]
            push word [bp+6]
            push si
            call drawtext
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; printcenter - normal size string in the middle of the screen
; Parameters (pushed in this order): y (pixels), colour, offset of string
; Registers changed : none
printcenter:
            push bp
            mov bp, sp
            push ax
            PUSHI 160
            push word [bp+8]
            push word [bp+6]
            PUSHI 1
            push word [bp+4]
            call centertext
            pop ax
            pop bp
            ret 6

; printnum - draws a decimal number with leading zeros (fixed width)
; Parameters (pushed in this order): x, y (pixels), colour, number, width
; Registers changed : none
; Note: if the number needs more digits than width, the top digits are lost
printnum:   push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            mov ax, [bp+6]
            mov bx, 10
            mov cx, [bp+4]
pn_div:     xor dx, dx
            div bx
            add dl, '0'
            push dx                 ; digits come out backwards: keep them
            loop pn_div
            mov si, [bp+12]         ; si = x of the next digit
            mov cx, [bp+4]
pn_out:     pop dx
            push si
            push word [bp+10]
            push word [bp+8]
            PUSHI 1
            push dx
            call drawchar
            add si, 6
            loop pn_out
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; drawsprite - draws a picture (colour bytes made by buildsprite). Pixels
;              with the value 0xFF are skipped, so the background shows.
; Parameters (pushed in this order): x, y (pixels), width, height of the
;            picture, offset of the colour bytes, scale (1 = normal, 2 = double)
; Registers changed : none
drawsprite:
            push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            push di
            push es
            mov ax, BUFSEG
            mov es, ax
            mov ax, [bp+12]
            mov bx, 320
            mul bx
            add ax, [bp+14]
            mov di, ax              ; di = top left pixel
            mov si, [bp+6]
            mov dx, [bp+8]          ; dx = picture rows left
            cld
sp_row:     mov bx, [bp+4]          ; bx = how often this row is drawn
sp_rep:     push di
            mov cx, [bp+10]
sp_pix:     lodsb
            mov ah, [bp+4]          ; ah = how many screen pixels per picture pixel
            cmp al, 0xFF
            je sp_gap
sp_put:     stosb
            dec ah
            jnz sp_put
            jmp sp_next
sp_gap:     mov al, ah
            xor ah, ah
            add di, ax              ; skip the see-through pixel
sp_next:    loop sp_pix
            pop di
            add di, 320
            dec bx
            jz sp_rowdone
            sub si, [bp+10]         ; same picture row again
            jmp sp_rep
sp_rowdone: dec dx
            jnz sp_row
            pop es
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 12

; drawbackground - draws HUD bar, river, roads, median, start strip, the lane
;                  lines, the waves and the "HOME" / "SAFE ZONE" labels
; Parameters : none
; Registers changed : none
drawbackground:
            push ax
            push bx
            push cx
            push dx
            push si
            PUSHI background_table
            PUSHI BACKGROUND_COUNT
            call drawrects
            xor si, si              ; ---- river waves
            mov cx, 3
dbg_wave:   mov dx, [wave_table+si]      ; dx = y
            mov bx, [wave_table+si+2]    ; bx = x of the first wave
dbg_dash:   push bx
            push dx
            PUSHI 6
            PUSHI 1
            PUSHI LIGHTCYAN
            call fillpx
            add bx, 20
            cmp bx, 320
            jb dbg_dash
            add si, 4
            loop dbg_wave
            xor si, si              ; ---- white lines at the road edges
            mov cx, 4
dbg_edge:   PUSHI 0
            push word [edge_y+si]
            PUSHI 320
            PUSHI 1
            PUSHI WHITE
            call fillpx
            add si, 2
            loop dbg_edge
            xor si, si              ; ---- yellow dashes between the lanes
            mov cx, 4
dbg_lane:   xor bx, bx
dbg_seg:    push bx
            push word [dash_y+si]
            PUSHI 12
            PUSHI 2
            PUSHI YELLOW
            call fillpx
            add bx, 20
            cmp bx, 320
            jb dbg_seg
            add si, 2
            loop dbg_lane
            PUSHI 16
            PUSHI HOME_COLOR
            PUSHI home_label
            call printcenter
            PUSHI 97
            PUSHI SAFE_COLOR
            PUSHI safe_label
            call printcenter
            PUSHI 193
            PUSHI WHITE
            PUSHI footer_text
            call printcenter
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            ret

; drawslots - draws the 3 home slots (lily pads), with a frog inside each
;             filled slot
; Parameters : none (reads slot_col and slot_filled)
; Registers changed : none
drawslots:  push ax
            push cx
            push si
            xor si, si
            mov cx, 3
ds_next:    mov ax, [slot_col+si]
            shl ax, 1
            shl ax, 1               ; ax = x in pixels
            push ax
            PUSHI 24
            PUSHI 32
            PUSHI 16
            PUSHI GREEN
            call fillpx             ; dark edge of the lily pad
            mov ax, [slot_col+si]
            shl ax, 1
            shl ax, 1
            add ax, 2
            push ax
            PUSHI 26
            PUSHI 28
            PUSHI 12
            PUSHI LIGHTGREEN
            call fillpx             ; bright middle
            cmp word [slot_filled+si], 0
            je ds_skip
            mov ax, [slot_col+si]
            add ax, 2
            push ax
            PUSHI 3
            call drawfrogat
ds_skip:    add si, 2
            loop ds_next
            pop si
            pop cx
            pop ax
            ret

; drawcar - draws one car (24 x 14 pixels) in a lane. A car near the right
;           edge continues on the left edge.
; Parameters (pushed in this order): car column (cells), y (pixels),
;            offset of the car's colour bytes
; Registers changed : none
drawcar:    push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            push di
            push es
            mov ax, BUFSEG
            mov es, ax
            mov ax, [bp+6]
            mov bx, 320
            mul bx
            mov bx, ax              ; bx = start of the first pixel row
            mov si, [bp+4]
            mov dx, 14              ; 14 pixel rows
            cld
dcar_row:   mov ax, [bp+8]
            shl ax, 1
            shl ax, 1               ; ax = x in pixels
            mov di, bx
            add di, ax
            mov cx, 320
            sub cx, ax              ; pixels left before the right edge
            cmp cx, 24
            jbe dcar_part
            mov cx, 24
dcar_part:  mov ax, 24
            sub ax, cx              ; ax = pixels that wrap round to the left edge
            rep movsb
            mov cx, ax
            mov di, bx              ; left edge of this pixel row
            rep movsb
            add bx, 320
            dec dx
            jnz dcar_row
            pop es
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 6

; drawlane - clears one lane and draws its 4 cars
; Parameters (pushed): lane number * 2 (offset into the lane tables)
; Registers changed : none
drawlane:   push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            mov si, [bp+4]          ; si = lane * 2
            PUSHI 0
            mov ax, [lane_row+si]
            shl ax, 1
            shl ax, 1
            shl ax, 1
            inc ax                  ; the lane lines stay: first and last pixel row
            push ax
            PUSHI 320
            PUSHI 14
            PUSHI ROAD_COLOR
            call fillpx
            mov ax, si
            shr ax, 1
            mov bx, CAR_BYTES
            mul bx
            add ax, car_gfx
            mov dx, ax              ; dx = this lane's car picture
            mov bx, si
            shl bx, 1
            shl bx, 1               ; bx = offset of the lane's first car
            mov cx, CARS_PER_LANE
dl_car:     push word [car_col+bx]
            mov ax, [lane_row+si]
            shl ax, 1
            shl ax, 1
            shl ax, 1
            inc ax
            push ax
            push dx
            call drawcar
            add bx, 2
            loop dl_car
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 2

; drawcars - draws all cars of all 6 lanes
; Parameters : none
; Registers changed : none
drawcars:   push cx
            push si
            xor si, si              ; si = lane * 2
            mov cx, LANE_COUNT
dc_lane:    push si
            call drawlane
            add si, 2
            loop dc_lane
            pop si
            pop cx
            ret

; drawfrogat - draws the frog picture (16 x 16 pixels) at a cell position
; Parameters (pushed in this order): x (column), y (top row)
; Registers changed : none
drawfrogat: push bp
            mov bp, sp
            push ax
            mov ax, [bp+6]
            shl ax, 1
            shl ax, 1
            push ax                 ; x in pixels
            mov ax, [bp+4]
            shl ax, 1
            shl ax, 1
            shl ax, 1
            push ax                 ; y in pixels
            PUSHI 16
            PUSHI 16
            PUSHI frog_gfx
            PUSHI 1
            call drawsprite
            pop ax
            pop bp
            ret 4

; drawfrog - draws the frog at frog_col, frog_row
; Parameters : none (reads frog_col and frog_row)
; Registers changed : none
drawfrog:   push word [frog_col]
            push word [frog_row]
            call drawfrogat
            ret

; drawhearts - draws the lives as 3 hearts in the HUD (grey = life lost)
; Parameters : none (reads lives_left)
; Registers changed : none
drawhearts: push ax
            push bx
            push cx
            push dx
            mov bx, 120             ; x of the first heart
            xor cx, cx              ; cx = heart number 0, 1, 2
dh_next:    mov dx, heart_red
            cmp [lives_left], cx
            jg dh_put
            mov dx, heart_grey      ; this life is lost
dh_put:     push bx
            PUSHI 1
            PUSHI 7
            PUSHI 6
            push dx
            PUSHI 1
            call drawsprite
            add bx, 10
            inc cx
            cmp cx, 3
            jb dh_next
            pop dx
            pop cx
            pop bx
            pop ax
            ret

; drawhud - draws row 0: score, lives, level, title and time
; Parameters : none (reads player_score, lives_left, current_level, seconds_left)
; Registers changed : none
drawhud:    push ax
            PUSHI 0
            PUSHI 0
            PUSHI 320
            PUSHI 8
            PUSHI BLUE
            call fillpx             ; clean bar, so the old numbers disappear
            PUSHI 4
            PUSHI 1
            PUSHI HUD_COLOR
            PUSHI 1
            PUSHI score_label
            call drawtext
            PUSHI 40
            PUSHI 1
            PUSHI HUD_NUMBER_COLOR
            push word [player_score]
            PUSHI 5
            call printnum
            PUSHI 84
            PUSHI 1
            PUSHI HUD_COLOR
            PUSHI 1
            PUSHI lives_label
            call drawtext
            call drawhearts
            PUSHI 160
            PUSHI 1
            PUSHI HUD_COLOR
            PUSHI 1
            PUSHI level_label
            call drawtext
            PUSHI 196
            PUSHI 1
            PUSHI HUD_NUMBER_COLOR
            push word [current_level]
            PUSHI 2
            call printnum
            PUSHI 216
            PUSHI 1
            PUSHI LIGHTGREEN
            PUSHI 1
            PUSHI title_text
            call drawtext
            PUSHI 264
            PUSHI 1
            PUSHI HUD_COLOR
            PUSHI 1
            PUSHI time_label
            call drawtext
            PUSHI 292
            PUSHI 1
            PUSHI HUD_NUMBER_COLOR
            push word [seconds_left]
            PUSHI 2
            call printnum
            pop ax
            ret

; border - draws the brown bars with yellow squares on the top and bottom
; Parameters : none
; Registers changed : none
border:     push ax
            push bx
            PUSHI 0
            PUSHI 0
            PUSHI 320
            PUSHI 8
            PUSHI BROWN
            call fillpx
            PUSHI 0
            PUSHI 192
            PUSHI 320
            PUSHI 8
            PUSHI BROWN
            call fillpx
            xor bx, bx
bd_next:    push bx
            PUSHI 2
            PUSHI 4
            PUSHI 4
            PUSHI YELLOW
            call fillpx
            push bx
            PUSHI 194
            PUSHI 4
            PUSHI 4
            PUSHI YELLOW
            call fillpx
            add bx, 8
            cmp bx, 320
            jb bd_next
            pop bx
            pop ax
            ret

; splashscreen - draws the title screen (big title, frogs, cars, credits,
;                instructions) and shows it
; Parameters : none
; Registers changed : none
splashscreen:
            push ax
            call clrscr
            call border
            PUSHI 163               ; title shadow
            PUSHI 23
            PUSHI SPLASH_BROWN
            PUSHI 5
            PUSHI title_text
            call centertext
            PUSHI 160               ; title
            PUSHI 20
            PUSHI SPLASH_GREEN
            PUSHI 5
            PUSHI title_text
            call centertext
            PUSHI 16                ; a big frog on each side
            PUSHI 24
            PUSHI 16
            PUSHI 16
            PUSHI frog_gfx
            PUSHI 2
            call drawsprite
            PUSHI 272
            PUSHI 24
            PUSHI 16
            PUSHI 16
            PUSHI frog_gfx
            PUSHI 2
            call drawsprite
            PUSHI 0                 ; a little road with four cars
            PUSHI 64
            PUSHI 320
            PUSHI 16
            PUSHI ROAD_COLOR
            call fillpx
            PUSHI 3
            PUSHI 65
            PUSHI car_gfx
            call drawcar
            PUSHI 23
            PUSHI 65
            PUSHI car_gfx + CAR_BYTES
            call drawcar
            PUSHI 43
            PUSHI 65
            PUSHI car_gfx + 2 * CAR_BYTES
            call drawcar
            PUSHI 63
            PUSHI 65
            PUSHI car_gfx + 3 * CAR_BYTES
            call drawcar
            PUSHI 86
            PUSHI SPLASH_YELLOW
            PUSHI splash_subtitle
            call printcenter
            PUSHI 98
            PUSHI SPLASH_BLUE
            PUSHI splash_help_header
            call printcenter
            PUSHI 56
            PUSHI 110
            PUSHI SPLASH_WHITE
            PUSHI 1
            PUSHI splash_help_arrows
            call drawtext
            PUSHI 56
            PUSHI 120
            PUSHI SPLASH_WHITE
            PUSHI 1
            PUSHI splash_help_esc
            call drawtext
            PUSHI 56
            PUSHI 130
            PUSHI SPLASH_WHITE
            PUSHI 1
            PUSHI splash_help_goal
            call drawtext
            PUSHI 144
            PUSHI SPLASH_YELLOW
            PUSHI splash_tip_cars
            call printcenter
            PUSHI 154
            PUSHI SPLASH_GREEN
            PUSHI splash_tip_score
            call printcenter
            PUSHI 166
            PUSHI SPLASH_WHITE
            PUSHI splash_names
            call printcenter
            PUSHI 176
            PUSHI SPLASH_YELLOW
            PUSHI splash_term
            call printcenter
            PUSHI 185
            PUSHI SPLASH_WHITE
            PUSHI splash_press_key
            call printcenter
            call present
            pop ax
            ret

; redrawscreen - redraws the whole game screen from the variables and shows it
; Parameters : none
; Registers changed : none
redrawscreen:
            call drawbackground
            call drawslots
            call drawcars
            call drawhud
            call drawfrog
            call present
            ret

; movelane - moves every car of one lane by one column and redraws the lane.
;            A car leaving one side of the screen comes back from the other.
; Parameters (pushed): lane number * 2 (offset into the lane tables)
; Registers changed : none
movelane:   push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            mov si, [bp+4]          ; si = lane * 2
            mov bx, si
            shl bx, 1
            shl bx, 1
            mov dx, [lane_direction+si]
            mov cx, CARS_PER_LANE
ml_car:     mov ax, [car_col+bx]
            add ax, dx
            cmp ax, 80
            jl ml_notright
            xor ax, ax              ; left the right edge: back to column 0
ml_notright:
            cmp ax, 0
            jge ml_store
            mov ax, 79              ; left the left edge: back to column 79
ml_store:   mov [car_col+bx], ax
            add bx, 2
            loop ml_car
            mov word [dirty], 1
            push si
            call drawlane
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 2

; checkcollision - is the frog touching a car?
; Parameters : none (reads frog_col, frog_row, lane and car tables)
; Returns : AX = 1 if the frog is hit, 0 if safe
; Registers changed : AX
; Idea: the frog stands on a lane only when frog_row equals that lane's row.
;       The gap between frog and car column decides if they overlap.
checkcollision:
            push bx
            push cx
            push dx
            push si
            xor si, si              ; si = lane * 2
            mov dx, LANE_COUNT
cc_lane:    mov ax, [lane_row+si]
            cmp ax, [frog_row]
            jne cc_nextlane
            mov bx, si
            shl bx, 1
            shl bx, 1
            mov cx, CARS_PER_LANE
cc_car:     mov ax, [frog_col]
            sub ax, [car_col+bx]    ; gap = frog column - car column
            cmp ax, -3
            jl cc_far               ; they overlap when gap is -3 .. 5
            cmp ax, 5
            jle cc_hit
            jmp cc_nextcar
cc_far:     cmp ax, -75             ; car wrapped round the right edge
            jle cc_hit
cc_nextcar: add bx, 2
            loop cc_car
cc_nextlane:
            add si, 2
            dec dx
            jnz cc_lane
            xor ax, ax
            jmp cc_done
cc_hit:     mov ax, 1
cc_done:    pop si
            pop dx
            pop cx
            pop bx
            ret

; resetfrog - puts the frog back at the start and restarts the 30 second clock
; Parameters : none
; Registers changed : none
resetfrog:  mov word [frog_col], 38
            mov word [frog_row], 21
            mov word [seconds_left], 30
            mov word [tick_in_second], 0
            ret

; losealife - takes one life, sends the frog back, ends the game at 0 lives
; Parameters : none
; Registers changed : none
losealife:  dec word [lives_left]
            call resetfrog
            cmp word [lives_left], 0
            jne ll_draw
            mov word [game_state], 1
ll_draw:    call redrawscreen
            ret

; levelup - all 3 slots are full: empty them and make every lane faster
; Parameters : none
; Registers changed : none
levelup:    push cx
            push si
            xor si, si
            mov cx, LANE_COUNT
lu_lane:    cmp word [lane_delay+si], 1     ; delay 1 is the fastest possible
            jbe lu_keep
            dec word [lane_delay+si]        ; one tick less per move = faster
lu_keep:    add si, 2
            loop lu_lane
            inc word [current_level]
            mov word [slot_filled], 0
            mov word [slot_filled+2], 0
            mov word [slot_filled+4], 0
            pop si
            pop cx
            ret

; landfrog - the frog reached an empty slot: +50 and the seconds left
; Parameters (pushed): slot number * 2
; Registers changed : none
landfrog:   push bp
            mov bp, sp
            push ax
            push si
            mov si, [bp+4]
            mov word [slot_filled+si], 1
            inc word [frogs_home]
            mov ax, [seconds_left]
            add ax, 50              ; 50 points plus the time left
            add [player_score], ax
            call resetfrog
            mov ax, [slot_filled]
            and ax, [slot_filled+2]
            and ax, [slot_filled+4]
            jz lf_draw
            call levelup
lf_draw:    call redrawscreen
            pop si
            pop ax
            pop bp
            ret 2

; findslot - which home slot is the frog fully inside?
; Parameters (pushed): frog column to test
; Returns : AX = slot number * 2 (0, 2 or 4), or -1 if it is not inside a slot
; Registers changed : AX
findslot:   push bp
            mov bp, sp
            push bx
            push cx
            push si
            xor si, si
            mov cx, SLOT_COUNT
fs_next:    mov bx, [bp+4]
            sub bx, [slot_col+si]
            cmp bx, 0
            jl fs_skip
            cmp bx, 4               ; slot is 8 wide, frog is 4 wide
            jg fs_skip
            mov ax, si
            jmp fs_done
fs_skip:    add si, 2
            loop fs_next
            mov ax, -1
fs_done:    pop si
            pop cx
            pop bx
            pop bp
            ret 2

; movefrog - moves the frog one step if the new place is allowed
; Parameters (pushed in this order): columns to move (dx), rows to move (dy)
; Registers changed : none
movefrog:   push bp
            mov bp, sp
            push ax
            push bx
            push si
            mov ax, [frog_col]
            add ax, [bp+6]
            mov bx, [frog_row]
            add bx, [bp+4]
            cmp ax, 0
            jl mf_done
            cmp ax, 76              ; frog is 4 wide: last column is 76
            jg mf_done
            cmp bx, 21
            jg mf_done
            cmp bx, 3               ; row 3 is the home row
            jne mf_walk
            push ax                 ; only an empty slot can be entered
            call findslot
            cmp ax, -1
            je mf_done
            mov si, ax
            cmp word [slot_filled+si], 0
            jne mf_done
            push si
            call landfrog
            jmp mf_done
mf_walk:    mov [frog_col], ax
            mov [frog_row], bx
            call redrawscreen
            call checkcollision
            test ax, ax
            jz mf_done
            call losealife          ; walked into a car
mf_done:    pop si
            pop bx
            pop ax
            pop bp
            ret 4

; handlekey - reacts to one key (scan code). Called from the keyboard ISR.
; Parameters (pushed): scan code
; Registers changed : none
handlekey:  push bp
            mov bp, sp
            push ax
            mov ax, [bp+4]
            cmp ax, 0x01
            je hk_esc
            cmp ax, 0x48
            je hk_up
            cmp ax, 0x50
            je hk_down
            cmp ax, 0x4B
            je hk_left
            cmp ax, 0x4D
            je hk_right
            jmp hk_done
hk_esc:     mov word [paused], 1
            mov word [exit_asked], 1
            jmp hk_done
hk_up:      PUSHI 0
            PUSHI -2
            call movefrog
            jmp hk_done
hk_down:    PUSHI 0
            PUSHI 2
            call movefrog
            jmp hk_done
hk_left:    PUSHI -3
            PUSHI 0
            call movefrog
            jmp hk_done
hk_right:   PUSHI 3
            PUSHI 0
            call movefrog
hk_done:    pop ax
            pop bp
            ret 2

; gametick - one clock tick of game time: moves lanes, counts seconds
; Parameters : none
; Registers changed : none
gametick:   push ax
            push cx
            push si
            xor si, si              ; si = lane * 2
            mov cx, LANE_COUNT
gt_lane:    inc word [lane_wait+si]
            mov ax, [lane_wait+si]
            cmp ax, [lane_delay+si]
            jb gt_next
            mov word [lane_wait+si], 0
            push si
            call movelane
gt_next:    add si, 2
            loop gt_lane
            inc word [tick_in_second]
            cmp word [tick_in_second], 18
            jb gt_frog
            mov word [tick_in_second], 0
            dec word [seconds_left]
            jnz gt_showtime
            call losealife          ; time ran out: lose a life
            jmp gt_done
gt_showtime:
            mov word [dirty], 1
            call drawhud
gt_frog:    call drawfrog           ; a moving lane may have wiped the frog
            call checkcollision     ; a car may have driven into the frog
            test ax, ax
            jz gt_show
            call losealife
gt_show:    cmp word [dirty], 0     ; show the hidden screen only if it changed
            je gt_done
            call present
gt_done:    pop si
            pop cx
            pop ax
            ret

; hookvectors - saves the original int 8 / int 9 vectors and installs ours
; Parameters : none
; Registers changed : none
; The interrupt vector table (IVT) starts at 0000:0000, 4 bytes per vector:
; offset first, then segment. int 8 lives at 8*4, int 9 at 9*4.
hookvectors:
            push ax
            push es
            xor ax, ax
            mov es, ax              ; es = segment of the IVT
            cli
            mov ax, [es:9*4]
            mov [old_kb], ax
            mov ax, [es:9*4+2]
            mov [old_kb+2], ax
            mov word [es:9*4], kbisr
            mov [es:9*4+2], cs
            mov ax, [es:8*4]
            mov [old_timer], ax
            mov ax, [es:8*4+2]
            mov [old_timer+2], ax
            mov word [es:8*4], timerisr
            mov [es:8*4+2], cs
            sti
            pop es
            pop ax
            ret

; unhookvectors - puts the original int 8 / int 9 vectors back
; Parameters : none
; Registers changed : none
unhookvectors:
            push ax
            push es
            xor ax, ax
            mov es, ax
            cli
            mov ax, [old_kb]
            mov [es:9*4], ax
            mov ax, [old_kb+2]
            mov [es:9*4+2], ax
            mov ax, [old_timer]
            mov [es:8*4], ax
            mov ax, [old_timer+2]
            mov [es:8*4+2], ax
            sti
            pop es
            pop ax
            ret

; kbisr - our keyboard interrupt service routine (int 9, Part A)
; Normal play : reads the scan code from port 0x60, sends the end-of-interrupt
;               signal to the PIC and lets handlekey react (arrows / ESC).
; While paused: the key is passed on to the original BIOS routine so that
;               int 16h can read the Y / N answer.
; Registers changed : none (every register is saved and restored)
kbisr:      push ax
            push bx
            push cx
            push dx
            push si
            push di
            push bp
            push ds
            push es
            mov ax, cs
            mov ds, ax
            cmp word [paused], 0
            jne kb_chain            ; paused: hand the key to the BIOS
            in al, 0x60             ; al = scan code of the key
            mov bl, al
            in al, 0x61             ; acknowledge the keyboard (older PCs)
            or al, 0x80
            out 0x61, al
            and al, 0x7F
            out 0x61, al
            mov al, 0x20            ; end of interrupt for the PIC
            out 0x20, al
            test bl, 0x80           ; top bit set = key released: ignore
            jnz kb_done
            cmp word [game_state], 0
            jne kb_done
            xor bh, bh
            push bx                 ; parameter: the scan code
            call handlekey
kb_done:    pop es
            pop ds
            pop bp
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            iret
kb_chain:   pop es
            pop ds
            pop bp
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            jmp far [cs:old_kb]

; timerisr - our timer interrupt service routine (int 8, Part C)
; Runs 18.2 times a second. While the game is running (not paused, not over)
; it calls gametick: lanes move and the crossing timer counts down.
; Then it jumps to the original int 8 routine, which keeps the BIOS clock
; going and sends the end-of-interrupt signal itself.
; Registers changed : none (every register is saved and restored)
timerisr:   push ax
            push bx
            push cx
            push dx
            push si
            push di
            push bp
            push ds
            push es
            mov ax, cs
            mov ds, ax
            cmp word [paused], 0
            jne tm_chain            ; paused: the game stands still
            cmp word [game_state], 0
            jne tm_chain
            call gametick
tm_chain:   pop es
            pop ds
            pop bp
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            jmp far [cs:old_timer]


; confirmexit - asks "Are you sure you want to exit the game?" (Part B)
; The game is already paused (the keyboard ISR set paused when ESC came).
; The answer is read with the BIOS keyboard software interrupt int 16h.
;   Y : game_state = 2, the game ends and the score is shown
;   N : the game screen comes back and the game goes on
; Parameters : none
; Registers changed : none
confirmexit:
            push ax
            PUSHI 9
            PUSHI 8
            PUSHI 7
            PUSHI 64
            PUSHI BLACK
            call fillrect
            PUSHI 8
            PUSHI 9
            PUSHI 64
            PUSHI 7
            PUSHI YELLOW
            call drawbox
            PUSHI 88
            PUSHI WHITE
            PUSHI sure_text
            call printcenter
            PUSHI 104
            PUSHI LIGHTGREEN
            PUSHI sure_keys
            call printcenter
            call present
            call flushkeys
ce_wait:    xor ah, ah
            int 0x16
            cmp al, 'y'
            je ce_yes
            cmp al, 'Y'
            je ce_yes
            cmp al, 'n'
            je ce_no
            cmp al, 'N'
            je ce_no
            jmp ce_wait
ce_yes:     mov word [game_state], 2
            mov word [exit_asked], 0
            jmp ce_done             ; the game stays paused until it is over
ce_no:      call flushkeys
            mov word [exit_asked], 0
            call redrawscreen
            mov word [paused], 0
ce_done:    pop ax
            ret

; gameloop - the main program just waits; the two ISRs run the game
; Returns when game_state is not 0 (out of lives, or exit confirmed)
; Parameters : none
; Registers changed : none
gameloop:
gl_wait:    cmp word [exit_asked], 0
            jne gl_ask
            cmp word [game_state], 0
            je gl_idle
            ret
gl_idle:    hlt                     ; sleep until the next interrupt arrives
            jmp gl_wait
gl_ask:     call confirmexit
            jmp gl_wait

; flushkeys - throws away any keys waiting in the keyboard buffer
; Parameters : none
; Registers changed : none
flushkeys:  push ax
fk_again:   mov ah, 1
            int 0x16
            jz fk_done
            xor ah, ah
            int 0x16
            jmp fk_again
fk_done:    pop ax
            ret

; gameoverscreen - big, bold GAME OVER. Waits for a key.
; Parameters : none
; Registers changed : none
gameoverscreen:
            push ax
            call clrscr
            call border
            PUSHI 164               ; dark red shadow first, bright red on top
            PUSHI 28
            PUSHI RED
            PUSHI 7
            PUSHI word_game
            call centertext
            PUSHI 160
            PUSHI 24
            PUSHI LIGHTRED
            PUSHI 7
            PUSHI word_game
            call centertext
            PUSHI 164
            PUSHI 92
            PUSHI RED
            PUSHI 7
            PUSHI word_over
            call centertext
            PUSHI 160
            PUSHI 88
            PUSHI LIGHTRED
            PUSHI 7
            PUSHI word_over
            call centertext
            PUSHI 148
            PUSHI YELLOW
            PUSHI over_line1
            call printcenter
            PUSHI 172
            PUSHI WHITE
            PUSHI over_press
            call printcenter
            call present
            call flushkeys
            call waitkey
            pop ax
            ret

; resultsscreen - final score and statistics with pictures, then asks what
;                 to do next (home screen or exit)
; Parameters : none
; Returns : AX = 1 to go back to the home screen, 0 to exit to DOS
; Registers changed : AX
resultsscreen:
            call clrscr
            call border
            PUSHI 160
            PUSHI 16
            PUSHI YELLOW
            PUSHI 2
            PUSHI res_title
            call centertext
            PUSHI 24                ; trophy on the left (3 times bigger)
            PUSHI 44
            PUSHI 12
            PUSHI 14
            PUSHI trophy_gfx
            PUSHI 3
            call drawsprite
            PUSHI 256               ; frog on the right (2 times bigger)
            PUSHI 48
            PUSHI 16
            PUSHI 16
            PUSHI frog_gfx
            PUSHI 2
            call drawsprite
            PUSHI 22
            PUSHI 5
            PUSHI 36
            PUSHI 9
            PUSHI YELLOW
            call drawbox
            PUSHI 100
            PUSHI 52
            PUSHI WHITE
            PUSHI 1
            PUSHI res_score
            call drawtext
            PUSHI 180
            PUSHI 52
            PUSHI YELLOW
            push word [player_score]
            PUSHI 4
            call printnum
            PUSHI 100
            PUSHI 68
            PUSHI WHITE
            PUSHI 1
            PUSHI res_level
            call drawtext
            PUSHI 180
            PUSHI 68
            PUSHI YELLOW
            push word [current_level]
            PUSHI 4
            call printnum
            PUSHI 100
            PUSHI 84
            PUSHI WHITE
            PUSHI 1
            PUSHI res_frogs
            call drawtext
            PUSHI 180
            PUSHI 84
            PUSHI YELLOW
            push word [frogs_home]
            PUSHI 4
            call printnum
            PUSHI 100
            PUSHI 100
            PUSHI WHITE
            PUSHI 1
            PUSHI res_best
            call drawtext
            PUSHI 180
            PUSHI 100
            PUSHI YELLOW
            push word [best_score]
            PUSHI 4
            call printnum
            cmp word [game_state], 2
            jne rs_buttons
            jmp rs_onlyexit
rs_buttons:
            ; ---- left button: ENTER = home screen (green frame) ----
            PUSHI 6
            PUSHI 14
            PUSHI 32
            PUSHI 8
            PUSHI LIGHTGREEN
            call drawbox
            PUSHI 88
            PUSHI 124
            PUSHI YELLOW
            PUSHI 1
            PUSHI btn_enter
            call centertext
            PUSHI 88
            PUSHI 140
            PUSHI WHITE
            PUSHI 1
            PUSHI btn_home1
            call centertext
            PUSHI 88
            PUSHI 150
            PUSHI WHITE
            PUSHI 1
            PUSHI btn_home2
            call centertext
            ; ---- right button: ESC = exit (brown frame) ----
            PUSHI 42
            PUSHI 14
            PUSHI 32
            PUSHI 8
            PUSHI BROWN
            call drawbox
            PUSHI 232
            PUSHI 124
            PUSHI YELLOW
            PUSHI 1
            PUSHI btn_esc
            call centertext
            PUSHI 232
            PUSHI 140
            PUSHI WHITE
            PUSHI 1
            PUSHI btn_exit1
            call centertext
            PUSHI 232
            PUSHI 150
            PUSHI WHITE
            PUSHI 1
            PUSHI btn_exit2
            call centertext
            call present
            call flushkeys
rs_wait:    xor ah, ah
            int 0x16
            cmp ah, 0x1C
            je rs_again
            cmp ah, 0x01
            je rs_exit
            jmp rs_wait
rs_again:   mov ax, 1
            ret
rs_exit:    xor ax, ax
            ret
rs_onlyexit:
            PUSHI 136
            PUSHI YELLOW
            PUSHI res_exit_only
            call printcenter
            call present
            call flushkeys
            call waitkey
            xor ax, ax
            ret

; endscreen - after the game: GAME OVER (only if the lives ran out), then the
;             results with the final score
; Parameters : none
; Returns : AX = 1 to play again, 0 to exit
; Registers changed : AX
endscreen:  mov ax, [player_score]
            cmp ax, [best_score]
            jbe es_show
            mov [best_score], ax
es_show:    cmp word [game_state], 1
            jne es_results
            call gameoverscreen
es_results: call resultsscreen
            ret

; runprogram - intro, game, end screens; repeats if the player asks
; Parameters : none
; Registers changed : AX
runprogram:
rp_again:   call initgame
            call splashscreen
            call waitkey
            call redrawscreen
            call hookvectors
            call gameloop
            call unhookvectors
            call endscreen
            cmp ax, 1
            je rp_again
            ret

; waitkey - waits for any key press (BIOS keyboard service, int 16h)
; Parameters : none
; Registers changed : none
waitkey:    push ax
            xor ah, ah
            int 0x16
            pop ax
            ret

; restorescreen - switches back to the normal text mode 3 (80 x 25), which
;                 also clears the screen
; Parameters : none
; Registers changed : none
restorescreen:
            push ax
            mov ax, 0x0003
            int 0x10
            pop ax
            ret

; exitprogram - gives control back to DOS (does not return)
; Parameters : none
; Registers changed : AX (program ends here)
exitprogram:
            mov ax, 0x4c00
            int 0x21

;main 
start:      call buildgraphics
            call setgraphicsmode
            call runprogram
            call restorescreen
            call exitprogram
