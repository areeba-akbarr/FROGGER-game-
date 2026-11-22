; ==========================================================================
; FROGGER  -  COAL Project (Option 3)           PHASE III: Interrupts
; Fall 2026  |  8088 Assembly  |  NASM  |  runs in DOSBox as a .COM file
;
; Build:  nasm frogger.asm -f bin -o frogger.com
; Run:    frogger.com   (intro screen, press a key, then play)
; Keys:   arrow keys move the frog,  ESC asks "Are you sure?"  (Y / N)
;
; PHASE III - how the game runs now (no more polling):
;   Part A  keyboard ISR (int 9)  : reads the scan code from port 0x60, moves
;                                   the frog on arrow keys, ESC pauses the game
;   Part B  software interrupts   : int 16h reads the Y / N answer, int 10h
;                                   hides the cursor, int 21h ends the program
;                                   intro screen + end screen with the score
;   Part C  timer ISR (int 8)     : 18.2 times a second it moves the lanes and
;                                   counts down the 30 second crossing timer
; Both original vectors (int 8 and int 9) are saved, our ISRs are chained to
; the old ones where needed, and the originals are restored before the
; program ends.
;
; SCREEN MAP (text mode 80x25, video memory at 0xB800)
; Every "game row" is 2 text rows tall, so one frog step = 2 text rows.
;
;   text row  0      HUD   : SCORE / LIVES / title / TIME
;   text rows 1-4    HOME  : river with 3 green lily-pad slots on rows 3-4
;   text rows 5-10   3 car lanes  (lane 0,1,2 = tops at rows 5,7,9)
;   text rows 11-14  MEDIAN: safe strip (purple)
;   text rows 15-20  3 car lanes  (lane 3,4,5 = tops at rows 15,17,19)
;   text rows 21-23  START : safe strip, frog sits on rows 21-22
;   text row  24     FOOTER: the controls
;
; Lane 0 is the lane closest to home (fastest), lane 5 is closest to start.
; ==========================================================================

[org 0x0100]
        jmp start

; ---------------------------- constants -----------------------------------
HUD_COLOR            equ 0x1F            ; white on blue
HUD_NUMBER_COLOR     equ 0x1E            ; yellow on blue
HOME_COLOR           equ 0x1F            ; white on blue (the river)
SAFE_COLOR           equ 0x5F            ; white on purple
ROAD_CELL            equ 0x08FA          ; road: dark grey dot on black
HEART_CELL           equ 0x1C03          ; red heart on blue (HUD)
LANE_COUNT           equ 6               ; total car lanes
CARS_PER_LANE        equ 4               ; cars in each lane

; The 8088 cannot push an immediate value, so this macro does
; "mov ax, value" + "push ax". The function using it must save AX.
%macro PUSHI 1
        mov ax, %1
        push ax
%endmacro

; ------------------------------ game state --------------------------------
player_score:      dw 0
lives_left:      dw 3
seconds_left:   dw 30               ; seconds left for this crossing
frog_col:      dw 38               ; frog left column (frog is 4 wide)
frog_row:      dw 21               ; frog top text row (frog is 2 tall)
current_level: dw 1                ; goes up every time all 3 slots are filled
game_state:    dw 0                ; 0 = playing, 1 = out of lives, 2 = player confirmed exit
paused:        dw 0                ; 1 = game is paused (ESC pressed), the timer stops
exit_asked:    dw 0                ; 1 = ESC was pressed, the Y / N question is due
old_kb:        dw 0, 0             ; original int 9 vector  (offset, segment)
old_timer:     dw 0, 0             ; original int 8 vector  (offset, segment)
tick_in_second: dw 0               ; ticks counted towards one second (18 ticks)
slot_col:      dw 12, 36, 60       ; left column of each home slot
slot_filled:   dw 0, 0, 0          ; 1 when that slot already holds a frog
frogs_home:    dw 0                ; frogs that reached home in this game
best_score:    dw 0                ; best score since the program started

; ------------------------------ strings -----------------------------------
score_label:   db 'SCORE', 0
lives_label:   db 'LIVES', 0
time_label:    db 'TIME', 0
title_text:   db 'FROGGER', 0
; car sprites: 6 characters for the top row, then 6 for the bottom row.
; 0xDB full block, 0xDC lower half, 0xDF upper half (wheel arch),
; 0xB1 hatch (window), 0xDD / 0xDE = half block for the nose
car_facing_right:   db 0x20,0xDC,0xB1,0xB1,0xDC,0x20, 0xDB,0xDF,0xDB,0xDB,0xDF,0xDD
car_facing_left:    db 0x20,0xDC,0xB1,0xB1,0xDC,0x20, 0xDE,0xDF,0xDB,0xDB,0xDF,0xDB
; frog picture: 4 cells wide, 2 rows tall. Each word = colour (high byte) and
; character (low byte), so every cell has its own colours.
; 0xDB full block, 0xDC lower half, 0xDF upper half, 0xFE small square (eye).
frog_cells: dw 0x0ADB, 0x0FFE, 0x0FFE, 0x0ADB   ; top row:    green arms, white eyes on black
            dw 0x02DC, 0x0ADF, 0x0ADF, 0x02DC   ; bottom row: dark green feet, bright green chin
footer_text: db 'ARROW KEYS : MOVE      |      ESC : PAUSE / QUIT', 0
level_label: db 'LEVEL', 0
over_line1: db 'THE CARS WON THIS TIME!', 0
over_press: db 'PRESS ANY KEY', 0
res_title:  db 'F I N A L   R E S U L T S', 0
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

; ---------------------- pictures for the results screen -------------
; Each picture is a list of text rows ending with an empty row. The block
; characters are 0xDB (full), 0xDF (upper half) and 0xDC (lower half).
; trophy (11 wide, 7 tall)
pic_trophy:  db 0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0      ; ###########
             db 0xDB,0x20,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0x20,0xDB,0      ; #.#######.#
             db 0xDB,0x20,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0x20,0xDB,0      ; #.#######.#
             db 0x20,0xDF,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDF,0x20,0      ; .^#######^.
             db 0x20,0x20,0x20,0xDF,0xDB,0xDB,0xDB,0xDF,0x20,0x20,0x20,0      ; ...^###^...
             db 0x20,0x20,0x20,0x20,0xDB,0xDB,0xDB,0x20,0x20,0x20,0x20,0      ; ....###....
             db 0x20,0x20,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0x20,0x20,0      ; ..#######..
            db 0                        ; empty line = end of picture
