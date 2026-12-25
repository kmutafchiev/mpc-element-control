// Stand-ins for the parts of Max that mpc-element-panel.js uses.
var OUT = [], messagename = "", TEXTS = [];
function outlet() { OUT.push(JSON.parse(JSON.stringify([].slice.call(arguments)))); }
function arrayfromargs(a) { return [].slice.call(a); }
var mgraphics = { text_measure: function (s) { return [String(s).length * 5, 10]; }, show_text: function (s) { TEXTS.push(String(s)); } };
["init", "redraw", "set_source_rgba", "rectangle_rounded", "fill", "stroke", "set_line_width", "select_font_face", "set_font_size", "move_to"].forEach(function (n) { mgraphics[n] = function () {}; });
