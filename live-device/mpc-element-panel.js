// Panel for the "MPC Element" Max for Live device. Talks to the MPC Element Control app through
// mpc-element-link.js.
//
// Sections: controls, presets, talking to the app, messages from the patch, layout, drawing, editing, mouse.
// Runs in Max's jsui object, so it is written in ES5. Functions that Max calls by name are marked "Called by Max".

/* exported ready, linked, linkbusy, tick, preset, brightness, recall, anything, paint, onclick, ondrag, ondblclick */

autowatch = 0;
inlets = 1;
outlets = 3;
var TO_APP = 0;              // to mpc-element-link.js
var TO_STORAGE = 1;          // "<preset index> <data>", kept in hidden parameters of the Live set
var REQUEST_STORAGE = 2;     // a bang makes the hidden parameters send their data

// ---------------------------------------------------------------------------------------------------- Controls
// Controls are numbered pads first, then buttons, as in the app (MPCProtocol.h).

var PAD_COUNT = 16;
var PAD_NOTES = [37, 36, 42, 82, 40, 38, 46, 44, 48, 47, 45, 43, 49, 55, 51, 53];
var PAD_CHANNEL = 10;

var SENDS_NOTHING = 0, SENDS_NOTE = 1, SENDS_CC = 2;
var LEFT = 0, BOTTOM = 1, RIGHT = 2;

var BUTTONS = [
  { label: "Tap", type: SENDS_NOTE, number: 53, light: "red", side: LEFT, place: 0 },
  { label: "Full Lvl", type: SENDS_NOTE, number: 39, light: "red", side: LEFT, place: 1 },
  { label: "16 Lvl", type: SENDS_NOTE, number: 40, light: "red", side: LEFT, place: 2 },
  { label: "Undo", type: SENDS_NOTE, number: 67, light: null, side: LEFT, place: 3 },
  { label: "Erase", type: SENDS_NOTE, number: 9, light: null, side: LEFT, place: 4 },
  { label: "Repeat", type: SENDS_NOTE, number: 11, light: null, side: LEFT, place: 5 },
  { label: "Main", type: SENDS_NOTE, number: 52, light: null, side: BOTTOM, place: 0 },
  { label: "Rec", type: SENDS_CC, number: 119, light: "red", side: BOTTOM, place: 1 },
  { label: "Dub", type: SENDS_CC, number: 114, light: "red", side: BOTTOM, place: 2 },
  { label: "Stop", type: SENDS_CC, number: 117, light: null, side: BOTTOM, place: 3 },
  { label: "Play", type: SENDS_CC, number: 118, light: "green", side: BOTTOM, place: 4 },
  { label: "Start", type: SENDS_CC, number: 113, light: null, side: BOTTOM, place: 5 },
  { label: "Bank", type: SENDS_NOTE, number: 121, light: null, side: RIGHT, place: 0 },
  { label: "Track +", type: SENDS_NOTE, number: 120, light: null, side: RIGHT, place: 1 },
  { label: "Track -", type: SENDS_NOTE, number: 119, light: null, side: RIGHT, place: 2 },
  { label: "Mute", type: SENDS_NOTE, number: 117, light: "red", side: RIGHT, place: 3 },
  { label: "Solo", type: SENDS_NOTE, number: 118, light: "red", side: RIGHT, place: 4 }
];
var CONTROL_COUNT = PAD_COUNT + BUTTONS.length;

function isPad(control) { return control < PAD_COUNT; }
function buttonOf(control) { return BUTTONS[control - PAD_COUNT]; }
function limit(value, low, high) { return Math.max(low, Math.min(high, value)); }

// Pad colours are 8 * red + green, each 0-7.
var COLOR_COUNT = 64;
var BY_FORCE = -1;           // a hit colour that follows how hard the pad is hit
var RED = 56, GREEN = 7;
function redOf(color) { return color >> 3; }
function greenOf(color) { return color & 7; }
function makeColor(red, green) { return red * 8 + green; }

