# Getting started

Mosaic OS is a window system for the CC:Tweaked computer. It needs an
advanced computer, for the mouse and the colours.

## The desktop

The desktop is the folder /home/desktop. Whatever is in there shows up on
screen: a shortcut, a folder or a file.

DOUBLE click opens. A single click only selects, on purpose: otherwise you
could not pick an icon to rename or delete it without opening the program.

RIGHT click on an icon to open, rename, delete or see its properties. On
the empty space you get: new folder, new shortcut, new program, paste,
update, terminal, settings and about.

On the keyboard, the arrows move between icons and Enter opens the
selected one.

To put a program on the desktop, right-click it in the Start menu and
choose Create shortcut.

The name of the computer is in the top right corner. Change it in
Settings.

## Windows

The title bar has three buttons on the right:

- _ minimises to the bar at the bottom
- The triangle maximises, and another click restores. Double click on the
  title bar does the same
- x closes at once: save what you want to keep first

Drag the title bar to move the window, and drag it with the RIGHT button
to resize.

Each program has a button on the taskbar, in the order they were opened:
click to bring it to the front, click again to minimise. The window in
focus has its button pressed in. If they do not all fit, the last one
becomes +N and opens Tasks.

## The Start menu

The Start button in the bottom left corner opens the full list of
programs, plus the keyboard pointer, Shut down, Restart and Exit to the
shell.

Not every program has an icon on the desktop. The others are in the menu
and in the Programs folder, along with the ones you install.

## Adding programs

The **Install** app adds and removes programs. Paste a link or drag a file
from your PC. What you install stays outside the system: updating Mosaic
does not erase it.

To make your own, read the **Writing programs** guide.

## Keyboard

The whole system works without a mouse.

- Ctrl+Esc opens the Start menu
- Alt+Tab switches windows
- Alt+F4 closes the window in focus
- Alt+M turns the keyboard pointer on
- Tab and Shift+Tab move between the fields of a program
- Enter triggers the default button, Esc the cancel one
- Hold Alt to light up the shortcut letter of each button, and press the
  letter to trigger it

Ctrl+T, Ctrl+R and Ctrl+S are left out on purpose: CC:Tweaked itself grabs
them when held, and shuts down or restarts the computer.

## The keyboard pointer

CC does not report mouse movement, only clicks and drags. So there is no
pointer that follows the mouse.

What exists is a pointer driven by the keyboard: Alt+M turns it on, the
arrows move it (hold the key to go faster), Enter clicks, Shift+Enter
right-clicks and Esc turns it off. While it is on, a mark shows on the
taskbar and the arrows belong to the pointer, not to the program in focus.

It lets you use the system on a computer without a mouse, and reach any
corner of the screen without leaving the keyboard.

## Appearance

The system has a single look, with the Windows 95 colours. To get them it
remaps some of the 16 CC colours, so ROM programs like paint show those
colours while Mosaic is running. Leaving through the Start menu brings the
normal colours back.

## Always on

CC turns a computer that was on back on by itself when the server
restarts or its chunk loads again. Mosaic then opens the programs you
ticked in Settings, Startup.

Those programs also open again if they crash: after 5 seconds, then 10,
20, up to a minute if they keep crashing. Close one with the x and it stays
closed until the next start. What went wrong is written in
/os/var/log/crash.log.

Three things Mosaic cannot do:

- Run in an unloaded chunk. Nothing runs there. To never stop, force-load
  the chunk of the computer and of the machines it controls, for example on
  the FTB Chunks map.
- Turn itself on after Shut down. A computer that was off stays off.
- Remember what a program was doing. It starts from the beginning, so it
  must save to disk whatever it needs.

## If something freezes

Every program is a cooperative coroutine. If one of them loops without
waiting for an event, the whole computer stops and CC aborts it in about 7
seconds.

Open Tasks from the menu to see what is running and close the culprit.

## If the system does not start

If Mosaic itself stops with an error, the computer restarts in 15 seconds.
Press any key before that to stay in the ROM shell.

There, create the file /os/safemode and restart: the startup skips Mosaic.
Delete the file to go back to normal.

From there you can run the installer again or use edit to investigate.
