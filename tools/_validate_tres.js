"use strict";
var fs   = require("fs");
var path = require("path");
var root = path.resolve(__dirname, "..");

var files = [
    "resources/moves/ember.tres",
    "resources/moves/fire_punch.tres",
    "resources/moves/quick_attack.tres",
    "resources/species/torchic.tres",
    "resources/species/mudkip.tres",
    "resources/species/treecko.tres",
];

files.forEach(function(f) {
    var fp = path.join(root, f);
    var c;
    try { c = fs.readFileSync(fp, "utf8"); }
    catch(e) { console.log("MISSING  " + f); return; }
    var ext = (c.match(/^\[ext_resource/gm) || []).length;
    var sub = (c.match(/^\[sub_resource/gm) || []).length;
    var lsm = c.match(/load_steps=(\d+)/);
    var ls  = lsm ? parseInt(lsm[1]) : -1;
    var exp = ext + sub;
    var ok  = ls === exp;
    console.log((ok ? "OK  " : "ERR ") + f + " (ext=" + ext + " sub=" + sub + " declared=" + ls + ")");
});