// ---------------------------------------------------------------------------------------------------- Presets
// A preset is a list with one entry per control:
//   rest    pad: colour at rest; button: 1 if always lit
//   hit     pad: colour when hit, or BY_FORCE; unused for buttons
//   type, number, channel    what the control sends

var PRESET_COUNT = 16;       // keep in step with PRESETS in build.py
var FIELDS = ["rest", "hit", "type", "number", "channel"];

function factoryPreset() {
  var controls = [], i;
  for (i = 0; i < PAD_COUNT; i++) {
    controls.push({ rest: 1, hit: BY_FORCE, type: SENDS_NOTE, number: PAD_NOTES[i], channel: PAD_CHANNEL });
  }
  for (i = 0; i < BUTTONS.length; i++) {
    controls.push({ rest: 0, hit: BY_FORCE, type: BUTTONS[i].type, number: BUTTONS[i].number, channel: 1 });
  }
  return controls;
}

var presets = [];
var storedData = [];         // what the Live set holds for each preset, "" if unknown
for (var index = 0; index < PRESET_COUNT; index++) {
  presets.push(factoryPreset());
  storedData.push("");
}
var currentPreset = 0;
function currentSettings() { return presets[currentPreset]; }

// Saved as one word, so that it fits a parameter: "c", then two hexadecimal digits per field. "ff" is BY_FORCE.
// Live sets depend on this format.
var DIGITS_PER_CONTROL = FIELDS.length * 2;

function toHex(value) {
  var byte = value === BY_FORCE ? 255 : value;
  return (byte < 16 ? "0" : "") + byte.toString(16);
}

function encodePreset(controls) {
  var data = "c";
  for (var i = 0; i < CONTROL_COUNT; i++) {
    for (var k = 0; k < FIELDS.length; k++) data += toHex(controls[i][FIELDS[k]]);
  }
  return data;
}

function isValid(settings) {
  return settings.rest < COLOR_COUNT && settings.hit < COLOR_COUNT && settings.type <= SENDS_CC &&
    settings.number <= 127 && settings.channel >= 1 && settings.channel <= 16;
}

// Returns null for anything that is not a complete, valid preset.
function decodePreset(data) {
  if (typeof data != "string" || data.length != 1 + CONTROL_COUNT * DIGITS_PER_CONTROL || !/^c[0-9a-f]+$/.test(data)) return null;
  var controls = [];
  for (var i = 0; i < CONTROL_COUNT; i++) {
    var settings = {};
    for (var k = 0; k < FIELDS.length; k++) {
      settings[FIELDS[k]] = parseInt(data.substr(1 + i * DIGITS_PER_CONTROL + k * 2, 2), 16);
    }
    if (settings.hit == 255) settings.hit = BY_FORCE;
    if (!isValid(settings)) return null;
    controls.push(settings);
  }
  return controls;
}

function storeCurrentPreset() {
  var data = encodePreset(currentSettings());
  if (data == storedData[currentPreset]) return;
  storedData[currentPreset] = data;
  outlet(TO_STORAGE, currentPreset, data);
}

// ---------------------------------------------------------------------------------------------------- Talking to the app

var STATUS_UNKNOWN = -1;     // no word from the app
var STATUS_BUSY = -2;        // another copy of the device is connected
var STATUS_TEXTS = {};
STATUS_TEXTS[STATUS_UNKNOWN] = { text: "App not running", color: [1, 0.35, 0.3] };
STATUS_TEXTS[STATUS_BUSY] = { text: "Open elsewhere", color: [1, 0.7, 0.2] };
STATUS_TEXTS[0] = { text: "No Element", color: [1, 0.7, 0.2] };
STATUS_TEXTS[1] = { text: "Low power", color: [0.4, 0.9, 0.4] };
STATUS_TEXTS[2] = { text: "Default mode", color: [0.4, 0.9, 0.4] };
STATUS_TEXTS[3] = { text: "Not responding", color: [1, 0.35, 0.3] };
var SECONDS_WITHOUT_ANSWER = 2;

