/**
 * _gen_sprite_node.js
 * Generates assets/sprites/player.png -- Gen 5 / Black-White style chibi trainer.
 * Run: node tools/_gen_sprite_node.js
 *
 * Sheet: 96x192 px (3 cols x 4 rows of 32x48 px frames)
 *   Row 0 = Down   | Row 1 = Left   | Row 2 = Right (mirror)  | Row 3 = Up
 *   Col 0 = Walk A | Col 1 = Idle   | Col 2 = Walk B
 *
 * Design: Gen 5 BW chibi trainer — extreme chibi proportions.
 *   Head ~12px tall, torso 5px, legs 10px → total ~29px character height.
 *   Head is ~41% of character height (genuine chibi ratio).
 *   No visible neck: torso butts directly against head/face bottom.
 *   Side brim: 3px forward protrusion, 2 rows thick (cream top / shadow under).
 *   Walk stride: two separated legs with transparent gap between them.
 */

"use strict";
const fs   = require("fs");
const path = require("path");
const zlib = require("zlib");

const PROJECT_ROOT = path.resolve(__dirname, "..");
const OUT_PATH     = path.join(PROJECT_ROOT, "assets", "sprites", "player.png");

// ============================================================
// Palette [R, G, B, A]
// ============================================================
const _  = [  0,   0,   0,   0]; // transparent
const O  = [ 13,  13,  26, 255]; // outline
const sk = [240, 192, 144, 255]; // skin base
const SS = [196, 138,  80, 255]; // skin shadow
const ha = [107,  58,  31, 255]; // hair base
const HS = [ 61,  31,  10, 255]; // hair dark shadow
const CW = [232, 224, 200, 255]; // cap cream base
const Cw = [200, 192, 168, 255]; // cap shadow
const CT = [ 42, 107,  92, 255]; // teal stripe light
const Ct = [ 26,  74,  60, 255]; // teal stripe dark
const JL = [ 46,  77, 138, 255]; // jacket highlight
const JM = [ 37,  61, 114, 255]; // jacket mid
const JD = [ 26,  46,  92, 255]; // jacket shadow
const PL = [ 70,  72,  88, 255]; // pants light
const PD = [ 44,  46,  58, 255]; // pants dark
const KS = [ 38,  34,  44, 255]; // shoe base
const Kd = [ 22,  18,  28, 255]; // shoe sole

const FRAME_W = 32;
const FRAME_H = 48;

// ============================================================
// Helpers
// ============================================================

function emptyFrame() {
    const f = [];
    for (let y = 0; y < FRAME_H; y++) f.push(new Array(FRAME_W).fill(_));
    return f;
}

function blit(frame, grid, topY, leftX) {
    for (let r = 0; r < grid.length; r++) {
        for (let c = 0; c < grid[r].length; c++) {
            const y = topY + r, x = leftX + c;
            if (y < 0 || y >= FRAME_H || x < 0 || x >= FRAME_W) continue;
            if (grid[r][c] !== _) frame[y][x] = grid[r][c];
        }
    }
}

function setpx(frame, y, x, color) {
    if (y >= 0 && y < FRAME_H && x >= 0 && x < FRAME_W && color !== _)
        frame[y][x] = color;
}

function mirrorH(frame) {
    return frame.map(row => row.slice().reverse());
}

function addOutline(frame) {
    const result = frame.map(row => row.slice());
    for (let y = 0; y < FRAME_H; y++) {
        for (let x = 0; x < FRAME_W; x++) {
            if (frame[y][x] === _) continue;
            for (let dy = -1; dy <= 1; dy++) {
                for (let dx = -1; dx <= 1; dx++) {
                    if (dy === 0 && dx === 0) continue;
                    const ny = y + dy, nx = x + dx;
                    if (ny < 0 || ny >= FRAME_H || nx < 0 || nx >= FRAME_W) continue;
                    if (frame[ny][nx] === _) result[ny][nx] = O;
                }
            }
        }
    }
    return result;
}

// ============================================================
// HEAD components
// ============================================================