; frog (11 wide, 6 tall)
pic_frog:    db 0x20,0x20,0xDB,0xDB,0x20,0x20,0x20,0xDB,0xDB,0x20,0x20,0      ; ..##...##..
             db 0x20,0xDB,0x6F,0x6F,0xDB,0xDB,0xDB,0x6F,0x6F,0xDB,0x20,0      ; .#oo###oo#.
             db 0x20,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0x20,0      ; .#########.
             db 0x20,0x20,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0xDB,0x20,0x20,0      ; ..#######..
             db 0x20,0xDB,0xDB,0x20,0xDB,0xDB,0xDB,0x20,0xDB,0xDB,0x20,0      ; .##.###.##.
             db 0xDB,0xDB,0x20,0x20,0x20,0x20,0x20,0x20,0x20,0xDB,0xDB,0      ; ##.......##
            db 0                        ; empty line = end of picture
home_label:  db 'H O M E', 0
safe_label:  db 'S A F E   Z O N E', 0

; ---------------------------- splash screen data --------------------------
; Big letters: each glyph is 5 rows, one byte per row. The left-most pixel
; is bit 7. Every pixel is drawn 2 columns wide. A word is a list of glyph
; numbers that ends with 0xFF.
big_letter_shapes:     db 0xE0,0x80,0xC0,0x80,0x80     ; glyph 0 = F
            db 0xC0,0xA0,0xC0,0xA0,0xA0     ; glyph 1 = R
            db 0xE0,0xA0,0xA0,0xA0,0xE0     ; glyph 2 = O
            db 0xE0,0x80,0xA0,0xA0,0xE0     ; glyph 3 = G
            db 0xE0,0x80,0xC0,0x80,0xE0     ; glyph 4 = E
title_letter_order:   db 0, 1, 2, 3, 3, 4, 1, 0xFF      ; F R O G G E R

; wider letters (4 pixels) for the GAME OVER screen
over_letter_shapes:     db 0x70,0x80,0xB0,0x90,0x70     ; glyph 0 = G
            db 0x60,0x90,0xF0,0x90,0x90     ; glyph 1 = A
            db 0x90,0xF0,0xF0,0x90,0x90     ; glyph 2 = M
            db 0xF0,0x80,0xE0,0x80,0xF0     ; glyph 3 = E
            db 0x60,0x90,0x90,0x90,0x60     ; glyph 4 = O
            db 0x90,0x90,0x90,0x60,0x60     ; glyph 5 = V
            db 0xE0,0x90,0xE0,0xA0,0x90     ; glyph 6 = R
word_game:  db 0, 1, 2, 3, 0xFF             ; G A M E
word_over:  db 4, 5, 3, 6, 0xFF             ; O V E R
SPLASH_GREEN         equ 0x0A            ; light green on black
SPLASH_YELLOW        equ 0x0E            ; yellow on black
SPLASH_BLUE          equ 0x09            ; light blue on black
SPLASH_WHITE         equ 0x0F            ; bright white on black
SPLASH_BROWN         equ 0x06            ; brown on black

; text shown on the splash screen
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

; ---------------------- rectangle tables (data driven) --------------------
; each entry: top row, left col, height, width, cell (attribute<<8 | char)
background_table:    dw 0,  0, 1, 80, 0x1F20     ; HUD bar (white on blue)
            dw 1,  0, 4, 80, 0x197E     ; river (waves on blue)
            dw 5,  0, 6, 80, ROAD_CELL  ; upper road (3 lanes)
            dw 11, 0, 4, 80, 0x5020     ; median (solid purple)
            dw 15, 0, 6, 80, ROAD_CELL  ; lower road (3 lanes)
            dw 21, 0, 3, 80, 0x5020     ; start strip (solid purple)
            dw 24, 0, 1, 80, 0x0720     ; footer bar (black)
background_table_end:
BACKGROUND_COUNT     equ (background_table_end - background_table) / 10

slot_table:  dw 3, 12, 2, 8, 0x2AB0      ; home slot 1 (green lily pad)
            dw 3, 36, 2, 8, 0x2AB0      ; home slot 2
            dw 3, 60, 2, 8, 0x2AB0      ; home slot 3
slot_table_end:
SLOT_COUNT           equ (slot_table_end - slot_table) / 10

; ------------------------------ lane tables -------------------------------
; one word per lane, lane 0 = nearest home
lane_row:    dw 5, 7, 9, 15, 17, 19          ; top text row of each lane
lane_direction:    dw 1, -1, 1, -1, 1, -1          ; +1 right, -1 left (neighbours differ)
lane_color:   dw 0x0C, 0x0E, 0x0B, 0x0D, 0x0F, 0x09   ; car colour per lane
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

; ==========================================================================
; initgame - puts the game state variables at their starting values
; Parameters : none
; Registers changed : none
; ==========================================================================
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
            cld
            mov si, car_start_col   ; cars go back to their start columns
            mov di, car_col
            mov cx, CAR_TOTAL
            rep movsw
            mov si, lane_speed      ; copy the starting delays
            mov di, lane_delay
            mov cx, LANE_COUNT
            rep movsw
            xor ax, ax              ; clear the lane wait counters
            mov di, lane_wait
            mov cx, LANE_COUNT
            rep stosw
            mov di, slot_filled     ; all home slots empty
            mov cx, SLOT_COUNT
            rep stosw
            pop di
            pop si
            pop cx
            pop ax
            ret

; ==========================================================================
; clrscr - clears the whole screen (space, normal attribute)
; Parameters : none
; Registers changed : none (ES, AX, CX, DI saved and restored)
; ==========================================================================
clrscr:     push es
            push ax
            push cx
            push di
            mov ax, 0xb800
            mov es, ax              ; point es to video memory
            xor di, di              ; start at top left
            mov ax, 0x0720          ; space, light grey on black
            mov cx, 2000            ; 80*25 screen cells
            cld
            rep stosw
            pop di
            pop cx
            pop ax
            pop es
            ret

; ==========================================================================
; fillrect - fills a rectangle of screen cells with one char+attribute word
; Parameters (pushed in this order): top row, left col, height, width, cell
; Registers changed : none
; ==========================================================================
fillrect:   push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov al, 80
            mul byte [bp+12]        ; ax = top * 80
            add ax, [bp+10]         ; add left column
            shl ax, 1               ; cells are 2 bytes
            mov bx, ax              ; bx = byte offset of current row start
            mov dx, [bp+8]          ; dx = rows left to fill
            mov ax, [bp+4]          ; ax = cell to store
            cld
