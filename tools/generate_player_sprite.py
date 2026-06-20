#!/usr/bin/env python3
"""
generate_player_sprite.py
=========================
Generates assets/sprites/player.png -- Gen 5 / Black-White style chibi trainer.

Sheet layout (3 columns x 4 rows, 32x48 px per frame, sheet = 96x192 px):
  Row 0 -- facing DOWN  (front view)
  Row 1 -- facing LEFT  (left profile)
  Row 2 -- facing RIGHT (right profile, horizontally mirrored from left)
  Row 3 -- facing UP    (back view)

  Col 0 -- walk frame A
  Col 1 -- idle / standing
  Col 2 -- walk frame B

Design: Gen 5 BW chibi trainer -- extreme chibi proportions.
  Head ~13px, torso 5px, legs 10px -> total ~29px character height.
  Head is ~45% of character height. No neck gap. 3px brim protrusion (2 rows).
  Walk stride: two separated legs with 2-col transparent gap.

Usage:
  python tools/generate_player_sprite.py [output_path]
  Tries Pillow first, falls back to pure-stdlib PNG writer.
"""

import os, sys, struct, zlib

SCRIPT_DIR   = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)
DEFAULT_OUT  = os.path.join(PROJECT_ROOT, "assets", "sprites", "player.png")
out_path     = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_OUT

# ---------------------------------------------------------------------------
# Palette  (RGBA tuples)
# ---------------------------------------------------------------------------
T_  = (  0,   0,   0,   0)  # transparent
O   = ( 13,  13,  26, 255)  # outline
sk  = (240, 192, 144, 255)  # skin base
SS  = (196, 138,  80, 255)  # skin shadow
ha  = (107,  58,  31, 255)  # hair base
HS  = ( 61,  31,  10, 255)  # hair dark shadow
CW  = (232, 224, 200, 255)  # cap cream base
Cw  = (200, 192, 168, 255)  # cap shadow
CT  = ( 42, 107,  92, 255)  # teal stripe light
Ct  = ( 26,  74,  60, 255)  # teal stripe dark
JL  = ( 46,  77, 138, 255)  # jacket highlight
JM  = ( 37,  61, 114, 255)  # jacket mid
JD  = ( 26,  46,  92, 255)  # jacket shadow
PL  = ( 70,  72,  88, 255)  # pants light
PD  = ( 44,  46,  58, 255)  # pants dark
KS  = ( 38,  34,  44, 255)  # shoe base
Kd  = ( 22,  18,  28, 255)  # shoe sole

FRAME_W = 32
FRAME_H = 48

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def empty_frame():
    return [[T_] * FRAME_W for _ in range(FRAME_H)]

def blit(frame, grid, top_y, left_x):
    for r, row in enumerate(grid):
        for c, px in enumerate(row):
            y, x = top_y + r, left_x + c
            if 0 <= y < FRAME_H and 0 <= x < FRAME_W and px is not T_:
                frame[y][x] = px

def setpx(frame, y, x, color):
    if 0 <= y < FRAME_H and 0 <= x < FRAME_W and color is not T_:
        frame[y][x] = color

def mirror_h(frame):
    return [list(reversed(row)) for row in frame]

def add_outline(frame):
    result = [row[:] for row in frame]
    for y in range(FRAME_H):
        for x in range(FRAME_W):
            if frame[y][x] is T_:
                continue
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    if dy == 0 and dx == 0:
                        continue
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < FRAME_H and 0 <= nx < FRAME_W and frame[ny][nx] is T_:
                        result[ny][nx] = O
    return result

# ---------------------------------------------------------------------------
# HEAD components
# ---------------------------------------------------------------------------

# Front cap: 12 wide x 8 tall.
CAP_FRONT = [
    [T_,T_,CW,CW,CW,CW,CW,CW,CW,CW,T_,T_],
    [T_,CW,CW,CW,CW,CW,CW,CW,CW,CW,CW,T_],
    [CW,CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,CW,CW,CW],
    [CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,CW,CW],
    [CW,Cw,Cw,CW,CW,CW,CW,CW,CW,Cw,Cw,CW],
    [CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT],
    [Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct],
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
]