var isReady = false;         // nothing may be sent while Live is still loading the device
var isLinked = false;        // nor before mpc-element-link.js has connected
var brightnessPercent = 100;
var status = STATUS_UNKNOWN;
var secondsSinceAnswer = 0;
var lastConfiguration = "";

// A lit colour stays visible until the dial is at 0.
function dimmed(color) {
  if (color == BY_FORCE) return color;
  function scale(level) {
    return level && brightnessPercent > 0 ? Math.max(1, Math.round(level * brightnessPercent / 100)) : 0;
  }
  return makeColor(scale(redOf(color)), scale(greenOf(color)));
}

function configurationValues() {
  var values = [], controls = currentSettings();
  for (var i = 0; i < CONTROL_COUNT; i++) {
    var settings = controls[i];
    if (isPad(i)) values.push(dimmed(settings.rest), dimmed(settings.hit));
    else values.push(settings.rest ? 1 : 0);
    values.push(settings.type, settings.number, settings.channel);
  }
  return values;
}

function sendConfiguration(evenIfUnchanged) {
  if (!isReady || !isLinked) return;
  var values = configurationValues(), text = values.join(" ");
  if (text == lastConfiguration && !evenIfUnchanged) return;
  lastConfiguration = text;
  outlet(TO_APP, "/mpc/cfg", values);
}

function sendPing() {
  if (isReady && isLinked) outlet(TO_APP, "/mpc/ping");
}

function setStatus(newStatus) {
  if (newStatus == status) return;
  status = newStatus;
  mgraphics.redraw();
}

function handleStatus(newStatus) {
  secondsSinceAnswer = 0;
  if (status == STATUS_UNKNOWN) sendConfiguration(true);
  setStatus(newStatus);
}

function handlePress(control, isDown) {
  if (!(control >= 0 && control < CONTROL_COUNT)) return;
  if (isDown) held[control] = true; else delete held[control];
  if (isDown && selectByPressing && !drag) selection = [control];
  mgraphics.redraw();
}

// ---------------------------------------------------------------------------------------------------- Messages from the patch

// Called by Max when the device has loaded.
function ready() {
  isReady = true;
  outlet(REQUEST_STORAGE, "bang");
  sendConfiguration(true);
  sendPing();
  mgraphics.redraw();
}

// Called by Max when mpc-element-link.js has connected, also after it was restarted.
function linked() {
  isLinked = true;
  setStatus(STATUS_UNKNOWN);
  sendConfiguration(true);
  sendPing();
}

// Called by Max when mpc-element-link.js cannot connect because another copy of the device has.
function linkbusy() {
  isLinked = false;
  setStatus(STATUS_BUSY);
}

// Called by Max once a second.
function tick() {
  secondsSinceAnswer++;
  if (secondsSinceAnswer > SECONDS_WITHOUT_ANSWER && isLinked) {
    setStatus(STATUS_UNKNOWN);
  }
  sendPing();
}

// Called by Max when the Preset parameter changes, by hand or by automation.
function preset(number) {
  number = limit(Math.floor(number), 0, PRESET_COUNT - 1);
  if (number == currentPreset) return;
  // Store only an edit in progress. While a set loads, the saved presets may not have arrived yet, and storing would
  // replace them with factory settings.
  if (drag) storeCurrentPreset();
  drag = null;
  currentPreset = number;
  sendConfiguration();
  mgraphics.redraw();
}

// Called by Max when the Brightness parameter changes.
function brightness(percent) {
  brightnessPercent = limit(percent, 0, 100);
  sendConfiguration();
}

// Called by Max with the data of a hidden parameter: when a set loads, and after undo.
function recall(number, data) {
  var loaded = decodePreset(data);
  if (!loaded || number < 0 || number >= PRESET_COUNT || data == storedData[number]) return;
  storedData[number] = data;
  presets[number] = loaded;
  if (number != currentPreset) return;
  sendConfiguration();
  mgraphics.redraw();
}