// Front cap: 12 wide x 8 tall.
// Dome: top row 8px (2px cut each corner), row 1 = 10px, rows 2+ = 12px.
// Teal stripe at row 5. Brim shadow rows 6-7.
const CAP_FRONT = [
    [_,_,CW,CW,CW,CW,CW,CW,CW,CW,_,_],
    [_,CW,CW,CW,CW,CW,CW,CW,CW,CW,CW,_],
    [CW,CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,CW,CW,CW],
    [CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,CW,CW],
    [CW,Cw,Cw,CW,CW,CW,CW,CW,CW,Cw,Cw,CW],
    [CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT],
    [Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct],
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
];

// Front face/hair: 12 wide x 6 tall (neck rows removed — torso butts directly).
// Hair tufts at sides cols 0-1 and 10-11. Chin shadow. No neck taper.
const FACE_FRONT = [
    [ha,ha,sk,sk,sk,sk,sk,sk,sk,sk,ha,ha], // row0: hair fringe + face wide
    [ha,sk,sk,sk,sk,sk,sk,sk,sk,sk,sk,ha], // row1
    [ha,sk,sk,sk,sk,sk,sk,sk,sk,sk,sk,ha], // row2: eyes row
    [ha,sk,sk,sk,sk,sk,sk,sk,sk,sk,sk,ha], // row3
    [_,ha,sk,sk,sk,sk,sk,sk,sk,sk,ha,_],  // row4: cheeks narrow
    [_,ha,sk,sk,SS,sk,sk,SS,sk,sk,ha,_],  // row5: chin shadow
];

// Back cap: dome same as front.
const CAP_BACK = [
    [_,_,CW,CW,CW,CW,CW,CW,CW,CW,_,_],
    [_,CW,CW,CW,CW,CW,CW,CW,CW,CW,CW,_],
    [CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,CW,CW],
    [CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,CW],
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
    [CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,CT],
    [Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct,Ct],
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
];

// Back hair: 12 wide x 6 tall (no neck rows).
const HAIR_BACK = [
    [ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha], // row0: full width hair
    [ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha,ha], // row1
    [ha,ha,ha,HS,HS,HS,HS,HS,HS,ha,ha,ha], // row2: shadow center
    [_,ha,ha,HS,HS,HS,HS,HS,HS,ha,ha,_],  // row3: narrows + shadow
    [_,ha,ha,ha,HS,HS,HS,ha,ha,ha,ha,_],  // row4: shadow fades
    [_,_,ha,ha,ha,ha,ha,ha,ha,ha,_,_],   // row5: neck narrows
];

