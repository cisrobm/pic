; select bank 0 (the bank every routine is entered and left in)
bank0 macro
	bcf		STATUS,RP0
	bcf		STATUS,RP1
	endm

; increment a 16 bit value (W is not changed)
incf16 macro param
	incf	param,f
	btfsc	STATUS,Z	; check for overFlow
	incf	param+1,f
	endm

; copy a 16 bit value
copy16 macro src, dst
	movf	src+1,w
	movwf	dst+1
	movf	src,w
	movwf	dst
	endm

; debugging aid: light up led connected to RB7 (active low) and stop the program
dbgled macro
	bank0
	bcf		PORTB,RB7
	goto	$
	endm