// Called by Max for every other message: here, those from the app.
function anything() {
  var values = arrayfromargs(arguments);
  if (messagename == "/mpc/status") handleStatus(values[0]);
  else if (messagename == "/mpc/hello") sendConfiguration(true);
  else if (messagename == "/mpc/press") handlePress(values[0], values[1]);
}

// ---------------------------------------------------------------------------------------------------- Layout
// Rectangles are [x, y, width, height]. The panel is 486 x 166.

var PALETTE_X = 248, PALETTE_Y = 42, PALETTE_STEP = 14, PALETTE_CELL = 13;
var SENDS_X = 374;
var AREAS = {
  panel: [0, 0, 486, 166],
  restTab: [PALETTE_X, 22, 32, 15],
  hitTab: [PALETTE_X + 34, 22, 26, 15],
  byForce: [PALETTE_X + 62, 22, 50, 15],
  palette: [PALETTE_X, PALETTE_Y, 8 * PALETTE_STEP, 8 * PALETTE_STEP],
  alwaysLit: [PALETTE_X, 42, 112, 17],
  sendsNote: [SENDS_X, 22, 34, 15],
  sendsCC: [SENDS_X + 36, 22, 34, 15],
  sendsNothing: [SENDS_X + 72, 22, 34, 15],
  number: [SENDS_X, 42, 106, 18],
  channel: [SENDS_X, 63, 106, 18],
  copy: [SENDS_X, 92, 52, 16],
  paste: [SENDS_X + 54, 92, 52, 16],
  factory: [SENDS_X, 111, 106, 16],
  selectByPressing: [SENDS_X, 138, 106, 16]
};

function controlArea(control) {
  if (isPad(control)) return [54 + (control % 4) * 34, 5 + (3 - Math.floor(control / 4)) * 34, 30, 30];
  var button = buttonOf(control);
  if (button.side == BOTTOM) return [20 + button.place * 34, 144, 31, 17];
  return [button.side == LEFT ? 4 : 192, 5 + button.place * 22.6, 44, 18];
}

// More red to the right, more green upwards.
function paletteCell(color) {
  return [PALETTE_X + redOf(color) * PALETTE_STEP, PALETTE_Y + (7 - greenOf(color)) * PALETTE_STEP, PALETTE_CELL, PALETTE_CELL];
}

function colorAt(x, y) {
  var red = limit(Math.floor((x - PALETTE_X) / PALETTE_STEP), 0, 7);
  var green = limit(7 - Math.floor((y - PALETTE_Y) / PALETTE_STEP), 0, 7);
  return makeColor(red, green);
}

function contains(area, x, y) {
  return x >= area[0] && y >= area[1] && x < area[0] + area[2] && y < area[1] + area[3];
}

function controlAt(x, y) {
  for (var i = 0; i < CONTROL_COUNT; i++) if (contains(controlArea(i), x, y)) return i;
  return -1;
}

// ---------------------------------------------------------------------------------------------------- Drawing

var WHITE = [0.93, 0.93, 0.93], GREY = [0.62, 0.62, 0.62], DARK = [0.1, 0.1, 0.1], BLACK = [0.07, 0.07, 0.07];
var BACKGROUND = [0.14, 0.14, 0.14], KEY = [0.25, 0.25, 0.25], UNLIT = [0.2, 0.2, 0.2], ACCENT = [1, 0.68, 0.16];
var FONT_SIZE = 9.5;
var NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"];

mgraphics.init();
mgraphics.relative_coords = 0;
mgraphics.autofill = 0;

function setInk(color) { mgraphics.set_source_rgba(color[0], color[1], color[2], 1); }

function fillArea(area, color, radius) {
  radius = radius || 4;
  setInk(color);
  mgraphics.rectangle_rounded(area[0], area[1], area[2], area[3], radius, radius);
  mgraphics.fill();
}

function outlineArea(area, color, width) {
  setInk(color);
  mgraphics.set_line_width(width);
  mgraphics.rectangle_rounded(area[0], area[1], area[2], area[3], 4, 4);
  mgraphics.stroke();
}