// HEAD_LEFT: 12 wide x 12 tall. Placed at leftX=10 (frame cols 10-21).
// Character faces LEFT: col 0 = front (face/brim side), col 11 = back (hair side).
//
// rows 0-3 : cap dome (matching front: 8px top, 10px row1, 12px rows 2-3)
// row  4   : teal stripe full-width (CT cols 0-9, Ct cols 10-11)
// row  5   : under-brim row (Cw across all 12) — brim protrusion added by builder
// rows 6-11: face(skin cols 0-4) + hair(brown cols 5-11)
//            eye O at row 8 col 1, shadow SS at row 8 col 4
//            row 10: chin narrows (drop col 0, col 10-11 gone)
//            row 11: neck stub 3px — this is the LAST row, torso starts at row+12
const HEAD_LEFT = [
    // row 0: dome top 8px (cols 2-9)
    [_,_,CW,CW,CW,CW,CW,CW,CW,CW,_,_],
    // row 1: dome 10px (cols 1-10)
    [_,CW,CW,CW,CW,CW,CW,CW,CW,CW,CW,_],
    // row 2: full 12, shadow rolling to back
    [CW,CW,CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
    // row 3: more shadow toward back
    [CW,CW,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
    // row 4: TEAL STRIPE — full horizontal band
    [CT,CT,CT,CT,CT,CT,CT,CT,CT,CT,Ct,Ct],
    // row 5: under-brim (builder adds 3px brim to the left of col 10)
    [Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw,Cw],
    // row 6: face top — skin cols 0-4, hair cols 5-11
    [sk,sk,sk,sk,sk,ha,ha,ha,ha,ha,ha,ha],
    // row 7: face
    [sk,sk,sk,sk,sk,ha,ha,ha,HS,HS,HS,ha],
    // row 8: eye row — O at col 1, SS at col 4, hair shadow deepens
    [sk,O, sk,sk,SS,ha,ha,HS,HS,HS,HS,ha],
    // row 9: lower face
    [sk,sk,sk,SS,SS,ha,ha,HS,HS,HS,ha,_],
    // row10: chin narrows
    [_,sk,sk,SS,ha,ha,HS,HS,HS,ha,_,_],
    // row11: neck stub — only 3px skin at cols 1-3
    [_,sk,sk,sk,_,_,_,_,_,_,_,_],
];

// ============================================================
// TORSO components
// ============================================================

// Front torso: 10 wide x 5 tall (chibi — shortened from 7).
// JL left 3col, JM mid 4col, JD right 3col. Top shoulder row same.
const TORSO_FRONT = [
    [JL,JL,JL,JM,JM,JM,JM,JD,JD,_],   // row0: shoulder top
    [JL,JL,JL,JM,JM,JM,JD,JD,JD,JD],  // row1
    [JL,JL,JM,JM,JM,JM,JD,JD,JD,JD],  // row2
    [JM,JM,JM,JM,JM,JD,JD,JD,JD,JD],  // row3
    [JD,JD,JD,JD,JD,JD,JD,JD,JD,JD],  // row4: belt/bottom
];

// Left torso: 7 wide x 5 tall. Placed at leftX=12 (frame cols 12-18). Center=15.
// Arm sleeve baked into col 0 (JM rows 1-3, sk hand row 4).
const TORSO_LEFT = [
    [JL,JL,JL,JL,JM,JD,JD],   // row0: shoulder top
    [JM,JL,JL,JL,JM,JD,JD],   // row1: sleeve col0=JM
    [JM,JL,JL,JM,JD,JD,JD],   // row2
    [JM,JM,JM,JD,JD,JD,JD],   // row3: lower torso
    [JD,JD,JD,JD,JD,JD,JD],   // row4: belt
];

// ============================================================
// LEGS components
// ============================================================

// Front idle: two legs 3px each x 10 tall, gap of 3px between.
// Placed leftX=11 (left leg cols 11-13, right leg cols 17-19).
const LEGS_FRONT_IDLE = [
    [PL,PL,PD,_,_,_,PL,PL,PD],
    [PL,PL,PD,_,_,_,PL,PL,PD],
    [PL,PL,PD,_,_,_,PL,PL,PD],
    [PL,PD,PD,_,_,_,PL,PL,PD],
    [PD,PD,PD,_,_,_,PD,PD,PD],
    [PD,PD,PD,_,_,_,PD,PD,PD],
    [KS,KS,KS,_,_,_,KS,KS,KS],
    [KS,KS,KS,_,_,_,KS,KS,KS],
    [KS,KS,KS,_,_,_,KS,KS,KS],
    [Kd,Kd,Kd,_,_,_,Kd,Kd,Kd],
];

// Front walk A: left leg forward (cols 0-2 at leftX=10), right leg back (cols 7-9).
// 10 wide x 10 tall. Right leg 1px shorter at top for stride feel.
const LEGS_FRONT_WALKA = [
    [PL,PL,PD,_,_,_,_,PL,PD,_],   // right leg 1px shorter
    [PL,PL,PD,_,_,_,PL,PL,PD,_],
    [PL,PL,PD,_,_,_,PL,PL,PD,_],
    [PL,PD,PD,_,_,_,PL,PD,PD,_],
    [PD,PD,PD,_,_,_,PD,PD,PD,_],
    [PD,PD,PD,_,_,_,PD,PD,PD,_],
    [KS,KS,KS,_,_,_,KS,KS,KS,_],
    [KS,KS,KS,_,_,_,KS,KS,KS,_],
    [KS,KS,KS,_,_,_,KS,KS,KS,_],
    [Kd,Kd,Kd,_,_,_,_,Kd,Kd,_],  // right toe shortened
];

// Front walk B: mirror of walk A.
const LEGS_FRONT_WALKB = LEGS_FRONT_WALKA.map(r => r.slice().reverse());

// Left idle: 5 wide x 10 tall. Placed at leftX=13 (frame cols 13-17). Center=15.
// Front lighter (PL), back darker (PD). Toe placed by builder.
const LEGS_LEFT_IDLE = [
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
];

// Left walk A: FRONT leg swings left (forward), BACK leg trails right.
// 8 wide: front leg cols 0-2, 2-col transparent gap cols 3-4, back leg cols 5-7.
// 2-col gap ensures outline pixels don't bridge the gap, giving a true visual separation.
// Placed at leftX=11 (frame cols 11-18).
// Front shoe forward (left): builder adds toe at frame cols 9-10.
// Back shoe at frame cols 16-18.
const LEGS_LEFT_WALKA = [
    [PL,PL,PD,_,_,PD,PD,PD],  // row0
    [PL,PL,PD,_,_,PD,PD,PD],  // row1
    [PL,PL,PD,_,_,PD,PD,_],   // row2
    [PL,PD,PD,_,_,PD,PD,_],   // row3
    [PD,PD,PD,_,_,PD,_,_],    // row4
    [PD,PD,PD,_,_,PD,_,_],    // row5
    [KS,KS,KS,_,_,KS,KS,_],   // row6 shoes
    [KS,KS,KS,_,_,KS,KS,_],   // row7
    [KS,KS,KS,_,_,KS,KS,_],   // row8
    [Kd,Kd,Kd,_,_,Kd,Kd,_],   // row9 sole
];

// Left walk B: BACK leg steps forward, FRONT leg trails.
// Mirror of walk A horizontally.
const LEGS_LEFT_WALKB = LEGS_LEFT_WALKA.map(r => r.slice().reverse());

// Back walk legs: same as front (symmetric from behind).
const LEGS_BACK_WALKA = LEGS_FRONT_WALKA;
const LEGS_BACK_WALKB = LEGS_FRONT_WALKB;

// ============================================================
// Frame assembly helpers
// ============================================================

// Arm pixels for front/back views.
// torsoTopY = row where torso starts. lOff/rOff = x swing offset for walk.
function placeArmsDown(frame, torsoTopY, lOff, rOff) {
    for (let i = 1; i <= 3; i++) {
        setpx(frame, torsoTopY + i, 10 + lOff, JL);
        setpx(frame, torsoTopY + i, 21 + rOff, JD);
    }
    // hand pixel one row lower
    setpx(frame, torsoTopY + 4, 10 + lOff, sk);
    setpx(frame, torsoTopY + 4, 21 + rOff, sk);
}

// Left profile brim protrusion.
// 3px wide (cols 7-9), 2 rows thick.
// brimTopY = the teal stripe row in frame coords.
// Row brimTopY   = brim top face (CW cream — same level as teal band).
// Row brimTopY+1 = brim underside (Cw shadow).
function placeBrimLeft(frame, brimTopY) {
    // Top of brim (cream, same row as teal stripe)
    setpx(frame, brimTopY,   7, CW);
    setpx(frame, brimTopY,   8, CW);
    setpx(frame, brimTopY,   9, CW);
    // Underside of brim (shadow tone)
    setpx(frame, brimTopY+1, 7, Cw);
    setpx(frame, brimTopY+1, 8, Cw);
    setpx(frame, brimTopY+1, 9, Cw);
}

// Forward toe for left idle/walk.
// Leg front edge is at leftX (frame). Toe extends 2px further left at frame cols leftX-2, leftX-1.
// For LEGS_LEFT_IDLE/WALKB at leftX=13: toe at cols 11-12.
// For LEGS_LEFT_WALKA at leftX=12: toe at cols 10-11.
function placeToeLeft(frame, shoeTopY, toeX) {
    // 2px toe: toeX and toeX+1
    for (let dy = 0; dy < 3; dy++) {
        const color = (dy < 2) ? KS : Kd;
        setpx(frame, shoeTopY + dy, toeX,     color);
        setpx(frame, shoeTopY + dy, toeX + 1, color);
    }
}

// ============================================================
// Vertical layout constants
// ============================================================
// All positions are for IDLE. Walk = everything -1 (body bob).
//
// LEFT view:
//   HEAD_LEFT (12 rows) at headY=8   → rows 8-19
//   TORSO_LEFT (5 rows) at torsoY=20 → rows 20-24  (butts against head row 19)
//   LEGS_LEFT  (10 rows) at legsY=25 → rows 25-34
//   Shoe rows: legsY+6=31 to legsY+9=34
//   ToeLeft shoe start: legsY+6
//   Brim row: headY+4=12 (teal stripe row in frame)
//
// DOWN/UP view:
//   CAP (8 rows) at capY=8     → rows 8-15
//   FACE (6 rows) at faceY=16  → rows 16-21  (face bottom row 21)
//   Eyes at faceY+2=18
//   TORSO (5 rows) at torsoY=22 → rows 22-26  (butts against face bottom)
//   LEGS (10 rows) at legsY=27  → rows 27-36

const L_HEAD_Y   = 8;
const L_TORSO_Y  = 20;  // = L_HEAD_Y + 12 (head height)
const L_LEGS_Y   = 25;  // = L_TORSO_Y + 5
const L_SHOE_Y   = L_LEGS_Y + 6;   // first shoe row
const L_BRIM_Y   = L_HEAD_Y + 4;   // teal stripe row = brim top

const D_CAP_Y    = 8;
const D_FACE_Y   = 16;
const D_TORSO_Y  = 22;  // = D_FACE_Y + 6 (face height, no neck)
const D_LEGS_Y   = 27;  // = D_TORSO_Y + 5

// ============================================================
// ---- DOWN frames ----
// ============================================================

function buildDownIdle() {
    const f = emptyFrame();
    blit(f, CAP_FRONT,       D_CAP_Y,   10);
    blit(f, FACE_FRONT,      D_FACE_Y,  10);
    setpx(f, D_FACE_Y+2, 13, O); setpx(f, D_FACE_Y+2, 17, O); // eyes
    blit(f, TORSO_FRONT,     D_TORSO_Y, 11);
    blit(f, LEGS_FRONT_IDLE, D_LEGS_Y,  11);
    placeArmsDown(f, D_TORSO_Y, 0, 0);
    return addOutline(f);
}

function buildDownWalkA() {
    const f = emptyFrame();
    const b = -1; // body bob
    blit(f, CAP_FRONT,        D_CAP_Y  +b, 10);
    blit(f, FACE_FRONT,       D_FACE_Y +b, 10);
    setpx(f, D_FACE_Y+2+b, 13, O); setpx(f, D_FACE_Y+2+b, 17, O);
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11);
    blit(f, LEGS_FRONT_WALKA, D_LEGS_Y +b, 10);
    placeArmsDown(f, D_TORSO_Y+b, -1, 1);
    return addOutline(f);
}

function buildDownWalkB() {
    const f = emptyFrame();
    const b = -1;
    blit(f, CAP_FRONT,        D_CAP_Y  +b, 10);
    blit(f, FACE_FRONT,       D_FACE_Y +b, 10);
    setpx(f, D_FACE_Y+2+b, 13, O); setpx(f, D_FACE_Y+2+b, 17, O);
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11);
    blit(f, LEGS_FRONT_WALKB, D_LEGS_Y +b, 12);
    placeArmsDown(f, D_TORSO_Y+b, 1, -1);
    return addOutline(f);
}

