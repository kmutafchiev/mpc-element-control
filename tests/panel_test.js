// Unit tests for live-device/mpc-element-panel.js; run.sh joins the shim, the panel and this file.
var R = [], checks = 0, fails = 0;
function ok(c, m) { checks++; if (!c) { fails++; R.push("FAIL " + m); } }
function eq(a, b, m) { ok(JSON.stringify(a) == JSON.stringify(b), m + ": wanted " + JSON.stringify(b) + ", got " + JSON.stringify(a)); }
function msg(n) { messagename = n; anything.apply(null, [].slice.call(arguments, 1)); }
function last(o) { for (var i = OUT.length - 1; i >= 0; i--) if (OUT[i][0] == o) return OUT[i]; }
function down(r) { onclick(r[0] + r[2] / 2, r[1] + r[3] / 2, 1, 0, 0); }
function click(r) { down(r); ondrag(r[0] + r[2] / 2, r[1] + r[3] / 2, 0); }
function shift(r) { onclick(r[0] + 5, r[1] + 5, 1, 0, 1); }
function colour(v) { return paletteCell(v); }
function texts() { TEXTS = []; paint(); return TEXTS; }
var saved = function (i) { return decodePreset(storedData[i]); };

preset(1); preset(0); brightness(100); eq(OUT.length, 0, "a set restoring its preset number must not overwrite saved presets");
ready(); ok(!OUT.some(function (o) { return o[0] == 0; }), "nothing is sent before the link is there"); linked();
var FACTORY = OUT.filter(function (o) { return o[1] == "/mpc/cfg"; })[0][2];
eq(FACTORY.length, 148, "configuration length"); eq(FACTORY.slice(0, 5), [1, -1, 1, 37, 10], "pad 1"); eq(FACTORY.slice(80, 84), [0, 1, 53, 1], "Tap");
ok(OUT.some(function (o) { return o[0] == 2; }), "asks for the stored presets");

// saving
eq(decodePreset(encodePreset(factoryPreset())), factoryPreset(), "save format round trip");
ok(/^c[0-9a-f]{330}$/.test(encodePreset(factoryPreset())), "save format is one word");
["", "junk", 0, null, encodePreset(factoryPreset()).slice(0, -1), "c" + new Array(331).join("f")].forEach(function (s) { ok(decodePreset(s) === null, "rejects bad data " + String(s).slice(0, 9)); });
[["rest", 64], ["hit", 64], ["type", 3], ["number", 128], ["channel", 0], ["channel", 17]].forEach(function (b) { var p = factoryPreset(); p[4][b[0]] = b[1]; ok(decodePreset(encodePreset(p)) === null, "rejects " + b.join(" ")); });
eq(presets.length, 16, "16 presets");

// colours
click(controlArea(0)); click(colour(56)); eq([presets[0][0].rest, saved(0)[0].rest, last(0)[2][0]], [56, 56, 56], "rest colour set, saved, sent");
click(AREAS.hitTab); click(colour(7)); eq([presets[0][0].hit, presets[0][0].rest], [7, 56], "hit colour is separate");
click(AREAS.byForce); eq(presets[0][0].hit, -1, "by force on"); click(AREAS.byForce); eq(presets[0][0].hit, 56, "by force off"); click(AREAS.restTab);
for (var v = 0; v < 64; v++) { click(colour(v)); if (presets[0][0].rest != v) ok(0, "palette cell " + v); }
brightness(50); presets[0][0].rest = 63; presets[0][1].rest = 9; sendConfiguration(); eq([last(0)[2][0], last(0)[2][5], presets[0][0].rest], [36, 9, 63], "half brightness, dim colours stay visible");
brightness(0); eq([last(0)[2][0], last(0)[2][1]], [0, 0 + presets[0][0].hit * 0], "brightness 0 is dark"); brightness(100);
eq(dimmed(-1), -1, "brightness leaves by force alone");