fr_row:     mov di, bx
            mov cx, [bp+6]          ; width in cells
            rep stosw
            add bx, 160             ; next screen row (80 cells * 2 bytes)
            dec dx
            jnz fr_row
            pop es
            pop di
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; ==========================================================================
; drawrects - draws every rectangle listed in a table using fillrect
; Parameters (pushed in this order): offset of table, number of entries
; Registers changed : none
; ==========================================================================
drawrects:  push bp
            mov bp, sp
            push bx
            push cx
            mov bx, [bp+6]          ; bx = table address
            mov cx, [bp+4]          ; cx = number of entries
dr_next:    push word [bx]          ; top
            push word [bx+2]        ; left
            push word [bx+4]        ; height
            push word [bx+6]        ; width
            push word [bx+8]        ; cell
            call fillrect
            add bx, 10              ; next table entry (5 words)
            loop dr_next
            pop cx
            pop bx
            pop bp
            ret 4

; ==========================================================================
; printstr - prints a zero-terminated string at a screen position
; Parameters (pushed in this order): x (column), y (row), attribute,
;            offset of string
; Registers changed : none
; ==========================================================================
printstr:   push bp
            mov bp, sp
            push ax
            push si
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov al, 80
            mul byte [bp+8]         ; ax = y * 80
            add ax, [bp+10]         ; add x
            shl ax, 1
            mov di, ax              ; di = screen offset
            mov si, [bp+4]          ; si = string
            mov ah, [bp+6]          ; ah = attribute
            cld
ps_next:    lodsb                   ; al = next character
            test al, al             ; zero marks the end
            jz ps_done
            stosw                   ; write char + attribute
            jmp ps_next
ps_done:    pop es
            pop di
            pop si
            pop ax
            pop bp
            ret 8

; ==========================================================================
; printnum - prints a decimal number with leading zeros (fixed width)
; Parameters (pushed in this order): x, y, attribute, number, width
; Registers changed : none
; Note: if the number needs more digits than width, the top digits are lost
; ==========================================================================
printnum:   push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov al, 80
            mul byte [bp+10]        ; ax = y * 80
            add ax, [bp+12]         ; add x
            shl ax, 1
            mov di, ax
            mov ax, [bp+6]          ; ax = number
            mov bx, 10              ; divide by 10
            mov cx, [bp+4]          ; one loop per digit
pn_div:     xor dx, dx
            div bx                  ; remainder = right-most digit
            add dl, 0x30            ; turn digit into ASCII
            push dx                 ; stack reverses the order for us
            loop pn_div
            mov cx, [bp+4]
pn_out:     pop dx                  ; left-most digit comes out first
            mov dh, [bp+8]          ; attach attribute
            mov [es:di], dx
            add di, 2
            loop pn_out
            pop es
            pop di
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; ==========================================================================
; hidecursor - moves the blinking cursor below the screen so it is invisible
; Parameters : none
; Registers changed : none
; ==========================================================================
hidecursor: push ax
            push bx
            push dx
            mov ah, 2               ; BIOS video: set cursor position
            xor bh, bh              ; page 0
            mov dx, 0x1900          ; row 25 (outside the screen), col 0
            int 0x10
            pop dx
            pop bx
            pop ax
            ret

; ==========================================================================
; drawbackground - draws HUD bar, home band, roads, median, start strip
;                  and the "HOME" and "SAFE ZONE" labels
; Parameters : none
; Registers changed : none
; ==========================================================================
drawbackground:
            push ax
            PUSHI background_table
            PUSHI BACKGROUND_COUNT
            call drawrects
            PUSHI 2                 ; "HOME" label, centred on row 2
            PUSHI HOME_COLOR
            PUSHI home_label
            call printcenter
            PUSHI 12                ; "SAFE ZONE" label, centred in the median
            PUSHI SAFE_COLOR
            PUSHI safe_label
            call printcenter
            PUSHI 24                ; controls on the black footer bar
            PUSHI 0x0F
            PUSHI footer_text
            call printcenter
            pop ax
            ret

; ==========================================================================
; drawslots - draws the 3 home slots, with a frog inside each filled slot
; Parameters : none (reads slot_col and slot_filled)
; Registers changed : none
; ==========================================================================
drawslots:  push ax
            push cx
            push si
            PUSHI slot_table
            PUSHI SLOT_COUNT
            call drawrects          ; empty black slots first
            xor si, si              ; si = slot * 2
            mov cx, SLOT_COUNT
ds_next:    cmp word [slot_filled+si], 0
            je ds_skip
            mov ax, [slot_col+si]
            add ax, 2               ; frog sits in the middle of the slot
            push ax
            PUSHI 3
            call drawfrogat
ds_skip:    add si, 2
            loop ds_next
            pop si
            pop cx
            pop ax
            ret

; ==========================================================================
; drawcar - draws one car (6 wide, 2 rows tall) facing its direction.
;            A car near the right edge continues on the left edge.
; Parameters (pushed in this order): x, y (top row), attribute,
;            direction (1 = right, -1 = left)
; Registers changed : none
; ==========================================================================
drawcar:    push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov al, 80
            mul byte [bp+8]         ; ax = y * 80
            shl ax, 1
            mov dx, ax              ; dx = byte offset of the car's top row
            mov si, car_facing_right        ; assume moving right
            cmp word [bp+4], 1
            je dcar_go
            mov si, car_facing_left         ; otherwise use the left-facing sprite
dcar_go:    mov bx, [bp+10]         ; bx = column of the next character
            mov ah, [bp+6]          ; ah = colour of the car
            mov cx, 6               ; the car is 6 characters wide
            cld
dcar_cell:  lodsb                   ; al = next character of the sprite
            mov di, bx
            shl di, 1
            add di, dx              ; di = screen offset of this column
            mov [es:di], ax         ; top row of the car
            mov al, [si+5]          ; bottom character of the same column
            mov [es:di+160], ax     ; bottom row of the car
            inc bx
            cmp bx, 80              ; past the right edge? start again at 0
            jb dcar_next
            xor bx, bx
dcar_next:  loop dcar_cell
            pop es
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 8

