#!/usr/bin/env python3
"""Minimal PIC16F690 simulator for testing i2c_oled: decodes bit-banged I2C on RC0/RC1,
models an SH1106 or SSD1306, and OCRs the display RAM using font.inc.
usage: picsim.py HEX SRCDIR sh1106|ssd1306_64|ssd1306_32

Prints the screen contents as text. Exits 1 if the program does not reach a `goto $`
halt, leaves an I2C transfer without a stop condition, writes PORTC (a bank mistake:
the I2C routines must only touch TRISC), sends something the display model rejects,
or a routine called in bank 0 returns in another bank (the project's bank convention).
Only the instructions, registers and display commands this project uses are modelled.
On the 16F690, PORTx (05-07h) is mirrored at 105-107h and TRISx (85-87h) at 185-187h."""
import re, sys

hexfile, srcdir, kind = sys.argv[1:4]

# ---- program memory from INHX8M hex
flash = [0x3FFF] * 4096
mem = {}
ext = 0
for ln in open(hexfile):
    ln = ln.strip()
    n, a, t = int(ln[1:3], 16), int(ln[3:7], 16), int(ln[7:9], 16)
    d = bytes.fromhex(ln[9:9 + 2 * n])
    if t == 4: ext = int.from_bytes(d, 'big') << 16
    if t == 0:
        for i, b in enumerate(d): mem[ext + a + i] = b
for ba, b in mem.items():
    w = ba // 2
    if w < 4096:
        flash[w] = (flash[w] & (0xFF00 if ba % 2 == 0 else 0x00FF)) | (b if ba % 2 == 0 else b << 8)
        flash[w] &= 0x3FFF

# ---- glyph dictionary for OCR
glyphs = {}
def load(fn, first):
    vals = []
    for ln in open(f"{srcdir}/{fn}"):
        m = re.match(r'\s*de\s+(.*?)\s*(;|$)', ln)
        if m: vals.append(tuple(int(x, 16) for x in m.group(1).split(',')))
    for i, g in enumerate(vals): glyphs.setdefault(g, first(i))
load("font.inc", lambda i: chr(0x20 + i))

# ---- registers
STATUS, PCL, FSR, PCLATH, INTCON = 3, 2, 4, 0xA, 0xB
TRISC, PORTC, EEDAT, EEADR, EEDATH, EEADRH, EECON1, OSCCON = 0x87, 0x07, 0x10C, 0x10D, 0x10E, 0x10F, 0x18C, 0x8F
ram = [0] * 512
problems = []

def addr(f):
    rp = (ram[STATUS] >> 5) & 3
    if f in (PCL, STATUS, FSR, PCLATH, INTCON) or f >= 0x70: return f
    a = (rp << 7) | f
    if a in (0x105, 0x106, 0x107, 0x185, 0x186, 0x187): a -= 0x100   # 16F690: PORTx / TRISx mirrors
    return a

def rd(a):
    if a == OSCCON: return ram[a] | 0x04          # HTS: oscillator always stable
    return ram[a]

class Bus:  # open-drain I2C: a pin is high when TRIS=1 (input, pulled up)
    def __init__(s):
        s.scl = s.sda = 1; s.bits = []; s.cur = None; s.trans = []
    def update(s):
        scl = 1 if ram[TRISC] & 1 else (ram[PORTC] & 1)
        sda = 1 if ram[TRISC] & 2 else (ram[PORTC] >> 1) & 1
        if scl and s.scl:                          # SDA change while SCL high
            if s.sda and not sda: s.start()
            elif not s.sda and sda: s.stop()
        if scl and not s.scl and s.cur is not None:
            s.bits.append(sda)
            if len(s.bits) == 9: s.cur.append(int(''.join(map(str, s.bits[:8])), 2)); s.bits = []
        s.scl, s.sda = scl, sda
    def start(s):
        if s.cur: s.trans.append((s.cur, False))   # repeated start, no stop
        s.cur = []; s.bits = []
    def stop(s):
        if s.cur is not None: s.trans.append((s.cur, True))
        s.cur = None; s.bits = []
bus = Bus()

def wr(a, v):
    v &= 0xFF
    if a == PORTC and ram[a] != v and steps > 200: problems.append(f"PORTC written ({v:#04x}) at pc={pc:#05x}: bank 0 instead of TRISC?")
    if a == EECON1 and v & 1:                     # RD
        if v & 0x80:
            w = flash[(ram[EEADRH] << 8 | ram[EEADR]) & 0xFFF]
            ram[EEDAT], ram[EEDATH] = w & 0xFF, w >> 8
        v &= ~1
    ram[a] = v
    if a in (TRISC, PORTC): bus.update()

def setz(v): ram[STATUS] = (ram[STATUS] & ~4) | (4 if (v & 0xFF) == 0 else 0)
def setc(c): ram[STATUS] = (ram[STATUS] & ~1) | (1 if c else 0)

