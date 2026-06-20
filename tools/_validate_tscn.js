"use strict";
const fs = require("fs");

function checkScene(file) {
    const content = fs.readFileSync(file, "utf8");
    const extCount = (content.match(/^\[ext_resource/gm) || []).length;
    const subCount = (content.match(/^\[sub_resource/gm) || []).length;
    const lsMatch = content.match(/load_steps=(\d+)/);
    const ls = lsMatch ? parseInt(lsMatch[1]) : -1;

    const extIds = [];
    let m;
    const reExtDecl = /\[ext_resource [^\]]+id="([^"]+)"/g;
    while ((m = reExtDecl.exec(content)) !== null) extIds.push(m[1]);

    const extRefs = [];
    const reExtRef = /ExtResource\("([^"]+)"\)/g;
    while ((m = reExtRef.exec(content)) !== null) extRefs.push(m[1]);

    const subIds = [];
    const reSubDecl = /\[sub_resource [^\]]+id="([^"]+)"/g;
    while ((m = reSubDecl.exec(content)) !== null) subIds.push(m[1]);

    const subRefs = [];
    const reSubRef = /SubResource\("([^"]+)"\)/g;
    while ((m = reSubRef.exec(content)) !== null) subRefs.push(m[1]);

    const missingExt = extRefs.filter(function(r) { return extIds.indexOf(r) === -1; });
    const missingSub = subRefs.filter(function(r) { return subIds.indexOf(r) === -1; });

    const expected = extCount + subCount;
    console.log(file.split("/").pop() + ":");
    console.log("  ext_resources: " + extCount + " | sub_resources: " + subCount);
    console.log("  load_steps declared: " + ls + " | expected: " + expected + " " + (ls === expected ? "(OK)" : "(MISMATCH!)"));
    if (missingExt.length) console.log("  MISSING ext ids: " + missingExt.join(", "));
    if (missingSub.length) console.log("  MISSING sub ids: " + missingSub.join(", "));
    if (!missingExt.length && !missingSub.length) console.log("  All resource references resolve OK");
}

checkScene("C:/users/jarred/source/repos/pokemon-game-godot/scenes/test_map.tscn");
checkScene("C:/users/jarred/source/repos/pokemon-game-godot/scenes/player.tscn");