function drawText(string, x, y, color, size) {
  mgraphics.set_font_size(size || FONT_SIZE);
  setInk(color);
  mgraphics.move_to(x, y);
  mgraphics.show_text(string);
}

function textWidth(string, size) {
  mgraphics.set_font_size(size || FONT_SIZE);
  return mgraphics.text_measure(string)[0];
}

function drawCentered(string, area, color, size) {
  var x = area[0] + (area[2] - textWidth(string, size)) / 2;
  drawText(string, x, area[1] + area[3] / 2 + (size || FONT_SIZE) * 0.36, color, size);
}

function drawKey(area, label, isOn) {
  fillArea(area, isOn ? ACCENT : KEY);
  drawCentered(label, area, isOn ? DARK : WHITE);
}

function screenColor(color) {
  if (!color) return UNLIT;
  function glow(level) { return level ? 0.3 + 0.7 * level / 7 : 0; }
  return [glow(redOf(color)), glow(greenOf(color)) * 0.92, 0.05];
}

function readableOn(rgb) {
  return 0.3 * rgb[0] + 0.6 * rgb[1] + 0.1 * rgb[2] > 0.45 ? DARK : WHITE;
}

function noteName(note) { return NOTE_NAMES[note % 12] + (Math.floor(note / 12) - 2); }

function describeOutput(settings) {
  if (settings.type == SENDS_NOTHING) return "off";
  return settings.type == SENDS_CC ? "CC " + settings.number : noteName(settings.number);
}

function drawPad(pad, settings) {
  var area = controlArea(pad);
  var hitColor = settings.hit == BY_FORCE ? RED : settings.hit;
  var fill = screenColor(held[pad] ? hitColor : settings.rest);
  var ink = readableOn(fill);
  fillArea(area, fill);
  drawText(String(pad + 1), area[0] + 3, area[1] + 10, ink, 8);
  drawCentered(describeOutput(settings), [area[0], area[1] + 9, area[2], area[3] - 9], ink, 9);
}

function drawButton(control, settings) {
  var button = buttonOf(control), area = controlArea(control);
  var isLit = button.light && (settings.rest || held[control]);
  fillArea(area, isLit ? screenColor(button.light == "green" ? GREEN : RED) : KEY);
  drawCentered(button.label, area, button.light || held[control] ? WHITE : GREY, 9);
}

function drawControls(controls) {
  for (var i = 0; i < CONTROL_COUNT; i++) {
    if (isPad(i)) drawPad(i, controls[i]); else drawButton(i, controls[i]);
    if (held[i]) outlineArea(controlArea(i), WHITE, 1);
    if (selection.indexOf(i) >= 0) outlineArea(controlArea(i), ACCENT, 2);
  }
}

function drawPalette(chosenColor) {
  for (var color = 0; color < COLOR_COUNT; color++) {
    fillArea(paletteCell(color), color ? screenColor(color) : BLACK, 2);
    if (color == chosenColor) outlineArea(paletteCell(color), WHITE, 2);
  }
  drawText("more red \u2192   more green \u2191", PALETTE_X, 163, GREY, 8);
}

function drawLightSection(control, settings) {
  var title = isPad(control) ? "Pad " + (control + 1) : buttonOf(control).label;
  drawText(selection.length > 1 ? selection.length + " selected" : title, PALETTE_X, 15, WHITE, 11);
  if (isPad(control)) {
    drawKey(AREAS.restTab, "Rest", !editsHitColor);
    drawKey(AREAS.hitTab, "Hit", editsHitColor);
    if (editsHitColor) drawKey(AREAS.byForce, "By force", settings.hit == BY_FORCE);
    drawPalette(editsHitColor ? settings.hit : settings.rest);
  } else if (buttonOf(control).light) {
    drawKey(AREAS.alwaysLit, settings.rest ? "Always lit" : "Lit while pressed", settings.rest);
  } else {
    drawText("This button has no light", PALETTE_X, 54, GREY);
  }
}