; ==========================================================================
; drawlane - clears one lane and draws its 4 cars
; Parameters (pushed): lane number * 2 (offset into the lane tables)
; Registers changed : none
; ==========================================================================
drawlane:   push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push si
            mov si, [bp+4]          ; si = lane * 2
            push word [lane_row+si] ; wipe the 2 rows of this lane
            PUSHI 0
            PUSHI 2
            PUSHI 80
            PUSHI ROAD_CELL
            call fillrect
            mov bx, si
            shl bx, 1
            shl bx, 1               ; bx = lane * 8 = offset of its first car
            mov cx, CARS_PER_LANE
dl_car:     push word [car_col+bx]
            push word [lane_row+si]
            push word [lane_color+si]
            push word [lane_direction+si]
            call drawcar
            add bx, 2
            loop dl_car
            pop si
            pop cx
            pop bx
            pop ax
            pop bp
            ret 2

; ==========================================================================
; drawcars - draws all cars of all 6 lanes
; Parameters : none
; Registers changed : none
; ==========================================================================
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

; ==========================================================================
; drawfrogat - draws the frog picture (frog_cells) at any screen position
; Parameters (pushed in this order): x (column), y (top row)
; Registers changed : none
; ==========================================================================
drawfrogat: push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov al, 80
            mul byte [bp+4]         ; ax = y * 80
            add ax, [bp+6]          ; add x
            shl ax, 1
            mov di, ax              ; di = screen offset of the top-left cell
            xor bx, bx              ; bx = offset inside frog_cells
            mov cx, 4               ; 4 cells per row
daf_cell:   mov ax, [frog_cells+bx]
            mov [es:di], ax         ; top row
            mov ax, [frog_cells+8+bx]
            mov [es:di+160], ax     ; bottom row
            add bx, 2
            add di, 2
            loop daf_cell
            pop es
            pop di
            pop cx
            pop bx
            pop ax
            pop bp
            ret 4

; ==========================================================================
; drawfrog - draws the frog (4 wide, 2 tall) at frog_col, frog_row
; Parameters : none (reads frog_col and frog_row)
; Registers changed : none
; ==========================================================================
drawfrog:   push word [frog_col]
            push word [frog_row]
            call drawfrogat
            ret

; ==========================================================================
; drawhearts - draws the lives as red hearts in the HUD (3 places)
; Parameters : none (reads lives_left)
; Registers changed : none
; ==========================================================================
drawhearts: push ax
            push bx
            push cx
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov di, 48              ; row 0, column 24 (2 bytes per cell)
            mov bx, [lives_left]
            mov cx, 3               ; room for 3 hearts
dh_next:    mov ax, HEART_CELL
            cmp bx, 0
            jg dh_put               ; a life is left: draw a heart
            mov ax, 0x1F20          ; otherwise a blank cell
dh_put:     mov [es:di], ax
            add di, 4               ; hearts are 2 columns apart
            dec bx
            loop dh_next
            pop es
            pop di
            pop cx
            pop bx
            pop ax
            ret

; ==========================================================================
; drawhud - draws row 0: score, lives, level, title and time
; Parameters : none (reads player_score, lives_left, current_level, seconds_left)
; Registers changed : none
; ==========================================================================
drawhud:    push ax
            PUSHI 1                 ; "SCORE"
            PUSHI 0
            PUSHI HUD_COLOR
            PUSHI score_label
            call printstr
            PUSHI 7                 ; score value, 4 digits
            PUSHI 0
            PUSHI HUD_NUMBER_COLOR
            push word [player_score]
            PUSHI 5
            call printnum
            PUSHI 18                ; "LIVES"
            PUSHI 0
            PUSHI HUD_COLOR
            PUSHI lives_label
            call printstr
            call drawhearts         ; one heart for every life left
            PUSHI 30                ; "LEVEL"
            PUSHI 0
            PUSHI HUD_COLOR
            PUSHI level_label
            call printstr
            PUSHI 36                ; level value, 2 digits
            PUSHI 0
            PUSHI HUD_NUMBER_COLOR
            push word [current_level]
            PUSHI 2
            call printnum
            PUSHI 48                ; title
            PUSHI 0
            PUSHI HUD_NUMBER_COLOR
            PUSHI title_text
            call printstr
            PUSHI 65                ; "TIME"
            PUSHI 0
            PUSHI HUD_COLOR
            PUSHI time_label
            call printstr
            PUSHI 70                ; time value, 2 digits
            PUSHI 0
            PUSHI HUD_NUMBER_COLOR
            push word [seconds_left]
            PUSHI 2
            call printnum
            pop ax
            ret

; ==========================================================================
; printcenter - prints a zero-terminated string centered on a row
; Parameters (pushed in this order): y (row), attribute, offset of string
; Registers changed : none
; ==========================================================================
printcenter:
            push bp
            mov bp, sp
            push ax
            push bx
            push si
            mov si, [bp+4]          ; si = string
            xor bx, bx              ; bx will count the length
pc_len:     cmp byte [si+bx], 0
            je pc_done
            inc bx
            jmp pc_len
pc_done:    mov ax, 80
            sub ax, bx
            shr ax, 1               ; x = (80 - length) / 2
            push ax                 ; x
            push word [bp+8]        ; y
            push word [bp+6]        ; attribute
            push si                 ; string
            call printstr
            pop si
            pop bx
            pop ax
            pop bp
            ret 6

; ==========================================================================
; drawglyph - draws one big letter using full-block characters
; Parameters (pushed in this order): x, y, attribute, offset of glyph data,
;            width of the letter in pixels (each pixel is 2 cells wide)
; Registers changed : none
; ==========================================================================
drawglyph:  push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push si
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov al, 80
            mul byte [bp+10]        ; ax = y * 80
            add ax, [bp+12]         ; add x
            shl ax, 1
            mov di, ax              ; di = screen offset of top-left pixel
            mov si, [bp+6]          ; si = glyph rows
            mov dh, [bp+8]          ; attribute
            mov dl, 0xDB            ; full block character
            mov bx, 5               ; rows left
            cld
dg_row:     lodsb                   ; al = bit pattern of this row
            mov ah, al
            mov cx, [bp+4]          ; pixels per row
            push di                 ; remember start of this screen row
dg_pix:     test ah, 0x80           ; is the left-most bit set?
            jz dg_skip
            mov [es:di], dx         ; each pixel is 2 cells wide
            mov [es:di+2], dx