// ============================================================
// ---- LEFT frames ----
// ============================================================
//
// HEAD_LEFT  at leftX=10 (frame cols 10-21) — same as front head bounding box.
// Brim top   at frame row L_BRIM_Y (= teal stripe row).
//   placeBrimLeft writes CW at cols 7-9 on the teal row,
//   and Cw at cols 7-9 on the under-brim row (teal row + 1).
//   This is 3px wide, 2 rows thick. The head data continues across cols 10-21
//   on these same rows, so the brim reads as an extension of the cap.
// TORSO_LEFT at leftX=12 (frame cols 12-18).
// LEGS_LEFT_IDLE/WALKB at leftX=13; LEGS_LEFT_WALKA at leftX=12.
// Toe for idle/walkB: frame cols 11-12 (2px left of leg edge at 13).
// Toe for walkA:      frame cols 10-11 (2px left of front-leg edge at 12).

function buildLeftIdle() {
    const f = emptyFrame();
    blit(f, HEAD_LEFT,       L_HEAD_Y,  10);
    placeBrimLeft(f, L_BRIM_Y);              // brim top=row 12, under=row 13
    blit(f, TORSO_LEFT,      L_TORSO_Y, 12);
    blit(f, LEGS_LEFT_IDLE,  L_LEGS_Y,  13);
    placeToeLeft(f, L_SHOE_Y, 11);           // toe at cols 11-12
    return addOutline(f);
}

