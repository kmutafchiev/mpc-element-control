MPC Element Control @VERSION@
https://github.com/kmutafchiev/mpc-element-control

Lights, remapping and Ableton Live presets for the Akai MPC Element on Macs with Apple silicon.
Not affiliated with or endorsed by Akai Professional or Ableton.


INSTALL THE APP

1. Move this folder to where it can stay, for example Documents. Live will load the device from here.
2. Open Terminal (in Applications > Utilities).
3. Type   bash   and a space. Do not press Return yet.
4. Drag the file install.sh from this folder into the Terminal window, and press Return.

The installer tells you that Apple has not checked this program, and asks whether you trust it. After that, the app starts,
and starts again at every login. macOS may tell you that a background item was added: that is this app.

Plug in the Element. Its pads should turn dim green.


ADD THE DEVICE TO LIVE (needs a version of Live with Max 9 and Max for Live)

1. Drag "MPC Element.amxd" from the folder "Live device" onto a MIDI track. Keep the three files there together.
2. In Live's settings, under Link, Tempo & MIDI, turn on:
     Track for the input   MPC Element Control
     Sync  for the output  MPC Element Control Lights   (blinks Tap with the tempo)


UPDATE

Install the new version the same way.


REMOVE

Do steps 2 to 4 again, but before pressing Return add a space and the word   remove
Then delete this folder.