# Front face: 12 wide x 6 tall (no neck rows -- torso butts directly).
FACE_FRONT = [
    [ha,ha,sk,sk,sk,sk,sk,sk,sk,sk,ha,ha],
    [ha,sk,sk,sk,sk,sk,sk,sk,sk,sk,sk,ha],
    [ha,sk,sk,sk,sk,sk,sk,sk,sk,sk,sk,ha],  # eyes row
    [ha,sk,sk,sk,sk,sk,sk,sk,sk,sk,sk,ha],
    [T_,ha,sk,sk,sk,sk,sk,sk,sk,sk,ha,T_],
    [T_,ha,sk,sk,SS,sk,sk,SS,sk,sk,ha,T_],  # chin shadow
]

# Back cap: 12 wide x 8 tall.
CAP_BACK = [
    [T_,T_,CW,CW,CW,CW,CW,CW,CW,CW,T_,T_],
    [T_,CW,CW,CW,CW,CW,CW,CW,CW,CW,CW,T_],
    [CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,CW,CW],
    [CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,CW],
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
    [CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT],
    [Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct],
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
]

# Back hair: 12 wide x 6 tall (no neck rows).
HAIR_BACK = [
    [ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha],
    [ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha],
    [ha,ha,ha,HS,HS,HS,HS,HS,HS,ha,ha,ha],
    [T_,ha,ha,HS,HS,HS,HS,HS,HS,ha,ha,T_],
    [T_,ha,ha,ha,HS,HS,HS,ha,ha,ha,ha,T_],
    [T_,T_,ha,ha,ha,ha,ha,ha,ha,ha,T_,T_],
]

# HEAD_LEFT: 12 wide x 12 tall. Placed at leftX=10 (frame cols 10-21).
# col 0=front(face), col 11=back(hair).
# rows 0-3: dome; row 4: teal; row 5: under-brim (brim added by builder)
# rows 6-11: face/hair
HEAD_LEFT = [
    [T_,T_,CW,CW,CW,CW,CW,CW,CW,CW,T_,T_],   # row 0: dome top 8px
    [T_,CW,CW,CW,CW,CW,CW,CW,CW,CW,CW,T_],   # row 1: dome 10px
    [CW,CW,CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],  # row 2: full 12, shadow back
    [CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],  # row 3: more shadow
    [CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,Ct,Ct],    # row 4: TEAL STRIPE
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],  # row 5: under-brim
    [sk,sk,sk,sk,sk,ha,ha,ha,ha,ha,ha,ha],    # row 6: face top
    [sk,sk,sk,sk,sk,ha,ha,ha,HS,HS,HS,ha],    # row 7: face
    [sk,O, sk,sk,SS,ha,ha,HS,HS,HS,HS,ha],    # row 8: eye (O at col 1)
    [sk,sk,sk,SS,SS,ha,ha,HS,HS,HS,ha,T_],    # row 9: lower face
    [T_,sk,sk,SS,ha,ha,HS,HS,HS,ha,T_,T_],    # row10: chin narrows
    [T_,sk,sk,sk,T_,T_,T_,T_,T_,T_,T_,T_],   # row11: neck stub 3px
]

# ---------------------------------------------------------------------------
# TORSO components
# ---------------------------------------------------------------------------

# Front torso: 10 wide x 5 tall (chibi -- shortened).
TORSO_FRONT = [
    [JL,JL,JL,JM,JM,JM,JM,JD,JD,T_],
    [JL,JL,JL,JM,JM,JM,JD,JD,JD,JD],
    [JL,JL,JM,JM,JM,JM,JD,JD,JD,JD],
    [JM,JM,JM,JM,JM,JD,JD,JD,JD,JD],
    [JD,JD,JD,JD,JD,JD,JD,JD,JD,JD],
]

# Left torso: 7 wide x 5 tall. Placed at leftX=12 (frame cols 12-18).
# Arm sleeve baked into col 0 (JM rows 1-2); lower torso rows 3-4.
TORSO_LEFT = [
    [JL,JL,JL,JL,JM,JD,JD],
    [JM,JL,JL,JL,JM,JD,JD],
    [JM,JL,JL,JM,JD,JD,JD],
    [JM,JM,JM,JD,JD,JD,JD],
    [JD,JD,JD,JD,JD,JD,JD],
]

# ---------------------------------------------------------------------------
# LEGS components
# ---------------------------------------------------------------------------

# Front idle: two legs 3px each x 10 tall.  Placed leftX=11.
LEGS_FRONT_IDLE = [
    [PL,PL,PD,T_,T_,T_,PL,PL,PD],
    [PL,PL,PD,T_,T_,T_,PL,PL,PD],
    [PL,PL,PD,T_,T_,T_,PL,PL,PD],
    [PL,PD,PD,T_,T_,T_,PL,PL,PD],
    [PD,PD,PD,T_,T_,T_,PD,PD,PD],
    [PD,PD,PD,T_,T_,T_,PD,PD,PD],
    [KS,KS,KS,T_,T_,T_,KS,KS,KS],
    [KS,KS,KS,T_,T_,T_,KS,KS,KS],
    [KS,KS,KS,T_,T_,T_,KS,KS,KS],
    [Kd,Kd,Kd,T_,T_,T_,Kd,Kd,Kd],
]

