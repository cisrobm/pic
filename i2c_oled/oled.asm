	list p=p16f690
	list b=4
	#include <p16f690.inc>
        errorlevel -1302
        radix dec

;  __config _FCMEN_OFF& _IESO_OFF& _MCLRE_OFF& _WDTE_OFF& _INTOSCIO & _CPD_OFF & _CP_OFF & _BOR_OFF & _PWRTE_ON

	config	FOSC = INTRCIO, WDTE = OFF, PWRTE = ON, MCLRE = OFF
	config	BOREN = OFF, IESO = OFF, FCMEN = OFF


;  _FCMEN_OFF           ; -- fail safe clock monitor enable off
;  _IESO_OFF            ; -- int/ext switch over enable off
;  _BOR_OFF             ; -- brown out reset off
;  _CPD_OFF             ; default, eeprom protection off
;  _CP_OFF              ; default, program code protection off
;  _MCLRE_OFF            ; -- use MCLR pin as digital input
;  _PWRTE_ON            ; -- power up timer on
;  _WDT_OFF             ; -- watch dog timer off
;  _INTOSCIO            ; -- internal osc, OSC1 and OSC2 I/O

; choose display type here
SSD1306_OLED_64 = 0		; 128x64
SSD1306_OLED_32 = 0		; 128x32
SH1106_OLED_64 = 1		; 128x64

; define scl and sda port and pins
i2c_tris	equ TRISC
i2c_port	equ PORTC
sclpin		equ RC0
sdapin		equ RC1
; user config ends here

; Conventions
; - every routine is entered and left in bank 0; a routine that needs another bank
;   switches internally and returns to bank 0 (macro bank0)
; - "in:", "out:" and "uses:" in a routine's header list its parameters and every variable
;   it changes, including those changed by the routines it calls
; - variables belong to one routine (named after it) unless they are listed as shared below

	if (SSD1306_OLED_64 && SSD1306_OLED_32 || SSD1306_OLED_64 && SH1106_OLED_64 || SSD1306_OLED_32 && SH1106_OLED_64)
		error "Only one OLED Type can be defined"
	endif
	if !(SSD1306_OLED_64 || SSD1306_OLED_32 || SH1106_OLED_64)
		error "Select an OLED Type"
	endif

	if SSD1306_OLED_64
SSD1306_LINES = 7	; 3 for 128x32, 7 for 128x64
SSD1306_FILL_LOOPS = 4
OLED_PAGES = 8		; text lines (8 pixel pages)
	endif

	if SSD1306_OLED_32
SSD1306_LINES = 3
SSD1306_FILL_LOOPS = 2
OLED_PAGES = 4
	endif

	if SH1106_OLED_64
OLED_PAGES = 8
	endif

; variables in bank 0
	cblock  0x20
	clear_cnt		; OLEDClear: byte counter
	clear_page		; OLEDClear: page / outer loop counter
	goto_col		; SH1106Goto: RAM column
	glyph_cnt		; PutC: columns left in the glyph
	glyph_tmp:2		; GlyphAddr: index * 2
	puts_len		; PutS: characters left
	str_ptr:2		; PutS: address of the next character
	digit_save		; PrintDigit: saved W
	byte_save		; PrintByte: saved W
	space_save		; PrintSpace: saved W
	main_cnt		; Main: lines left
	delay_cnt:3		; Delay1s
	endc

; variables in shared RAM (0x70-0x7F, the same in every bank)
	cblock  0x70
	i2c_cnt			; i2c_write: bit counter (used in bank 1)
	i2c_data		; i2c_write: byte being sent (used in bank 1)
	flash_ptr:2		; FlashRead: program memory address (used in bank 2)
	line			; current text line (page) and pixel column,
	col				; set before calling OLEDGoto; PutC advances col
	endc

	#include "helper_macros.asm"

; print a single char to the OLED
putchar macro param
	movlw	param
	call	PutC
	endm

; output a string to the OLED
putstring macro param
	movlw	high param
	movwf	str_ptr+1
	movlw	low param
	movwf	str_ptr
	call	PutS
	endm

; reset vector
        org     0x000
Reset
        clrf    STATUS		; bank 0 and IRP = 0
        goto    Setup
; interrupt vector
        org     0x004
IRQ
		nop

