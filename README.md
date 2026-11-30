# i2c_oled

GPASM/MPASM assembler code for mid-range PICs to drive SSD1306/SH1106 I2C OLED displays. Uses bit-banging for I2C. To assemble, simply run `gpasm oled.asm`.

## Testing

`i2c_oled/test/run_tests.sh` assembles the code for each display type, runs a test program in a small PIC16F690 simulator (`test/picsim.py`) and checks the text that ends up on the simulated display. Requires gputils and python3.
