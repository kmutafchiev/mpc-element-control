// Connects the "MPC Element" device to the MPC Element Control app. Runs in Node for Max, in a process of its own.
//
// Max's own udpreceive accepts messages from the whole network. This script listens on this computer only, and passes on
// nothing but the messages it knows. The messages are OSC over UDP; see app/MPCPanelServer.h.
//
// To the panel:   linked            the connection is ready
//                 linkbusy          another copy of the device is using it
//                 /mpc/status, /mpc/press, /mpc/hello, as sent by the app
// From the panel: /mpc/ping, /mpc/cfg with its values

const dgram = require("dgram");
const Max = require("max-api");

const THIS_COMPUTER = "127.0.0.1";
const APP_PORT = Number(process.env.MPC_APP_PORT) || 9021;      // changed only by the tests
const PANEL_PORT = Number(process.env.MPC_PANEL_PORT) || 9022;
const RETRY_DELAY = 2000;  // milliseconds

const NUMBERS_IN_MESSAGE = { "/mpc/status": 1, "/mpc/press": 2, "/mpc/hello": 0 };

/** Zero-terminated and padded to four bytes, as OSC wants it. */
function encodeString(string) {
  const bytes = Buffer.alloc((Math.floor(string.length / 4) + 1) * 4);
  bytes.write(string, "latin1");
  return bytes;
}

function encodeMessage(address, numbers) {
  const values = Buffer.alloc(numbers.length * 4);
  numbers.forEach((number, index) => values.writeInt32BE(Math.trunc(number), index * 4));
  return Buffer.concat([encodeString(address), encodeString("," + "i".repeat(numbers.length)), values]);
}

/** Returns [address, number...] for a message the app may send, and null for anything else. */
function decodeMessage(packet) {
  const addressEnd = packet.indexOf(0);
  if (addressEnd < 0) return null;
  const address = packet.toString("latin1", 0, addressEnd);
  if (!Object.hasOwn(NUMBERS_IN_MESSAGE, address)) return null;

  const count = NUMBERS_IN_MESSAGE[address];
  const header = Buffer.concat([encodeString(address), encodeString("," + "i".repeat(count))]);
  if (packet.length !== header.length + count * 4 || !packet.subarray(0, header.length).equals(header)) return null;
  const numbers = Array.from({ length: count }, (_, index) => packet.readInt32BE(header.length + index * 4));
  return [address, ...numbers];
}

let socket = null;  // null while not connected

function connect() {
  const candidate = dgram.createSocket("udp4");
  candidate.on("message", (packet) => {
    const message = decodeMessage(packet);
    if (message) Max.outlet(...message);
  });
  candidate.on("error", (error) => {
    socket = null;
    candidate.close();
    if (error.code === "EADDRINUSE") Max.outlet("linkbusy");
    else Max.post(`MPC Element: ${error.message}`, Max.POST_LEVELS.ERROR);
    setTimeout(connect, RETRY_DELAY);
  });
  candidate.bind({ address: THIS_COMPUTER, port: PANEL_PORT, exclusive: true }, () => {
    socket = candidate;
    Max.outlet("linked");
  });
}

function send(address, numbers) {
  if (!socket) return;
  // The callback keeps a missing app from counting as an error; the panel notices by itself.
  socket.send(encodeMessage(address, numbers), APP_PORT, THIS_COMPUTER, () => {});
}

Max.addHandler("/mpc/ping", () => send("/mpc/ping", []));
Max.addHandler("/mpc/cfg", (...numbers) => send("/mpc/cfg", numbers));
connect();
