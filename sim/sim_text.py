# Reproduction exacte de vga_putchar (bootloader.c) + rendu VGA (16bpp word, low byte first)
W, H = 640, 480
fb = bytearray(W * H)

mask4 = [
    0x00000000, 0xFF000000, 0x00FF0000, 0xFFFF0000,
    0x0000FF00, 0xFF00FF00, 0x00FFFF00, 0xFFFFFF00,
    0x000000FF, 0xFF0000FF, 0x00FF00FF, 0xFFFF00FF,
    0x0000FFFF, 0xFF00FFFF, 0x00FFFFFF, 0xFFFFFFFF,
]
font_1 = [0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00]
font_P = [0x7C,0x66,0x66,0x7C,0x60,0x60,0x60,0x00]
font_0 = [0x3C,0x66,0x6E,0x76,0x66,0x66,0x3C,0x00]
font_p = [0x00,0x7C,0x66,0x66,0x7C,0x60,0x60,0x00]

def w4(byte_off, v):
    fb[byte_off:byte_off+4] = v.to_bytes(4, 'little')

def putchar(col, line, g, fg):
    fgw = fg | (fg << 8) | (fg << 16) | (fg << 24)
    p = line * 1280 + col * 2          # en mots 32 bits
    for r in range(8):
        bits = g[r]
        w4(p * 4,     (mask4[bits >> 4] & fgw) & 0xFFFFFFFF)
        w4((p + 1) * 4, (mask4[bits & 15] & fgw) & 0xFFFFFFFF)
        p += 160

# la_demo: vga_puts(54, 1, "1P", 0xFF)
putchar(54, 1, font_1, 0xFF)
putchar(55, 1, font_P, 0xFF)
putchar(54, 0, font_0, 0xFF)
putchar(55, 0, font_p, 0xFF)

# rendu VGA : pixel (x,y) = fb[y*640+x] ; affiche zone x=430..552, y=0..24
for y in range(0, 24):
    row = ''
    for x in range(430, 552):
        row += '#' if fb[y * W + x] else '.'
    print(f"{y:3d} {row}")