// selecting and mapping
click(controlArea(3)); shift(controlArea(1)); eq(selection, [1, 3], "shift-click adds"); shift(controlArea(3)); eq(selection, [1], "and removes"); shift(controlArea(1)); eq(selection, [1], "never empty");
shift(controlArea(20)); eq(selection, [20], "pads and buttons do not mix");
ondblclick(controlArea(0)[0] + 5, controlArea(0)[1] + 5); eq(selection.length, 16, "double-click selects all pads");
down(AREAS.number); ondrag(400, AREAS.number[1] + 9 + 3, 1); ondrag(0, 0, 0); eq([saved(0)[0].number, saved(0)[15].number], [36, 51], "consecutive notes");
down(AREAS.number); ondrag(400, -9999, 1); ondrag(0, 0, 0); eq([presets[0][0].number, presets[0][15].number], [112, 127], "top of the range");
click(AREAS.number); eq(presets[0][0].number, 112, "a click without a drag changes nothing");
down(AREAS.channel); ondrag(400, 9999, 1); ondrag(0, 0, 0); eq(presets[0][5].channel, 1, "channel stops at 1");
click(controlArea(23)); click(AREAS.sendsNote); eq(presets[0][23].type, 1, "Rec as note"); click(AREAS.sendsNothing); eq(presets[0][23].type, 0, "Rec off"); click(AREAS.alwaysLit); eq(last(0)[2][80 + 7 * 4], 1, "Rec always lit");
click(controlArea(19)); click(AREAS.alwaysLit); eq(presets[0][19].rest, 0, "Undo has no light to set");

// presets
click(AREAS.copy); preset(15); click(AREAS.paste); eq(presets[15], presets[0], "copy and paste"); eq(last(1)[1], 15, "stored as preset 16");
click(AREAS.factory); eq(presets[15], factoryPreset(), "factory settings"); ok(encodePreset(presets[0]) != encodePreset(factoryPreset()), "other presets untouched");
preset(99); eq(currentPreset, 15, "preset number is limited"); preset(-3); eq(currentPreset, 0, "at both ends");
preset(4); click(controlArea(0)); down(colour(56)); preset(5); eq(saved(4)[0].rest, 56, "switching mid-drag saves the edit"); ondrag(300, 60, 1); eq(presets[5][0].rest, 1, "and the drag stops");
var s = encodePreset(presets[0]); recall(9, s); eq(presets[9], presets[0], "preset loaded from the Live set"); recall(9, 0); recall(77, s); eq(presets[9], presets[0], "bad stored values ignored");
var n = OUT.length; recall(5, encodePreset(presets[0])); ok(OUT.length > n && last(0)[2][3] == presets[0][0].number, "loading the current preset sends it");
n = OUT.length; sendConfiguration(); eq(OUT.length, n, "an unchanged configuration is not sent again");

// the app
msg("/mpc/hello"); eq(OUT.length, n + 1, "sent again when the app starts");
msg("/mpc/status", 2); ok(texts().indexOf("Default mode") >= 0, "shows default mode"); msg("/mpc/status", 1); ok(texts().indexOf("Low power") >= 0, "shows low power"); msg("/mpc/status", 3); ok(texts().indexOf("Not responding") >= 0, "shows a frozen Element"); msg("/mpc/status", 0); ok(texts().indexOf("No Element") >= 0, "shows no Element");
for (var i = 0; i < 4; i++) tick(); ok(texts().indexOf("App not running") >= 0, "notices the app is gone"); n = OUT.length; msg("/mpc/status", 2); ok(OUT.slice(n).some(function (o) { return o[1] == "/mpc/cfg"; }), "sends again when it returns");
n = OUT.length; linkbusy(); preset(1); preset(0); tick(); eq(OUT.length, n, "a second copy of the device sends nothing"); ok(texts().indexOf("Open elsewhere") >= 0, "and says so"); linked(); ok(OUT.length > n && last(0)[1] == "/mpc/ping", "until the first one is gone"); msg("/mpc/status", 2);
msg("/mpc/press", 5, 1); eq([selection, held[5]], [[5], true], "a press selects"); msg("/mpc/press", 5, 0); ok(!held[5], "release");
click(AREAS.selectByPressing); msg("/mpc/press", 6, 1); eq(selection, [5], "unless turned off"); msg("/mpc/press", 99, 1); eq(selection, [5], "unknown control ignored");

// drawing never fails, whatever is selected
for (i = 0; i < CONTROL_COUNT; i++) { selection = [i]; editsHitColor = i % 2; paint(); } selection = [0, 1, 2]; paint(); ok(1, "drawing");
eq([NOTE_NAMES[60 % 12] + (60 / 12 - 2), describeOutput({ type: 1, number: 60 }), describeOutput({ type: 2, number: 7 }), describeOutput({ type: 0 })], ["C3", "C3", "CC 7", "off"], "names");
// buttons do not overlap
for (i = 0; i < CONTROL_COUNT; i++) for (var j = i + 1; j < CONTROL_COUNT; j++) { var a = controlArea(i), b = controlArea(j); if (a[0] < b[0] + b[2] && b[0] < a[0] + a[2] && a[1] < b[1] + b[3] && b[1] < a[1] + a[3]) ok(0, "controls " + i + " and " + j + " overlap"); }

R.push("panel: " + checks + " checks, " + fails + " failed"); R.push("FACTORY " + JSON.stringify(FACTORY)); R.join("\n");