dg_skip:    add di, 4
            shl ah, 1               ; next bit moves into position
            loop dg_pix
            pop di
            add di, 160             ; next screen row
            dec bx
            jnz dg_row
            pop es
            pop di
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; ==========================================================================
; drawbigword - draws a word of big letters
; Parameters (pushed in this order): x, y, attribute, offset of the word
;            (glyph numbers ending in 0xFF), offset of the glyph shapes,
;            width of a letter in pixels
; Registers changed : none
; ==========================================================================
drawbigword:
            push bp
            mov bp, sp
            push ax
            push bx
            push dx
            push si
            mov dx, [bp+14]         ; dx = x of the current letter
            mov si, [bp+8]          ; si = next glyph number of the word
bw_next:    xor ax, ax
            mov al, [si]
            cmp al, 0xFF            ; 0xFF ends the word
            je bw_done
            mov bl, 5
            mul bl                  ; ax = glyph * 5 bytes
            add ax, [bp+6]          ; ax = address of the glyph
            push dx                 ; x
            push word [bp+12]       ; y
            push word [bp+10]       ; attribute
            push ax                 ; glyph address
            push word [bp+4]        ; width in pixels
            call drawglyph
            mov ax, [bp+4]
            shl ax, 1               ; letter width in cells
            inc ax                  ; plus one empty column
            add dx, ax
            inc si
            jmp bw_next
bw_done:    pop si
            pop dx
            pop bx
            pop ax
            pop bp
            ret 12

; ==========================================================================
; drawbigtitle - draws the word FROGGER in big letters
; Parameters (pushed in this order): x, y, attribute
; Registers changed : none
; ==========================================================================
drawbigtitle:
            push bp
            mov bp, sp
            push ax
            push word [bp+8]        ; x
            push word [bp+6]        ; y
            push word [bp+4]        ; attribute
            PUSHI title_letter_order
            PUSHI big_letter_shapes
            PUSHI 3                 ; FROGGER letters are 3 pixels wide
            call drawbigword
            pop ax
            pop bp
            ret 6

; ==========================================================================
; splashscreen - draws the title screen (big title, credits, instructions)
; Parameters : none
; Registers changed : none
; ==========================================================================
splashscreen:
            push ax
            call clrscr
            PUSHI 0                 ; brown and yellow hatched border, top
            PUSHI 0
            PUSHI 1
            PUSHI 80
            PUSHI 0x6EB1
            call fillrect
            PUSHI 24                ; and bottom
            PUSHI 0
            PUSHI 1
            PUSHI 80
            PUSHI 0x6EB1
            call fillrect
            PUSHI 17                ; brown shadow, one column right and one row down
            PUSHI 5
            PUSHI SPLASH_BROWN
            call drawbigtitle
            PUSHI 16                ; bright green FROGGER on top, x = 16, y = 4
            PUSHI 4
            PUSHI SPLASH_GREEN
            call drawbigtitle
            PUSHI 11
            PUSHI SPLASH_YELLOW
            PUSHI splash_subtitle
            call printcenter
            PUSHI 13
            PUSHI SPLASH_BLUE
            PUSHI splash_help_header
            call printcenter
            PUSHI 23                ; the three help lines share column 23
            PUSHI 14
            PUSHI SPLASH_WHITE
            PUSHI splash_help_arrows
            call printstr
            PUSHI 23
            PUSHI 15
            PUSHI SPLASH_WHITE
            PUSHI splash_help_esc
            call printstr
            PUSHI 23
            PUSHI 16
            PUSHI SPLASH_WHITE
            PUSHI splash_help_goal
            call printstr
            PUSHI 18
            PUSHI SPLASH_YELLOW
            PUSHI splash_tip_cars
            call printcenter
            PUSHI 19
            PUSHI SPLASH_GREEN
            PUSHI splash_tip_score
            call printcenter
            PUSHI 20                ; group members (name and roll number)
            PUSHI SPLASH_WHITE
            PUSHI splash_names
            call printcenter
            PUSHI 21
            PUSHI SPLASH_YELLOW
            PUSHI splash_term
            call printcenter
            PUSHI 23
            PUSHI SPLASH_WHITE
            PUSHI splash_press_key
            call printcenter
            pop ax
            ret

; ==========================================================================
; redrawscreen - redraws the whole game screen from the variables
; Parameters : none
; Registers changed : none
; ==========================================================================
redrawscreen:
            call drawbackground
            call drawslots
            call drawcars
            call drawhud
            call drawfrog
            ret

; ==========================================================================
; movelane - moves every car of one lane by one column and redraws the lane.
;            A car leaving one side of the screen comes back from the other.
; Parameters (pushed): lane number * 2 (offset into the lane tables)
; Registers changed : none
; ==========================================================================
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
            shl bx, 1               ; bx = offset of the lane's first car
            mov dx, [lane_direction+si]
            mov cx, CARS_PER_LANE
ml_car:     mov ax, [car_col+bx]
            add ax, dx              ; one column right (+1) or left (-1)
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
            push si
            call drawlane
            pop si
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 2

; ==========================================================================
; checkcollision - is the frog touching a car?
; Parameters : none (reads frog_col, frog_row, lane and car tables)
; Returns : AX = 1 if the frog is hit, 0 if safe
; Registers changed : AX
; Idea: the frog stands on a lane only when frog_row equals that lane's row.
;       The gap between frog and car column decides if they overlap.
; ==========================================================================
checkcollision:
            push bx
            push cx
            push dx
            push si
            xor si, si              ; si = lane * 2
            mov dx, LANE_COUNT
cc_lane:    mov ax, [lane_row+si]
            cmp ax, [frog_row]      ; is the frog on this lane's rows?
            jne cc_nextlane
            mov bx, si
            shl bx, 1
            shl bx, 1
            mov cx, CARS_PER_LANE
cc_car:     mov ax, [frog_col]
            sub ax, [car_col+bx]    ; gap = frog column - car column
            cmp ax, -3              ; frog is 4 wide, car is 6 wide:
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
            xor ax, ax              ; no car touched the frog
            jmp cc_done
cc_hit:     mov ax, 1
cc_done:    pop si
            pop dx
            pop cx
            pop bx
            ret

; ==========================================================================
; resetfrog - puts the frog back at the start and restarts the 30 second clock
; Parameters : none
; Registers changed : none
; ==========================================================================
resetfrog:  mov word [frog_col], 38
            mov word [frog_row], 21
            mov word [seconds_left], 30
            mov word [tick_in_second], 0
            ret