function buildLeftWalkA() {
    const f = emptyFrame();
    const b = -1;
    blit(f, HEAD_LEFT,       L_HEAD_Y +b, 10);
    placeBrimLeft(f, L_BRIM_Y+b);
    blit(f, TORSO_LEFT,      L_TORSO_Y+b, 12);
    // Walk A: 8-wide component at leftX=11 (front leg cols 11-13, back leg cols 16-18).
    blit(f, LEGS_LEFT_WALKA, L_LEGS_Y +b, 11);
    placeToeLeft(f, L_SHOE_Y+b, 9);           // toe at cols 9-10 (front leg at 11)
    return addOutline(f);
}

function buildLeftWalkB() {
    const f = emptyFrame();
    const b = -1;
    blit(f, HEAD_LEFT,       L_HEAD_Y +b, 10);
    placeBrimLeft(f, L_BRIM_Y+b);
    blit(f, TORSO_LEFT,      L_TORSO_Y+b, 12);
    // Walk B: mirror of walk A. Back leg (now forward) is on the left.
    // Place at leftX=11 also (same component width, mirrored).
    blit(f, LEGS_LEFT_WALKB, L_LEGS_Y +b, 11);
    // Walk B: the mirrored forward leg is now on the LEFT side of the 8-wide component
    // (cols 0-2 after mirror = original cols 5-7 = back leg). No additional toe needed
    // as the mirror already positions the forward shoe on the left side.
    return addOutline(f);
}

