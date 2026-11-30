;  bit banging I2C subroutines (open drain: a line is pulled low by making its pin an
;  output - the port latch is 0 - and released by making it an input)
;  entered and left in bank 0 like all routines; they switch to bank 1 for the TRIS register
;  needs: i2c_tris, sclpin, sdapin and the shared RAM variables i2c_cnt, i2c_data

; macros to make the code more readable
i2c	macro param
	movlw param
	call i2c_write
	endm

scl_hi macro
	bsf		i2c_tris,sclpin	; set as input
	endm

scl_lo macro
	bcf		i2c_tris,sclpin ; set as output
	endm

sda_hi macro
	bsf		i2c_tris,sdapin	; set as input
	endm

sda_lo macro
	bcf		i2c_tris,sdapin	; set as output
	endm

delay macro
	call _dly_ret	; waste 4 cycles, see http://picprojects.org.uk/projects/pictips.htm#Waste%20four
	endm

i2c_stop
	banksel	i2c_tris
	sda_lo
	delay
	scl_hi
	delay
	sda_hi
	delay
	bank0
	return

i2c_start
	banksel	i2c_tris
	sda_hi
	delay
	scl_hi
	delay
	sda_lo
	delay
	scl_lo
	delay
	bank0
	return

; transmit byte in w
; uses: i2c_cnt, i2c_data
i2c_write
	banksel	i2c_tris
	movwf	i2c_data	; store byte (shared RAM)
	movlw	8
	movwf	i2c_cnt
_i2c_write1
	movf	i2c_tris,w	; load tristate register into w
	iorlw	1<<sdapin	; set sda bit high in w
	btfss	i2c_data,7	; test data bit
	xorlw	1<<sdapin	; clear bit in w if it tested 0
	movwf	i2c_tris	; output to port
	delay
	scl_hi
	delay
	rlf		i2c_data,f	; rotate left for next bit
	scl_lo
	delay
	decfsz	i2c_cnt,f
	goto	_i2c_write1
	sda_hi
	scl_hi
	delay
	; could read ACK here, OLED works fine without
	scl_lo
	bank0
_dly_ret
	return