# Front walk A: 10 wide x 10 tall. Placed leftX=10.
LEGS_FRONT_WALKA = [
    [PL,PL,PD,T_,T_,T_,T_,PL,PD,T_],
    [PL,PL,PD,T_,T_,T_,PL,PL,PD,T_],
    [PL,PL,PD,T_,T_,T_,PL,PL,PD,T_],
    [PL,PD,PD,T_,T_,T_,PL,PD,PD,T_],
    [PD,PD,PD,T_,T_,T_,PD,PD,PD,T_],
    [PD,PD,PD,T_,T_,T_,PD,PD,PD,T_],
    [KS,KS,KS,T_,T_,T_,KS,KS,KS,T_],
    [KS,KS,KS,T_,T_,T_,KS,KS,KS,T_],
    [KS,KS,KS,T_,T_,T_,KS,KS,KS,T_],
    [Kd,Kd,Kd,T_,T_,T_,T_,Kd,Kd,T_],
]

# Front walk B: mirror of walk A.
LEGS_FRONT_WALKB = [list(reversed(row)) for row in LEGS_FRONT_WALKA]

# Left idle: 5 wide x 10 tall. Placed at leftX=13. Toe placed by builder.
LEGS_LEFT_IDLE = [
    [PL,PL,PL,PD,PD],
    [PL,PL,PL,PD,PD],
    [PL,PL,PD,PD,PD],
    [PL,PD,PD,PD,PD],
    [PD,PD,PD,PD,PD],
    [PD,PD,PD,PD,PD],
    [KS,KS,KS,KS,KS],
    [KS,KS,KS,KS,KS],
    [KS,KS,KS,KS,KS],
    [Kd,Kd,Kd,Kd,Kd],
]

# Left walk A: 8 wide x 10 tall. Front leg cols 0-2, 2-col gap, back leg cols 5-7.
# Placed at leftX=11. Toe builder adds 2px at cols 9-10 (front leg at 11).
LEGS_LEFT_WALKA = [
    [PL,PL,PD,T_,T_,PD,PD,PD],
    [PL,PL,PD,T_,T_,PD,PD,PD],
    [PL,PL,PD,T_,T_,PD,PD,T_],
    [PL,PD,PD,T_,T_,PD,PD,T_],
    [PD,PD,PD,T_,T_,PD,T_,T_],
    [PD,PD,PD,T_,T_,PD,T_,T_],
    [KS,KS,KS,T_,T_,KS,KS,T_],
    [KS,KS,KS,T_,T_,KS,KS,T_],
    [KS,KS,KS,T_,T_,KS,KS,T_],
    [Kd,Kd,Kd,T_,T_,Kd,Kd,T_],
]

# Left walk B: mirror of walk A.
LEGS_LEFT_WALKB = [list(reversed(row)) for row in LEGS_LEFT_WALKA]

# Back walk: same as front.
LEGS_BACK_WALKA = LEGS_FRONT_WALKA
LEGS_BACK_WALKB = LEGS_FRONT_WALKB

# ---------------------------------------------------------------------------
# Frame assembly helpers
# ---------------------------------------------------------------------------

def place_arms_down(frame, torso_top_y, l_off, r_off):
    """Arm stubs for front/back views."""
    for i in range(1, 4):
        setpx(frame, torso_top_y + i, 10 + l_off, JL)
        setpx(frame, torso_top_y + i, 21 + r_off, JD)
    setpx(frame, torso_top_y + 4, 10 + l_off, sk)
    setpx(frame, torso_top_y + 4, 21 + r_off, sk)

def place_brim_left(frame, brim_top_y):
    """3px brim protrusion, 2 rows. CW on top row, Cw on underside row."""
    for x in (7, 8, 9):
        setpx(frame, brim_top_y,     x, CW)
        setpx(frame, brim_top_y + 1, x, Cw)

def place_toe_left(frame, shoe_top_y, toe_x):
    """2px toe extending left of leg edge. toe_x and toe_x+1."""
    for dy in range(3):
        color = KS if dy < 2 else Kd
        setpx(frame, shoe_top_y + dy, toe_x,     color)
        setpx(frame, shoe_top_y + dy, toe_x + 1, color)