W = 0; pc = 0; stack = []; steps = 0; halted = False
while steps < 5_000_000:
    op = flash[pc]; steps += 1; npc = pc + 1
    f = op & 0x7F; d = (op >> 7) & 1; k = op & 0xFF; b = (op >> 7) & 7
    top = op >> 12
    if top == 0:
        sub = (op >> 8) & 0xF
        if op in (0x0008, 0x0009):                                         # return, retfie
            npc, callbank = stack.pop()
            if callbank == 0 and (ram[STATUS] >> 5) & 3:
                problems.append(f"routine returned in bank {(ram[STATUS] >> 5) & 3} at pc={pc:#05x}")
        elif sub == 0 and op & 0x80: wr(addr(f), W)                      # movwf
        elif sub == 0: pass                                               # nop
        elif sub == 1:
            if op & 0x80: wr(addr(f), 0)
            else: W = 0
            setz(0)
        else:
            a = addr(f); x = rd(a); r = None; skip = False
            if sub == 2: r = x - W; setc(r >= 0); setz(r)                 # subwf
            elif sub == 3: r = x - 1; setz(r)                             # decf
            elif sub == 4: r = x | W; setz(r)                             # iorwf
            elif sub == 5: r = x & W; setz(r)
            elif sub == 6: r = x ^ W; setz(r)
            elif sub == 7: r = x + W; setc(r > 255); setz(r)              # addwf
            elif sub == 8: r = x; setz(r)                                 # movf
            elif sub == 9: r = ~x; setz(r)
            elif sub == 10: r = x + 1; setz(r)                            # incf
            elif sub == 11: r = x - 1; skip = (r & 0xFF) == 0             # decfsz
            elif sub == 12: c = ram[STATUS] & 1; r = (x >> 1) | (c << 7); setc(x & 1)
            elif sub == 13: c = ram[STATUS] & 1; r = (x << 1) | c; setc(x & 0x80)   # rlf
            elif sub == 14: r = ((x << 4) | (x >> 4))                     # swapf
            elif sub == 15: r = x + 1; skip = (r & 0xFF) == 0
            r &= 0xFF
            if d: wr(a, r)
            else: W = r
            if skip: npc += 1
    elif top == 1:
        a = addr(f); bop = (op >> 10) & 3
        if bop == 0: wr(a, rd(a) & ~(1 << b))
        elif bop == 1: wr(a, rd(a) | (1 << b))
        elif bop == 2 and not rd(a) & (1 << b): npc += 1
        elif bop == 3 and rd(a) & (1 << b): npc += 1
    elif top == 2:
        t = (op & 0x7FF) | ((ram[PCLATH] & 0x18) << 8)
        if op & 0x800 == 0: stack.append((npc, (ram[STATUS] >> 5) & 3))
        else:
            if t == pc: halted = True; break                              # goto $
        npc = t
    else:
        l = (op >> 8) & 0xF
        if l < 4: W = k
        elif l < 8: W = k; npc = stack.pop()[0]
        elif l == 8: W |= k; setz(W)
        elif l == 9: W &= k; setz(W)
        elif l == 10: W ^= k; setz(W)
        elif l < 14: r = k - W; setc(r >= 0); W = r & 0xFF; setz(W)
        else: r = k + W; setc(r > 255); W = r & 0xFF; setz(W)
    pc = npc & 0x1FFF

if bus.cur: bus.trans.append((bus.cur, False))
print(f"halted={halted} steps={steps} transfers={len(bus.trans)} without_stop={sum(1 for _, s in bus.trans if not s)}")

# ---- display model
W_, PAGES = (132, 8) if kind == "sh1106" else (128, 8 if kind == "ssd1306_64" else 4)
disp = [[0] * W_ for _ in range(8)]
col = page = 0; cs, ce, ps, pe = 0, 127, 0, PAGES - 1
ARG1 = {0x81, 0x8D, 0xA8, 0xD3, 0xD5, 0xD9, 0xDA, 0xDB, 0x20, 0xAD}
for data, _ in bus.trans:
    if not data: continue
    if data[0] != 0x78: problems.append(f"bad address byte {data[0]:#x}"); continue
    if len(data) < 2: continue
    ctl, rest = data[1], data[2:]
    if ctl == 0x40:
        for v in rest:
            if col < W_ and page < 8: disp[page][col] = v
            col += 1
            if kind != "sh1106" and col > ce:
                col = cs; page = ps if page >= pe else page + 1
    elif ctl == 0x00:
        i = 0
        while i < len(rest):
            c = rest[i]; i += 1
            if kind == "sh1106":
                if c <= 0x0F: col = (col & 0xF0) | c
                elif c <= 0x1F: col = (col & 0x0F) | ((c & 0xF) << 4)
                elif 0xB0 <= c <= 0xB7: page = c & 7
                elif c in ARG1: i += 1
                elif 0x40 <= c <= 0x7F or c in (0xA0, 0xA1, 0xA4, 0xA6, 0xAE, 0xAF, 0xC0, 0xC8): pass
                else: problems.append(f"SH1106: unexpected command {c:#04x}")
            else:
                if c == 0x21: cs, ce = rest[i], rest[i + 1]; col = cs; i += 2
                elif c == 0x22: ps, pe = rest[i], rest[i + 1]; page = ps; i += 2
                elif c in ARG1: i += 1
                elif 0x40 <= c <= 0x7F or c in (0xA0, 0xA1, 0xA4, 0xA6, 0xAE, 0xAF, 0xC0, 0xC8): pass
                else: problems.append(f"SSD1306: unknown command {c:#04x}")
    else: problems.append(f"bad control byte {ctl:#x}")

off = 2 if kind == "sh1106" else 0
print("display (OCR, '?' = unknown glyph, '.' = blank):")
for p in range(PAGES):
    row = disp[p][off:off + 128]
    s = ""
    for c in range(0, 126, 6):
        g = tuple(row[c:c + 6])
        s += "." if not any(g) else glyphs.get(g, "?")
    print(f"  {p}: {s}")
if not halted: problems.append("program did not halt (goto $) within the step limit")
if any(not stopped for _, stopped in bus.trans): problems.append("I2C transfer(s) without stop condition")
for pr in dict.fromkeys(problems): print("PROBLEM:", pr)
sys.exit(1 if problems else 0)