function drawOutputSection(settings) {
  drawText("Sends", SENDS_X, 15, WHITE, 11);
  drawKey(AREAS.sendsNote, "Note", settings.type == SENDS_NOTE);
  drawKey(AREAS.sendsCC, "CC", settings.type == SENDS_CC);
  drawKey(AREAS.sendsNothing, "Off", settings.type == SENDS_NOTHING);
  if (settings.type == SENDS_NOTHING) return;

  var isNote = settings.type == SENDS_NOTE;
  var number = settings.number + (isNote ? "  " + noteName(settings.number) : "") + (selection.length > 1 ? "  +1 each" : "");
  fillArea(AREAS.number, DARK);
  drawText(isNote ? "Note" : "CC", SENDS_X + 6, 55, GREY);
  drawText(number, SENDS_X + 40, 55, WHITE);
  fillArea(AREAS.channel, DARK);
  drawText("Channel", SENDS_X + 6, 76, GREY);
  drawText(selectionSharesChannel() ? String(settings.channel) : settings.channel + " *", SENDS_X + 52, 76, WHITE);
}

function drawPresetSection() {
  drawKey(AREAS.copy, "Copy", false);
  drawKey(AREAS.paste, "Paste", false);
  drawKey(AREAS.factory, "Factory settings", false);
  drawKey(AREAS.selectByPressing, "Select by pressing", selectByPressing);
}

function drawStatus() {
  var shown = STATUS_TEXTS[status] || STATUS_TEXTS[STATUS_UNKNOWN];
  drawText(shown.text, 480 - textWidth(shown.text, 8.5), 14, shown.color, 8.5);
}

// Called by Max.
function paint() {
  var controls = currentSettings(), control = selection[0];
  mgraphics.select_font_face("Arial");
  fillArea(AREAS.panel, BACKGROUND, 6);
  drawControls(controls);
  drawLightSection(control, controls[control]);
  drawOutputSection(controls[control]);
  drawPresetSection();
  drawStatus();
}

// ---------------------------------------------------------------------------------------------------- Editing

var selection = [0];         // control numbers in ascending order; pads or buttons, never both, never empty
var editsHitColor = false;   // whether the palette sets the hit colour or the rest colour
var selectByPressing = true;
var held = {};               // controls held on the Element
var copiedPreset = null;     // encoded
var drag = null;             // { kind: "palette" | "number" | "channel", startY, startValue, moved }

function selectionSharesChannel() {
  var controls = currentSettings();
  return selection.every(function (control) { return controls[control].channel == controls[selection[0]].channel; });
}

// Calls change(settings, position in the selection, control) for each selected control.
function changeSelection(change) {
  var controls = currentSettings();
  selection.forEach(function (control, position) { change(controls[control], position, control); });
}

function showChange() {
  sendConfiguration();
  mgraphics.redraw();
}

// While dragging: shows the result at once, but stores it only when the mouse is released.
function previewEdit(change) {
  changeSelection(change);
  showChange();
}

function edit(change) {
  changeSelection(change);
  storeCurrentPreset();
  showChange();
}

function replaceCurrentPreset(newPreset) {
  presets[currentPreset] = newPreset;
  storeCurrentPreset();
  sendConfiguration();
}

function setColorOfSelection(color) {
  previewEdit(function (settings, position, control) {
    if (!isPad(control)) return;
    if (editsHitColor) settings.hit = color; else settings.rest = color;
  });
}

function toggleByForce() {
  var newColor = currentSettings()[selection[0]].hit == BY_FORCE ? RED : BY_FORCE;
  edit(function (settings) { settings.hit = newColor; });
}

function toggleAlwaysLit() {
  var newValue = currentSettings()[selection[0]].rest ? 0 : 1;
  edit(function (settings, position, control) { if (buttonOf(control).light) settings.rest = newValue; });
}

function setOutputType(type) {
  edit(function (settings) { settings.type = type; });
}