; ==========================================================================
; losealife - takes one life, sends the frog back, ends the game at 0 lives
; Parameters : none
; Registers changed : none
; ==========================================================================
losealife:  dec word [lives_left]
            call resetfrog
            cmp word [lives_left], 0
            jne ll_draw
            mov word [game_state], 1        ; no lives left: game over
ll_draw:    call redrawscreen
            ret

; ==========================================================================
; levelup - all 3 slots are full: empty them and make every lane faster
; Parameters : none
; Registers changed : none
; ==========================================================================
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
            mov word [slot_filled], 0       ; empty all home slots again
            mov word [slot_filled+2], 0
            mov word [slot_filled+4], 0
            pop si
            pop cx
            ret

; ==========================================================================
; landfrog - the frog reached an empty slot: +50 and the seconds left
; Parameters (pushed): slot number * 2
; Registers changed : none
; ==========================================================================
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
            call resetfrog          ; a new frog starts again
            mov ax, [slot_filled]   ; are all three slots full?
            and ax, [slot_filled+2]
            and ax, [slot_filled+4]
            jz lf_draw
            call levelup
lf_draw:    call redrawscreen
            pop si
            pop ax
            pop bp
            ret 2

; ==========================================================================
; findslot - which home slot is the frog fully inside?
; Parameters (pushed): frog column to test
; Returns : AX = slot number * 2 (0, 2 or 4), or -1 if it is not inside a slot
; Registers changed : AX
; ==========================================================================
findslot:   push bp
            mov bp, sp
            push bx
            push cx
            push si
            xor si, si
            mov cx, SLOT_COUNT
fs_next:    mov bx, [bp+4]
            sub bx, [slot_col+si]   ; distance from the slot's left edge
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

; ==========================================================================
; movefrog - moves the frog one step if the new place is allowed
; Parameters (pushed in this order): columns to move (dx), rows to move (dy)
; Registers changed : none
; ==========================================================================
movefrog:   push bp
            mov bp, sp
            push ax
            push bx
            push si
            mov ax, [frog_col]
            add ax, [bp+6]          ; ax = new column
            mov bx, [frog_row]
            add bx, [bp+4]          ; bx = new row
            cmp ax, 0               ; stay inside the screen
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
            jne mf_done             ; slot already has a frog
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

; ==========================================================================
; handlekey - reacts to one key (scan code). Called from the keyboard ISR.
; Parameters (pushed): scan code
; Registers changed : none
; ==========================================================================
handlekey:  push bp
            mov bp, sp
            push ax
            mov ax, [bp+4]
            cmp ax, 0x01            ; ESC
            je hk_esc
            cmp ax, 0x48            ; up arrow
            je hk_up
            cmp ax, 0x50            ; down arrow
            je hk_down
            cmp ax, 0x4B            ; left arrow
            je hk_left
            cmp ax, 0x4D            ; right arrow
            je hk_right
            jmp hk_done
hk_esc:     mov word [paused], 1        ; stop the game at once
            mov word [exit_asked], 1    ; the main program asks Y / N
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

; ==========================================================================
; gametick - one clock tick of game time: moves lanes, counts seconds
; Parameters : none
; Registers changed : none
; ==========================================================================
gametick:   push ax
            push cx
            push si
            xor si, si              ; si = lane * 2
            mov cx, LANE_COUNT
gt_lane:    inc word [lane_wait+si]
            mov ax, [lane_wait+si]
            cmp ax, [lane_delay+si] ; has this lane waited long enough?
            jb gt_next
            mov word [lane_wait+si], 0
            push si
            call movelane
gt_next:    add si, 2
            loop gt_lane
            inc word [tick_in_second]
            cmp word [tick_in_second], 18   ; 18 ticks is about one second
            jb gt_frog
            mov word [tick_in_second], 0
            dec word [seconds_left]
            jnz gt_showtime
            call losealife          ; time ran out: lose a life
            jmp gt_done
gt_showtime:
            call drawhud
gt_frog:    call drawfrog           ; a moving lane may have wiped the frog
            call checkcollision     ; a car may have driven into the frog
            test ax, ax
            jz gt_done
            call losealife
gt_done:    pop si
            pop cx
            pop ax
            ret

; ==========================================================================
; hookvectors - saves the original int 8 / int 9 vectors and installs ours
; Parameters : none
; Registers changed : none
; The interrupt vector table (IVT) starts at 0000:0000, 4 bytes per vector:
; offset first, then segment. int 8 lives at 8*4, int 9 at 9*4.
; ==========================================================================
hookvectors:
            push ax
            push es
            xor ax, ax
            mov es, ax              ; es = segment of the IVT
            cli                     ; no interrupt while we change vectors
            mov ax, [es:9*4]        ; keyboard: save the old vector
            mov [old_kb], ax
            mov ax, [es:9*4+2]
            mov [old_kb+2], ax
            mov word [es:9*4], kbisr        ; and point int 9 to our routine
            mov [es:9*4+2], cs
            mov ax, [es:8*4]        ; timer: save the old vector
            mov [old_timer], ax
            mov ax, [es:8*4+2]
            mov [old_timer+2], ax
            mov word [es:8*4], timerisr     ; and point int 8 to our routine
            mov [es:8*4+2], cs
            sti
            pop es
            pop ax
            ret

; ==========================================================================
; unhookvectors - puts the original int 8 / int 9 vectors back
; Parameters : none
; Registers changed : none
; ==========================================================================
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

; ==========================================================================
; kbisr - our keyboard interrupt service routine (int 9, Part A)
; Normal play : reads the scan code from port 0x60, sends the end-of-interrupt
;               signal to the PIC and lets handlekey react (arrows / ESC).
; While paused: the key is passed on to the original BIOS routine so that
;               int 16h can read the Y / N answer.
; Registers changed : none (every register is saved and restored)
; ==========================================================================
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
            mov ds, ax              ; our data is in the code segment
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
            jne kb_done             ; the game is already over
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
            jmp far [cs:old_kb]     ; the BIOS routine does the rest and its iret

; ==========================================================================
; timerisr - our timer interrupt service routine (int 8, Part C)
; Runs 18.2 times a second. While the game is running (not paused, not over)
; it calls gametick: lanes move and the crossing timer counts down.
; Then it jumps to the original int 8 routine, which keeps the BIOS clock
; going and sends the end-of-interrupt signal itself.
; Registers changed : none (every register is saved and restored)
; ==========================================================================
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
            jne tm_chain            ; game over: nothing to move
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