// ============================================================
// ---- UP frames ----
// ============================================================

function buildUpIdle() {
    const f = emptyFrame();
    blit(f, CAP_BACK,        D_CAP_Y,   10);
    blit(f, HAIR_BACK,       D_FACE_Y,  10);
    blit(f, TORSO_FRONT,     D_TORSO_Y, 11);
    blit(f, LEGS_FRONT_IDLE, D_LEGS_Y,  11);
    placeArmsDown(f, D_TORSO_Y, 0, 0);
    return addOutline(f);
}

function buildUpWalkA() {
    const f = emptyFrame();
    const b = -1;
    blit(f, CAP_BACK,         D_CAP_Y  +b, 10);
    blit(f, HAIR_BACK,        D_FACE_Y +b, 10);
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11);
    blit(f, LEGS_BACK_WALKA,  D_LEGS_Y +b, 10);
    placeArmsDown(f, D_TORSO_Y+b, -1, 1);
    return addOutline(f);
}

function buildUpWalkB() {
    const f = emptyFrame();
    const b = -1;
    blit(f, CAP_BACK,         D_CAP_Y  +b, 10);
    blit(f, HAIR_BACK,        D_FACE_Y +b, 10);
    blit(f, TORSO_FRONT,      D_TORSO_Y+b, 11);
    blit(f, LEGS_BACK_WALKB,  D_LEGS_Y +b, 12);
    placeArmsDown(f, D_TORSO_Y+b, 1, -1);
    return addOutline(f);
}

// ============================================================
// Build 12 frames
// ============================================================