function selectControl(control, addToSelection) {
  if (!addToSelection || isPad(control) != isPad(selection[0])) {
    selection = [control];
    return;
  }
  var position = selection.indexOf(control);
  if (position < 0) selection.push(control);
  else if (selection.length > 1) selection.splice(position, 1);
  selection.sort(function (a, b) { return a - b; });
}

function selectAllPads() {
  selection = [];
  for (var pad = 0; pad < PAD_COUNT; pad++) selection.push(pad);
}

// ---------------------------------------------------------------------------------------------------- Mouse

var PIXELS_PER_NUMBER = 3, PIXELS_PER_CHANNEL = 6;

// Both return whether the click was used.
function clickLightSection(x, y) {
  var control = selection[0];
  if (!isPad(control)) {
    if (!buttonOf(control).light || !contains(AREAS.alwaysLit, x, y)) return false;
    toggleAlwaysLit();
  } else if (contains(AREAS.restTab, x, y)) {
    editsHitColor = false;
  } else if (contains(AREAS.hitTab, x, y)) {
    editsHitColor = true;
  } else if (editsHitColor && contains(AREAS.byForce, x, y)) {
    toggleByForce();
  } else if (contains(AREAS.palette, x, y)) {
    drag = { kind: "palette" };
    setColorOfSelection(colorAt(x, y));
  } else {
    return false;
  }
  return true;
}

function clickOutputSection(x, y) {
  var settings = currentSettings()[selection[0]];
  if (contains(AREAS.sendsNote, x, y)) setOutputType(SENDS_NOTE);
  else if (contains(AREAS.sendsCC, x, y)) setOutputType(SENDS_CC);
  else if (contains(AREAS.sendsNothing, x, y)) setOutputType(SENDS_NOTHING);
  else if (settings.type == SENDS_NOTHING) return false;
  else if (contains(AREAS.number, x, y)) drag = { kind: "number", startY: y, startValue: settings.number, moved: false };
  else if (contains(AREAS.channel, x, y)) drag = { kind: "channel", startY: y, startValue: settings.channel, moved: false };
  else return false;
  return true;
}

function clickPresetSection(x, y) {
  if (contains(AREAS.copy, x, y)) copiedPreset = encodePreset(currentSettings());
  else if (contains(AREAS.paste, x, y) && copiedPreset) replaceCurrentPreset(decodePreset(copiedPreset));
  else if (contains(AREAS.factory, x, y)) replaceCurrentPreset(factoryPreset());
  else if (contains(AREAS.selectByPressing, x, y)) selectByPressing = !selectByPressing;
}

// Called by Max.
function onclick(x, y, button, command, shift) {
  drag = null;
  var control = controlAt(x, y);
  if (control >= 0) selectControl(control, shift || command);
  else if (!clickLightSection(x, y) && !clickOutputSection(x, y)) clickPresetSection(x, y);
  mgraphics.redraw();
}

// Several selected controls get consecutive numbers.
function dragNumber(change) {
  var first = limit(drag.startValue + change, 0, 128 - selection.length);
  previewEdit(function (settings, position) { settings.number = first + position; });
}

function dragChannel(change) {
  var channel = limit(drag.startValue + change, 1, 16);
  previewEdit(function (settings) { settings.channel = channel; });
}

// Called by Max while the mouse moves, and with button 0 when it is released.
function ondrag(x, y, button) {
  if (!drag) return;
  if (!button) {
    drag = null;
    storeCurrentPreset();
    return;
  }
  if (drag.kind == "palette") {
    setColorOfSelection(colorAt(x, y));
    return;
  }
  var change = Math.round((drag.startY - y) / (drag.kind == "channel" ? PIXELS_PER_CHANNEL : PIXELS_PER_NUMBER));
  if (!change && !drag.moved) return;  // a click without a movement changes nothing
  drag.moved = true;
  if (drag.kind == "number") dragNumber(change); else dragChannel(change);
}

// Called by Max.
function ondblclick(x, y) {
  var control = controlAt(x, y);
  if (control < 0 || !isPad(control)) return;
  selectAllPads();
  mgraphics.redraw();
}
