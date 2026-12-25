// Tests live-device/mpc-element-link.js in real Node, with a stand-in for Max and real sockets on spare ports.
const assert = require("assert"), dgram = require("dgram"), os = require("os"), path = require("path"), Module = require("module");
const APP = 39021, PANEL = 39022;
process.env.MPC_APP_PORT = APP; process.env.MPC_PANEL_PORT = PANEL;
const heard = [], handlers = {};
const max = { outlet: (...m) => heard.push(m), post: () => {}, addHandler: (n, f) => { handlers[n] = f; }, POST_LEVELS: {} };
const load = Module._load;
Module._load = (name, ...rest) => (name === "max-api" ? max : load(name, ...rest));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
// Waits for something expected; "nothing arrives" needs a fixed pause instead.
const until = async (done) => { for (let i = 0; i < 500 && !done(); i++) await wait(10); };
const bound = (s, port, address) => new Promise((r) => s.bind({ port, address, exclusive: true }, r));
const osc = (address, ...n) => {
  const pad = (s) => Buffer.from(s + "\0".repeat(4 - (s.length % 4)), "latin1"), v = Buffer.alloc(n.length * 4);
  n.forEach((x, i) => v.writeInt32BE(x, i * 4)); return Buffer.concat([pad(address), pad(`,${"i".repeat(n.length)}`), v]);
};
let checks = 0; const eq = (a, b, m) => { checks++; assert.deepStrictEqual(a, b, m); };
(async () => {
  const app = dgram.createSocket("udp4"), sender = dgram.createSocket("udp4"), received = [];
  app.on("message", (m) => received.push(m)); await bound(app, APP, "127.0.0.1");
  const first = dgram.createSocket("udp4"); await bound(first, PANEL, "127.0.0.1");
  require(path.resolve(process.argv[2])); await until(() => heard.length);
  eq(heard.splice(0), [["linkbusy"]], "a second copy is told");
  handlers["/mpc/ping"](); await wait(100); eq(received.length, 0, "and sends nothing");
  first.close(); await until(() => heard.some((m) => m[0] === "linked")); heard.splice(0, heard.length - 1); eq(heard.splice(0), [["linked"]], "it takes over when the first is gone");

  handlers["/mpc/ping"](); handlers["/mpc/cfg"](56, -1, 1); await until(() => received.length >= 2);
  eq(received.map((b) => b.toString("hex")), [osc("/mpc/ping"), osc("/mpc/cfg", 56, -1, 1)].map((b) => b.toString("hex")), "messages to the app");
  const to = (b, address = "127.0.0.1") => new Promise((r) => sender.send(b, PANEL, address, () => r()));
  await to(osc("/mpc/status", 2)); await to(osc("/mpc/press", 5, 1)); await to(osc("/mpc/hello")); await until(() => heard.length >= 3);
  eq(heard.splice(0), [["/mpc/status", 2], ["/mpc/press", 5, 1], ["/mpc/hello"]], "messages from the app");

  const press = osc("/mpc/press", 5, 1);
  for (const b of [osc("preset", 3), osc("recall", 0, 1), osc("brightness", 0), osc("linkbusy"), osc("/mpc/press", 5), osc("/mpc/status", 1, 2), osc("constructor"),
    osc("/mpc/cfg", 1), Buffer.alloc(0), Buffer.from("/mpc/status"), Buffer.concat([press, Buffer.alloc(4)]), ...Array.from(press, (_, i) => press.subarray(0, i))]) await to(b);
  for (let i = 0; i < 3000; i++) await to(Buffer.from(Array.from({ length: i % 40 }, () => Math.floor(Math.random() * 256))));
  await wait(200); eq(heard.splice(0), [], "everything else is dropped");

  const outside = Object.values(os.networkInterfaces()).flat().filter((a) => a.family === "IPv4" && !a.internal);
  for (const a of outside) await to(osc("/mpc/press", 1, 1), a.address);
  await wait(200); eq(heard.splice(0), [], "the network address is closed");
  console.log(`link: ${checks} checks, 0 failed${outside.length ? "" : " (no network, so its address was not tried)"}`); process.exit(0);
})().catch((e) => { console.log(`FAIL link: ${e.message}`); process.exit(1); });
