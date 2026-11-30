"""Replace Main in a copy of oled.asm with a test program.
usage: test_main.py OLED.ASM INIT_ROUTINE GOTO_ROUTINE   (edits the file in place)
The test exercises PutS, PutC, PrintByte, PrintSpace and Goto at columns other than 0;
'8' is included because its glyph crosses a 256 word page in the font table."""
import sys, re
src, init, goto = sys.argv[1:4]
s = open(src).read()
test = f"""; main loop
Main
	call	{init}
	putstring	TestStr1
	movlw	1
	movwf	line
	movlw	24
	movwf	col
	call	{goto}
	movlw	0x8F
	call	PrintByte
	call	PrintSpace
	movlw	0xA5
	call	PrintByte
	movlw	2
	movwf	line
	movlw	60
	movwf	col
	call	{goto}
	putchar	'8'
	putchar	'X'
	movlw	3
	movwf	line
	movlw	102
	movwf	col
	call	{goto}
	putstring	TestStr2
	goto	$

	org	0xC00
TestStr1
	de	d'12',"8 0123456789"
TestStr2
	de	d'3',"ab8"
	org	0x200

"""
s = re.sub(r"; main loop\nMain.*?(?=; write a two-digit hex)", lambda m: test, s, flags=re.S)
open(src, 'w').write(s)
