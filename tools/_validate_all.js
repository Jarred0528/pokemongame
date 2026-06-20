"use strict";
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");

function checkScene(relPath) {
    const file = path.join(ROOT, relPath);
    let content;
    try { content = fs.readFileSync(file, "utf8"); }
    catch (e) { console.log("MISSING  " + relPath); return; }

    const extCount = (content.match(/^\[ext_resource/gm) || []).length;
    const subCount = (content.match(/^\[sub_resource/gm) || []).length;
    const lsMatch  = content.match(/load_steps=(\d+)/);
    const ls       = lsMatch ? parseInt(lsMatch[1]) : -1;

    const extIds = [], subIds = [], extRefs = [], subRefs = [];
    let m;
    const reExtDecl = /\[ext_resource [^\]]+id="([^"]+)"/g;
    while ((m = reExtDecl.exec(content)) !== null) extIds.push(m[1]);
    const reExtRef = /ExtResource\("([^"]+)"\)/g;
    while ((m = reExtRef.exec(content)) !== null) extRefs.push(m[1]);
    const reSubDecl = /\[sub_resource [^\]]+id="([^"]+)"/g;
    while ((m = reSubDecl.exec(content)) !== null) subIds.push(m[1]);
    const reSubRef = /SubResource\("([^"]+)"\)/g;
    while ((m = reSubRef.exec(content)) !== null) subRefs.push(m[1]);

    const missingExt = extRefs.filter(function(r) { return extIds.indexOf(r) === -1; });
    const missingSub = subRefs.filter(function(r) { return subIds.indexOf(r) === -1; });
    const expected = extCount + subCount;
    const ok = (ls === expected) && missingExt.length === 0 && missingSub.length === 0;

    console.log((ok ? "OK   " : "ERR  ") + relPath);
    if (ls !== expected)          console.log("     load_steps declared=" + ls + " expected=" + expected);
    if (missingExt.length > 0)    console.log("     MISSING ext ids: " + missingExt.join(", "));
    if (missingSub.length > 0)    console.log("     MISSING sub ids: " + missingSub.join(", "));
    if (ok)                       console.log("     ext=" + extCount + " sub=" + subCount + " refs OK");
}

const scenes = [
    "scenes/littleroot_town.tscn",
    "scenes/player.tscn",
    "scenes/battle/arena.tscn",
    "scenes/battle/projectile.tscn",
    "scenes/battle/aoe_hitbox.tscn",
    "scenes/battle/melee_hitbox.tscn",
    "scenes/creatures/battle_creature.tscn",
    "scenes/creatures/wild_starter.tscn",
    "scenes/trainer/trainer_battle.tscn",
    "scenes/trainer/npc_trainer.tscn",
    "scenes/ui/battle_ui.tscn",
];

scenes.forEach(checkScene);
