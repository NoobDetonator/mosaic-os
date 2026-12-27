# Status and limits

It helps to know where this system was built and tested, so you do not
waste time thinking it is your fault when something behaves differently.

## Where it was tested

Mosaic was developed and tested on CraftOS-PC, which is CC:Tweaked running
outside the game. It has the real ROM, the real shell, edit, paint and
window API, so it catches almost everything.

But it is not Minecraft. There may be problems in the game that never
showed up here.

## What changes in the game

The in-game computer is slower. It runs a different Lua (Cobalt) and
shares time with the server, so what takes 7 milliseconds here may take
much longer there. You will notice it first in the calculator's 3D view
and in very large block shapes.

The CC version is different too. Today's CraftOS-PC has a newer ROM than
the one in 1.16.5, and accepts things the game would not. On the
development side a checker blocks that beforehand, but no checker catches
everything.

## What only the game can prove

Peripherals. Disk drive, chat box, player detector, ME bridge, monitor:
their code exists and is guarded so it does not break when the peripheral
is missing, but "does not break without it" is not the same as "works with
it".

The network between computers and the relay also only prove themselves on a
server.

## What to do when it goes wrong

If the system stops with an error, the computer restarts by itself in 15
seconds. Press any key before that to stay in the ROM shell. There, create
the file /os/safemode (edit /os/safemode and save it empty): the boot steps
aside until you delete it.

An update cut in half by a restart is undone on the next start, and the
version from before opens.

If a program freezes, Tasks closes it. If the whole screen looks wrong,
Ctrl+Esc opens the Start menu and you can restart from there.

Problems found in the game become fixes in the next updates. That is what
the Update OS app is for: it compares with the repository and downloads
only what changed.