const frameData = {
    "0,0": buildDownWalkA(),
    "0,1": buildDownIdle(),
    "0,2": buildDownWalkB(),
    "1,0": buildLeftWalkA(),
    "1,1": buildLeftIdle(),
    "1,2": buildLeftWalkB(),
    "2,0": mirrorH(buildLeftWalkA()),
    "2,1": mirrorH(buildLeftIdle()),
    "2,2": mirrorH(buildLeftWalkB()),
    "3,0": buildUpWalkA(),
    "3,1": buildUpIdle(),
    "3,2": buildUpWalkB(),
};

// ============================================================
// Assemble 96x192 sheet
// ============================================================
const SHEET_W = FRAME_W * 3;
const SHEET_H = FRAME_H * 4;

const sheet = [];
for (let y = 0; y < SHEET_H; y++) sheet.push(new Array(SHEET_W).fill(_));

for (let ri = 0; ri < 4; ri++) {
    for (let ci = 0; ci < 3; ci++) {
        const frame = frameData[`${ri},${ci}`];
        const by = ri * FRAME_H, bx = ci * FRAME_W;
        for (let y = 0; y < FRAME_H; y++)
            for (let x = 0; x < FRAME_W; x++)
                sheet[by + y][bx + x] = frame[y][x];
    }
}

// ============================================================
// PNG writer
// ============================================================
function crc32(buf) {
    if (!crc32._t) {
        crc32._t = new Uint32Array(256);
        for (let i = 0; i < 256; i++) {
            let c = i;
            for (let k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
            crc32._t[i] = c;
        }
    }
    let crc = 0xFFFFFFFF;
    for (const b of buf) crc = (crc >>> 8) ^ crc32._t[(crc ^ b) & 0xFF];
    return (crc ^ 0xFFFFFFFF) >>> 0;
}

function chunk(tag, data) {
    const tb = Buffer.from(tag, "ascii");
    const lb = Buffer.allocUnsafe(4); lb.writeUInt32BE(data.length, 0);
    const cb = Buffer.allocUnsafe(4); cb.writeUInt32BE(crc32(Buffer.concat([tb, data])), 0);
    return Buffer.concat([lb, tb, data, cb]);
}

function writePNG(file, pixels, w, h) {
    const sig = Buffer.from([0x89,0x50,0x4E,0x47,0x0D,0x0A,0x1A,0x0A]);
    const ihd = Buffer.allocUnsafe(13);
    ihd.writeUInt32BE(w, 0); ihd.writeUInt32BE(h, 4);
    ihd[8]=8; ihd[9]=6; ihd[10]=0; ihd[11]=0; ihd[12]=0;
    const rows = [];
    for (let y = 0; y < h; y++) {
        const row = Buffer.allocUnsafe(1 + w * 4);
        row[0] = 0;
        for (let x = 0; x < w; x++) {
            const p = pixels[y][x];
            row[1+x*4]=p[0]; row[2+x*4]=p[1]; row[3+x*4]=p[2]; row[4+x*4]=p[3];
        }
        rows.push(row);
    }
    const compressed = zlib.deflateSync(Buffer.concat(rows), {level:9});
    const png = Buffer.concat([sig, chunk("IHDR",ihd), chunk("IDAT",compressed), chunk("IEND",Buffer.alloc(0))]);
    fs.mkdirSync(path.dirname(file), {recursive:true});
    fs.writeFileSync(file, png);
    console.log(`Written: ${file}  (${w}x${h} RGBA, ${png.length} bytes)`);
}

writePNG(OUT_PATH, sheet, SHEET_W, SHEET_H);

const hdr = Buffer.allocUnsafe(24);
const fd = fs.openSync(OUT_PATH, "r");
fs.readSync(fd, hdr, 0, 24, 0);
fs.closeSync(fd);
if (!hdr.slice(0,8).equals(Buffer.from([0x89,0x50,0x4E,0x47,0x0D,0x0A,0x1A,0x0A])))
    throw new Error("Bad PNG signature");
const rw = hdr.readUInt32BE(16), rh = hdr.readUInt32BE(20);
if (rw !== SHEET_W || rh !== SHEET_H) throw new Error(`Dim mismatch: ${rw}x${rh}`);
console.log(`Validation OK: ${rw}x${rh} RGBA`);