Setup
	clrf	INTCON
	banksel	ANSEL			; bank 2
	clrf    ANSEL           ; turn off analog pin functions
	clrf    ANSELH
	banksel	OSCCON			; bank 1

	movlw   b'01110000'     ; setup INTOSC for 8MHz
	movwf   OSCCON
	btfss   OSCCON,HTS      ; osc stable? yes, skip, else
	goto    $-1             ; test again

	clrf    TRISC           ; RC5..RC0 all outputs
	clrf    TRISB           ; RB7..RB4 all outputs
	clrf    TRISA           ; all outputs, except RA3
	bank0
	clrf    PORTC
	clrf    PORTB
	bsf		PORTB,RB7		; turn off LED

	;  setup I2C pins, scl = RC0, sda = RC1
	banksel	i2c_tris
	bsf     i2c_tris,sclpin ; make scl pin input
	bsf     i2c_tris,sdapin ; make sda pin input
	bank0
	goto	Main

	#include "i2c.asm"

; start a command / data transfer
; uses: i2c_cnt, i2c_data
OLEDCmd
	call	i2c_start
	movlw	0x78
	call	i2c_write
	movlw	0x00		; command
	goto	i2c_write

OLEDData
	call	i2c_start
	movlw	0x78
	call	i2c_write
	movlw	0x40		; data
	goto	i2c_write

; OLEDInit (init + clear), OLEDClear and OLEDGoto (move to col, line)
; are the entry points for the selected display type

	if (SSD1306_OLED_64 || SSD1306_OLED_32)
; move to col, line
; uses: i2c_cnt, i2c_data
OLEDGoto
SSD1306Goto
	call	OLEDCmd
	i2c(0x21)		; set column command
	movf	col,w
	call	i2c_write
	i2c(127)
	call	i2c_stop
	call	OLEDCmd
	i2c(0x22)		; set page command
	movf	line,w
	call	i2c_write
	i2c(SSD1306_LINES)
	goto	i2c_stop

; for 128x32 and 128x64 SSD1306 OLEDs
; uses: see SSD1306Clear
OLEDInit
SSD1306Init
	call OLEDCmd
	i2c(0xAE)
	i2c(0xD5)	; display clock divide ratio / oscillator frequency
	i2c(0xF0)
	i2c(0xA8)
	if SSD1306_OLED_64
	i2c(0x3F)	; 1F for 128x32, 3F for 64
	else
	i2c(0x1F)
	endif
	i2c(0xD3)
	i2c(0x00)	; this sets the vertical shift
	i2c(0x40)
	i2c(0x8D)
	i2c(0x14)
	i2c(0xA1)
	i2c(0xC8)
	i2c(0xDA)
	if SSD1306_OLED_64
	i2c(0x12)	; 02 for 128x32, 12 for 64
	else
	i2c(0x02)
	endif
	i2c(0x81)
	i2c(0x8F)
	i2c(0xD9)
	i2c(0xF1)
	i2c(0xDB)
	i2c(0x40)
	i2c(0xA4)
	i2c(0xA6)
	i2c(0x20)
	i2c(0x00)
	i2c(0xAF)
	call	i2c_stop
	; fall through: clear the display

; clear the display, then line = col = 0
; uses: clear_cnt, clear_page, line, col, i2c_cnt, i2c_data
OLEDClear
SSD1306Clear
	clrf	line
	clrf	col
	call	SSD1306Goto
	call	OLEDData
	clrf	clear_cnt
	movlw	SSD1306_FILL_LOOPS
	movwf	clear_page
_SSD1306Clear1
	i2c(0x00)
	decfsz	clear_cnt,f
	goto	_SSD1306Clear1
	decfsz	clear_page,f
	goto	_SSD1306Clear1
	goto	i2c_stop

	endif

	if SH1106_OLED_64
; for SH1106
; uses: see SH1106Clear
OLEDInit
SH1106Init
	call	SH1106Clear
	call	OLEDCmd
	i2c(0xaf)			; turn display on
	i2c(0x02)			; set lower nibble column address to 2
	i2c(0x10)			; set upper   "      "      "     to 0
	i2c(0xb0)			; page address
	i2c(0xa1)			; flip horizontal a0/a1
	i2c(0xc8)			; flip vertical c0/c8
	i2c(0x81)			; set brightness
	i2c(0x00)			; 0x00 (dimmest) - 0xff (brightest)
	goto	i2c_stop

; move to col, line
; the SH1106 has 132 columns, the visible 128 start at column 2
; uses: goto_col, i2c_cnt, i2c_data
OLEDGoto
SH1106Goto
	call	OLEDCmd
	movf	line,w
	andlw	0x07
	iorlw	0xb0		; select page (i.e. line)
	call	i2c_write
	movf	col,w
	addlw	2			; visible column -> RAM column
	movwf	goto_col
	andlw	0x0f		; column low nibble: 0x00..0x0f
	call	i2c_write
	swapf	goto_col,w
	andlw	0x0f
	iorlw	0x10		; column high nibble: 0x10..0x1f
	call	i2c_write
	goto	i2c_stop

