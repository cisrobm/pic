; ~1 s delay @ 8MHz (10 x 256 x 256 x 3 cycles = 0.98 s)
; uses: delay_cnt
Delay1s
	clrf	delay_cnt
	clrf	delay_cnt+1
	movlw	10
	movwf	delay_cnt+2
_Delay1s1
	decfsz	delay_cnt,f
	goto	_Delay1s1
	decfsz	delay_cnt+1,f
	goto	_Delay1s1
	decfsz	delay_cnt+2,f
	goto	_Delay1s1
	return

; read the lower byte of the program memory word at flash_ptr, then increment flash_ptr
; out: W = byte
; uses: flash_ptr
FlashRead
	banksel	EEADR			; bank 2
	movf	flash_ptr+1,w	; flash_ptr is in shared RAM
	movwf	EEADRH
	movf	flash_ptr,w
	movwf	EEADR
	banksel	EECON1			; bank 3
	bsf		EECON1,EEPGD	; select program memory
	bsf		EECON1,RD		; initiate read
	nop
	nop
	banksel	EEDAT			; bank 2
	movf	EEDAT,w			; get read value from EEDAT register
	bank0
	incf16	flash_ptr		; next byte, carries across 256 word pages
	return