# ---------------------------------------------------------------------------
# Vertical layout constants
# ---------------------------------------------------------------------------
L_HEAD_Y  = 8
L_TORSO_Y = 20   # head 12 rows: 8+12=20
L_LEGS_Y  = 25   # torso 5 rows: 20+5=25
L_SHOE_Y  = L_LEGS_Y + 6   # first shoe row
L_BRIM_Y  = L_HEAD_Y + 4   # teal stripe row = brim top

D_CAP_Y   = 8
D_FACE_Y  = 16
D_TORSO_Y = 22   # face 6 rows: 16+6=22
D_LEGS_Y  = 27   # torso 5 rows: 22+5=27

# ---------------------------------------------------------------------------
# DOWN frames
# ---------------------------------------------------------------------------

def build_down_idle():
    f = empty_frame()
    blit(f, CAP_FRONT,       D_CAP_Y,   10)
    blit(f, FACE_FRONT,      D_FACE_Y,  10)
    setpx(f, D_FACE_Y+2, 13, O); setpx(f, D_FACE_Y+2, 17, O)  # eyes
    blit(f, TORSO_FRONT,     D_TORSO_Y, 11)
    blit(f, LEGS_FRONT_IDLE, D_LEGS_Y,  11)
    place_arms_down(f, D_TORSO_Y, 0, 0)
    return add_outline(f)

def build_down_walk_a():
    f = empty_frame()
    b = -1
    blit(f, CAP_FRONT,        D_CAP_Y  +b, 10)
    blit(f, FACE_FRONT,       D_FACE_Y +b, 10)
    setpx(f, D_FACE_Y+2+b, 13, O); setpx(f, D_FACE_Y+2+b, 17, O)
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11)
    blit(f, LEGS_FRONT_WALKA, D_LEGS_Y +b, 10)
    place_arms_down(f, D_TORSO_Y+b, -1, 1)
    return add_outline(f)

def build_down_walk_b():
    f = empty_frame()
    b = -1
    blit(f, CAP_FRONT,        D_CAP_Y  +b, 10)
    blit(f, FACE_FRONT,       D_FACE_Y +b, 10)
    setpx(f, D_FACE_Y+2+b, 13, O); setpx(f, D_FACE_Y+2+b, 17, O)
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11)
    blit(f, LEGS_FRONT_WALKB, D_LEGS_Y +b, 12)
    place_arms_down(f, D_TORSO_Y+b, 1, -1)
    return add_outline(f)

# ---------------------------------------------------------------------------
# LEFT frames
# ---------------------------------------------------------------------------

def build_left_idle():
    f = empty_frame()
    blit(f, HEAD_LEFT,       L_HEAD_Y,  10)
    place_brim_left(f, L_BRIM_Y)
    blit(f, TORSO_LEFT,      L_TORSO_Y, 12)
    blit(f, LEGS_LEFT_IDLE,  L_LEGS_Y,  13)
    place_toe_left(f, L_SHOE_Y, 11)   # toe at cols 11-12
    return add_outline(f)

def build_left_walk_a():
    f = empty_frame()
    b = -1
    blit(f, HEAD_LEFT,       L_HEAD_Y +b, 10)
    place_brim_left(f, L_BRIM_Y+b)
    blit(f, TORSO_LEFT,      L_TORSO_Y+b, 12)
    blit(f, LEGS_LEFT_WALKA, L_LEGS_Y +b, 11)  # 8-wide at leftX=11
    place_toe_left(f, L_SHOE_Y+b, 9)            # toe at cols 9-10
    return add_outline(f)

def build_left_walk_b():
    f = empty_frame()
    b = -1
    blit(f, HEAD_LEFT,       L_HEAD_Y +b, 10)
    place_brim_left(f, L_BRIM_Y+b)
    blit(f, TORSO_LEFT,      L_TORSO_Y+b, 12)
    blit(f, LEGS_LEFT_WALKB, L_LEGS_Y +b, 11)
    return add_outline(f)

# ---------------------------------------------------------------------------
# UP frames
# ---------------------------------------------------------------------------

def build_up_idle():
    f = empty_frame()
    blit(f, CAP_BACK,        D_CAP_Y,   10)
    blit(f, HAIR_BACK,       D_FACE_Y,  10)
    blit(f, TORSO_FRONT,     D_TORSO_Y, 11)
    blit(f, LEGS_FRONT_IDLE, D_LEGS_Y,  11)
    place_arms_down(f, D_TORSO_Y, 0, 0)
    return add_outline(f)