; clear the display, then line = col = 0
; uses: clear_cnt, clear_page, line, col, i2c_cnt, i2c_data
OLEDClear
SH1106Clear
	clrf	clear_page
_SH1106Clear1
	call	OLEDCmd
	movlw	0xb0
	iorwf	clear_page,w	; set page command
	call	i2c_write
	i2c(0x00)
	i2c(0x10)
	call	i2c_stop
	movlw	132			; 132 columns
	movwf	clear_cnt
	call	OLEDData
_SH1106Clear2
	i2c(0x00)
	decfsz	clear_cnt,f
	goto	_SH1106Clear2	; next column
	call	i2c_stop
	incf	clear_page,f
	movf	clear_page,w
	addlw	248				; 256-248=8 pages
	btfss	STATUS,C
	goto	_SH1106Clear1	; next page
	clrf	line
	clrf	col
	return

	endif

; main loop
Main
	call	OLEDInit
	movlw	OLED_PAGES		; one line of text per page
	movwf	main_cnt
_MMain
	putstring	HelloString
	decfsz	main_cnt,f
	goto	_MMain1
	goto	_Main			; last line done
_MMain1
	clrf	col
	incf	line,f
	call	OLEDGoto
	goto	_MMain

_Main
	goto    _Main               ; infinite loop

; write a two-digit hex number to the screen at col,line
; in: W = byte; out: W unchanged
; uses: byte_save, see PrintDigit
PrintByte
	movwf	byte_save
	swapf	byte_save,w
	call	PrintDigit
	movf	byte_save,w
	call	PrintDigit
	movf	byte_save,w
	return

; print a space character
; out: W unchanged
; uses: space_save, see PutC
PrintSpace
	movwf	space_save
	movlw	' '
	call	PutC
	movf	space_save,w
	return

; write a single hex digit to the screen
; in: W = digit in the low nibble (the high nibble is ignored); out: W unchanged
; uses: digit_save, see PutC
PrintDigit
	movwf	digit_save
	andlw	0x0f
	addlw	256-10			; carry set if digit >= 10
	btfsc	STATUS,C
	addlw	'A'-'0'-10		; letters do not follow '9' directly in ASCII
	addlw	'0'+10			; -> ASCII '0'..'9', 'A'..'F'
	call	PutC
	movf	digit_save,w
	return

; print a string: a length byte followed by the characters, stored with "de"
; in: str_ptr = address of the string (macro putstring sets it)
; uses: str_ptr, puts_len, see PutC
PutS
	copy16	str_ptr, flash_ptr
	incf16	str_ptr
	call	FlashRead	; first byte: the length of the string
	movwf	puts_len
	movf	puts_len,f
	btfsc	STATUS,Z	; empty string: done
	return
_PutS1
	copy16	str_ptr, flash_ptr
	incf16	str_ptr
	call	FlashRead	; next char into W
	call	PutC		; print it
	decfsz	puts_len,f
	goto	_PutS1
	return

; print a character at col,line and advance col by its width
; in: W = ASCII code 0x20..0x7F
; uses: col, glyph_cnt, glyph_tmp, flash_ptr, i2c_cnt, i2c_data
PutC
	addlw	256-0x20		; our font doesn't have the first 32 characters
	call	GlyphAddr		; flash_ptr = start of the glyph
	call	OLEDData
	movlw	6				; 6 columns per glyph
	movwf	glyph_cnt
_PutC1
	call	FlashRead
	call	i2c_write
	decfsz	glyph_cnt,f
	goto	_PutC1
	call	i2c_stop
	movlw	6
	addwf	col,f
	return

; flash_ptr = font6x8 + 6 * W
; uses: flash_ptr, glyph_tmp
GlyphAddr
	movwf	flash_ptr
	clrf	flash_ptr+1
	bcf		STATUS,C
	rlf		flash_ptr,f		; * 2
	rlf		flash_ptr+1,f
	copy16	flash_ptr, glyph_tmp
	bcf		STATUS,C
	rlf		flash_ptr,f		; * 4
	rlf		flash_ptr+1,f
	movf	glyph_tmp,w		; * 4 + * 2
	addwf	flash_ptr,f
	btfsc	STATUS,C
	incf	flash_ptr+1,f
	movf	glyph_tmp+1,w
	addwf	flash_ptr+1,f
	movlw	low font6x8		; + font address
	addwf	flash_ptr,f
	btfsc	STATUS,C
	incf	flash_ptr+1,f
	movlw	high font6x8
	addwf	flash_ptr+1,f
	return

	#include "helper_routines.asm"

	org 0xd00

HelloString
	de		d'13',"Hello, World!"

	#include "font.inc"

	end