; ==========================================================================
; confirmexit - asks "Are you sure you want to exit the game?" (Part B)
; The game is already paused (the keyboard ISR set paused when ESC came).
; The answer is read with the BIOS keyboard software interrupt int 16h.
;   Y : game_state = 2, the game ends and the score is shown
;   N : the game screen comes back and the game goes on
; Parameters : none
; Registers changed : none
; ==========================================================================
confirmexit:
            push ax
            PUSHI 9                 ; black panel with a yellow frame
            PUSHI 14
            PUSHI 7
            PUSHI 52
            PUSHI 0x0720
            call fillrect
            PUSHI 14
            PUSHI 9
            PUSHI 52
            PUSHI 7
            PUSHI 0x0E
            call drawbox
            PUSHI 11
            PUSHI 0x0F
            PUSHI sure_text
            call printcenter
            PUSHI 13
            PUSHI 0x0A
            PUSHI sure_keys
            call printcenter
            call flushkeys
ce_wait:    xor ah, ah              ; int 16h, service 0: wait for a key
            int 0x16
            cmp al, 'y'
            je ce_yes
            cmp al, 'Y'
            je ce_yes
            cmp al, 'n'
            je ce_no
            cmp al, 'N'
            je ce_no
            jmp ce_wait             ; any other key: ask again
ce_yes:     mov word [game_state], 2
            mov word [exit_asked], 0
            jmp ce_done             ; the game stays paused until it is over
ce_no:      call flushkeys
            mov word [exit_asked], 0
            call redrawscreen       ; bring the game screen back
            mov word [paused], 0    ; and let the game run again
ce_done:    pop ax
            ret

; ==========================================================================
; gameloop - the main program just waits; the two ISRs run the game
; Returns when game_state is not 0 (out of lives, or exit confirmed)
; Parameters : none
; Registers changed : none
; ==========================================================================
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

; ==========================================================================
; flushkeys - throws away any keys waiting in the keyboard buffer
; Parameters : none
; Registers changed : none
; ==========================================================================
flushkeys:  push ax
fk_again:   mov ah, 1
            int 0x16
            jz fk_done
            xor ah, ah
            int 0x16
            jmp fk_again
fk_done:    pop ax
            ret

; ==========================================================================
; border - draws the brown and yellow hatched bars on the top and bottom row
; Parameters : none
; Registers changed : none
; ==========================================================================
border:     push ax
            PUSHI 0
            PUSHI 0
            PUSHI 1
            PUSHI 80
            PUSHI 0x6EB1
            call fillrect
            PUSHI 24
            PUSHI 0
            PUSHI 1
            PUSHI 80
            PUSHI 0x6EB1
            call fillrect
            pop ax
            ret

; ==========================================================================
; gameoverscreen - big, bold GAME OVER. Waits for a key.
; Parameters : none
; Registers changed : none
; ==========================================================================
gameoverscreen:
            push ax
            call clrscr
            call border
            PUSHI 23                ; dark red shadow of GAME makes it bold
            PUSHI 4
            PUSHI 0x04
            PUSHI word_game
            PUSHI over_letter_shapes
            PUSHI 4
            call drawbigword
            PUSHI 22                ; bright red GAME on top
            PUSHI 3
            PUSHI 0x0C
            PUSHI word_game
            PUSHI over_letter_shapes
            PUSHI 4
            call drawbigword
            PUSHI 23                ; shadow of OVER
            PUSHI 11
            PUSHI 0x04
            PUSHI word_over
            PUSHI over_letter_shapes
            PUSHI 4
            call drawbigword
            PUSHI 22                ; bright red OVER on top
            PUSHI 10
            PUSHI 0x0C
            PUSHI word_over
            PUSHI over_letter_shapes
            PUSHI 4
            call drawbigword
            PUSHI 18
            PUSHI 0x0E
            PUSHI over_line1
            call printcenter
            PUSHI 21
            PUSHI 0x0F
            PUSHI over_press
            call printcenter
            call flushkeys
            call waitkey
            pop ax
            ret

; ==========================================================================
; drawpicture - draws a picture (list of text rows ending with an empty row)
; Parameters (pushed in this order): x, y, attribute, offset of picture
; Registers changed : none
; ==========================================================================
drawpicture:
            push bp
            mov bp, sp
            push ax
            push dx
            push si
            mov si, [bp+4]          ; si = first row of the picture
            mov dx, [bp+8]          ; dx = screen row to draw on
dp_row:     cmp byte [si], 0        ; an empty row ends the picture
            je dp_done
            push word [bp+10]       ; x
            push dx                 ; y
            push word [bp+6]        ; attribute
            push si                 ; this row of text
            call printstr
dp_skip:    lodsb                   ; move si past this row's zero
            test al, al
            jnz dp_skip
            inc dx                  ; next screen row
            jmp dp_row
dp_done:    pop si
            pop dx
            pop ax
            pop bp
            ret 8

; ==========================================================================
; drawbox - draws a double-line frame (box characters) on the screen
; Parameters (pushed in this order): x, y, width, height, attribute
; Registers changed : none
; ==========================================================================
drawbox:    push bp
            mov bp, sp
            push ax
            push bx
            push cx
            push dx
            push di
            push es
            mov ax, 0xb800
            mov es, ax
            mov al, 80
            mul byte [bp+10]        ; ax = y * 80
            add ax, [bp+12]         ; add x
            shl ax, 1
            mov di, ax              ; di = top-left corner
            mov bx, ax
            mov cx, [bp+8]
            dec cx
            shl cx, 1
            add bx, cx              ; bx = top-right corner
            mov dh, [bp+4]          ; attribute
            mov dl, 0xC9            ; top-left corner
            mov [es:di], dx
            mov dl, 0xBB            ; top-right corner
            mov [es:bx], dx
            mov cx, [bp+8]
            sub cx, 2               ; cells between the corners
            mov dl, 0xCD            ; horizontal line
            push di
bx_top:     add di, 2
            mov [es:di], dx
            loop bx_top
            pop di
            mov cx, [bp+6]
            sub cx, 2               ; rows between top and bottom
            mov dl, 0xBA            ; vertical line
bx_side:    add di, 160
            add bx, 160
            mov [es:di], dx
            mov [es:bx], dx
            loop bx_side
            add di, 160
            add bx, 160
            mov dl, 0xC8            ; bottom-left corner
            mov [es:di], dx
            mov dl, 0xBC            ; bottom-right corner
            mov [es:bx], dx
            mov cx, [bp+8]
            sub cx, 2
            mov dl, 0xCD