def build_up_walk_a():
    f = empty_frame()
    b = -1
    blit(f, CAP_BACK,         D_CAP_Y  +b, 10)
    blit(f, HAIR_BACK,        D_FACE_Y +b, 10)
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11)
    blit(f, LEGS_BACK_WALKA,  D_LEGS_Y +b, 10)
    place_arms_down(f, D_TORSO_Y+b, -1, 1)
    return add_outline(f)

def build_up_walk_b():
    f = empty_frame()
    b = -1
    blit(f, CAP_BACK,         D_CAP_Y  +b, 10)
    blit(f, HAIR_BACK,        D_FACE_Y +b, 10)
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11)
    blit(f, LEGS_BACK_WALKB,  D_LEGS_Y +b, 12)
    place_arms_down(f, D_TORSO_Y+b, 1, -1)
    return add_outline(f)

# ---------------------------------------------------------------------------
# Build 12 frames
# ---------------------------------------------------------------------------

frames = {
    (0, 0): build_down_walk_a(),
    (0, 1): build_down_idle(),
    (0, 2): build_down_walk_b(),
    (1, 0): build_left_walk_a(),
    (1, 1): build_left_idle(),
    (1, 2): build_left_walk_b(),
    (2, 0): mirror_h(build_left_walk_a()),
    (2, 1): mirror_h(build_left_idle()),
    (2, 2): mirror_h(build_left_walk_b()),
    (3, 0): build_up_walk_a(),
    (3, 1): build_up_idle(),
    (3, 2): build_up_walk_b(),
}

# ---------------------------------------------------------------------------
# Assemble 96x192 sheet
# ---------------------------------------------------------------------------
SHEET_W = FRAME_W * 3   # 96
SHEET_H = FRAME_H * 4   # 192

sheet = [[T_] * SHEET_W for _ in range(SHEET_H)]

for (row_idx, col_idx), frame in frames.items():
    base_y = row_idx * FRAME_H
    base_x = col_idx * FRAME_W
    for y in range(FRAME_H):
        for x in range(FRAME_W):
            sheet[base_y + y][base_x + x] = frame[y][x]

# ---------------------------------------------------------------------------
# PNG writer (stdlib -- no Pillow required)
# ---------------------------------------------------------------------------

def _png_chunk(tag: bytes, data: bytes) -> bytes:
    c = struct.pack(">I", len(data)) + tag + data
    crc = zlib.crc32(tag + data) & 0xFFFFFFFF
    return c + struct.pack(">I", crc)

def write_rgba_png(path: str, pixels, width: int, height: int) -> None:
    signature = b"\x89PNG\r\n\x1a\n"
    ihdr_data = struct.pack(">II", width, height) + bytes([8, 6, 0, 0, 0])
    ihdr = _png_chunk(b"IHDR", ihdr_data)
    raw_rows = []
    for row in pixels:
        line = bytearray([0])
        for px in row:
            line += bytes(px)
        raw_rows.append(bytes(line))
    raw = b"".join(raw_rows)
    compressed = zlib.compress(raw, level=9)
    idat = _png_chunk(b"IDAT", compressed)
    iend = _png_chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "wb") as f:
        f.write(signature + ihdr + idat + iend)
    print(f"Written: {path}  ({width}x{height} RGBA PNG, {os.path.getsize(path)} bytes)")

def write_with_pillow(path: str, pixels, width: int, height: int) -> None:
    from PIL import Image
    img = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    flat = [px for row in pixels for px in row]
    img.putdata(flat)
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    img.save(path, "PNG")
    print(f"Written (Pillow): {path}  ({width}x{height} RGBA PNG, {os.path.getsize(path)} bytes)")

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

if __name__ == "__main__":
    try:
        import PIL  # noqa: F401
        write_with_pillow(out_path, sheet, SHEET_W, SHEET_H)
    except ImportError:
        write_rgba_png(out_path, sheet, SHEET_W, SHEET_H)

    with open(out_path, "rb") as f:
        header = f.read(24)
    assert header[:8] == b"\x89PNG\r\n\x1a\n", "Bad PNG signature!"
    w = struct.unpack(">I", header[16:20])[0]
    h = struct.unpack(">I", header[20:24])[0]
    assert w == SHEET_W and h == SHEET_H, f"Dimension mismatch: got {w}x{h}"
    print(f"Validation OK: {w}x{h} pixels, RGBA.")