bx_bottom:  add di, 2
            mov [es:di], dx
            loop bx_bottom
            pop es
            pop di
            pop dx
            pop cx
            pop bx
            pop ax
            pop bp
            ret 10

; ==========================================================================
; resultsscreen - final score and statistics with pictures, then asks what
;                 to do next (home screen or exit)
; Parameters : none
; Returns : AX = 1 to go back to the home screen, 0 to exit to DOS
; Registers changed : AX
; ==========================================================================
resultsscreen:
            call clrscr
            call border
            PUSHI 2
            PUSHI 0x0E
            PUSHI res_title
            call printcenter
            PUSHI 7                 ; trophy on the left
            PUSHI 4
            PUSHI 0x0E
            PUSHI pic_trophy
            call drawpicture
            PUSHI 62                ; frog on the right
            PUSHI 4
            PUSHI 0x0A
            PUSHI pic_frog
            call drawpicture
            PUSHI 22                ; frame around the four results
            PUSHI 4
            PUSHI 36
            PUSHI 9
            PUSHI 0x0E
            call drawbox
            PUSHI 25                ; FINAL SCORE
            PUSHI 5
            PUSHI 0x0F
            PUSHI res_score
            call printstr
            PUSHI 50
            PUSHI 5
            PUSHI 0x0E
            push word [player_score]
            PUSHI 4
            call printnum
            PUSHI 25                ; LEVEL REACHED
            PUSHI 7
            PUSHI 0x0F
            PUSHI res_level
            call printstr
            PUSHI 50
            PUSHI 7
            PUSHI 0x0E
            push word [current_level]
            PUSHI 4
            call printnum
            PUSHI 25                ; FROGS HOME
            PUSHI 9
            PUSHI 0x0F
            PUSHI res_frogs
            call printstr
            PUSHI 50
            PUSHI 9
            PUSHI 0x0E
            push word [frogs_home]
            PUSHI 4
            call printnum
            PUSHI 25                ; BEST SCORE
            PUSHI 11
            PUSHI 0x0F
            PUSHI res_best
            call printstr
            PUSHI 50
            PUSHI 11
            PUSHI 0x0E
            push word [best_score]
            PUSHI 4
            call printnum
            cmp word [game_state], 2        ; player chose to exit: no buttons
            jne rs_buttons
            jmp rs_onlyexit
rs_buttons:
            ; ---- left button: ENTER = home screen (green, house picture) ----
            PUSHI 6
            PUSHI 14
            PUSHI 32
            PUSHI 8
            PUSHI 0x0A
            call drawbox
            PUSHI 18
            PUSHI 16
            PUSHI 0x0E
            PUSHI btn_enter
            call printstr
            PUSHI 19
            PUSHI 18
            PUSHI 0x0F
            PUSHI btn_home1
            call printstr
            PUSHI 17
            PUSHI 19
            PUSHI 0x0F
            PUSHI btn_home2
            call printstr
            ; ---- right button: ESC = exit (brown, door picture) ----
            PUSHI 42
            PUSHI 14
            PUSHI 32
            PUSHI 8
            PUSHI 0x06
            call drawbox
            PUSHI 55
            PUSHI 16
            PUSHI 0x0E
            PUSHI btn_esc
            call printstr
            PUSHI 55
            PUSHI 18
            PUSHI 0x0F
            PUSHI btn_exit1
            call printstr
            PUSHI 57
            PUSHI 19
            PUSHI 0x0F
            PUSHI btn_exit2
            call printstr
            call flushkeys
rs_wait:    xor ah, ah              ; wait for ENTER or ESC
            int 0x16
            cmp ah, 0x1C            ; ENTER
            je rs_again
            cmp ah, 0x01            ; ESC
            je rs_exit
            jmp rs_wait
rs_again:   mov ax, 1
            ret
rs_exit:    xor ax, ax
            ret
rs_onlyexit:
            PUSHI 17
            PUSHI 0x0E
            PUSHI res_exit_only
            call printcenter
            call flushkeys
            call waitkey
            xor ax, ax
            ret

; ==========================================================================
; endscreen - after the game: GAME OVER (only if the lives ran out), then the
;             results with the final score
; Parameters : none
; Returns : AX = 1 to play again, 0 to exit
; Registers changed : AX
; ==========================================================================
endscreen:  mov ax, [player_score]  ; remember the best score
            cmp ax, [best_score]
            jbe es_show
            mov [best_score], ax
es_show:    cmp word [game_state], 1
            jne es_results
            call gameoverscreen     ; out of lives: show GAME OVER first
es_results: call resultsscreen
            ret

; ==========================================================================
; runprogram - intro, game, end screens; repeats if the player asks
; Parameters : none
; Registers changed : AX
; ==========================================================================
runprogram:
rp_again:   call initgame
            call splashscreen
            call waitkey
            call drawbackground
            call drawslots
            call drawcars
            call drawfrog
            call drawhud
            call hookvectors        ; from now on the ISRs run the game
            call gameloop           ; wait here until the game is over
            call unhookvectors      ; the original int 8 / int 9 are back
            call endscreen          ; AX = 1 means back to the intro screen
            cmp ax, 1
            je rp_again
            ret

; ==========================================================================
; waitkey - waits for any key press (BIOS keyboard service)
;           Phase I only: Phase III replaces this with our own int 9 hook
; Parameters : none
; Registers changed : none
; ==========================================================================
waitkey:    push ax
            xor ah, ah              ; service 0 - get keystroke
            int 0x16
            pop ax
            ret

; ==========================================================================
; restorescreen - clears the screen and puts the cursor back at top left
; Parameters : none
; Registers changed : none
; ==========================================================================
restorescreen:
            push ax
            push bx
            push dx
            call clrscr
            mov ah, 2               ; BIOS video: set cursor position
            xor bh, bh
            xor dx, dx              ; row 0, column 0
            int 0x10
            pop dx
            pop bx
            pop ax
            ret

; ==========================================================================
; exitprogram - gives control back to DOS (does not return)
; Parameters : none
; Registers changed : AX (program ends here)
; ==========================================================================
exitprogram:
            mov ax, 0x4c00
            int 0x21

; ================================ main ====================================
start:      call hidecursor
            call runprogram
            call restorescreen
            call exitprogram
