# The apps

## Terminal

The CC ROM shell inside a window. All the usual programs work here: ls,
edit, lua, pastebin, wget.

After a wget or pastebin, Mosaic asks whether to put what arrived in
Programs. That way it also gets an icon, a shortcut and updates. The
install command opens the Install app.

## Install

Adds, updates and removes programs. It takes the link (or the whole wget
command) and files dragged from your PC onto the window.

The list has two parts: your programs, and what is loose on this computer.

Removing frees the space at once. What the program saved in /home stays.

## Files

Browses the disk, with a sidebar of Places (Home, Desktop, Programs,
Downloads, Images, Documents and Apps) and Disks. A floppy put in the
drive shows up under Disks, and the taskbar tells you.

It opens, renames, copies, cuts, pastes, deletes and creates shortcuts.
What opens each file type is in a single table, so the desktop and the
Start menu open things the same way: .lua asks whether to run or edit,
.nfp goes to paint, the rest to the editor.

Keys: F2 renames, Del deletes, Ctrl+X, Ctrl+C and Ctrl+V move and copy,
Backspace goes up one level, F5 reloads and F9 hides the sidebar. In a
narrow window it hides by itself.

## Folders

A folder opened from the desktop becomes a window of icons, with the same
grid as the desktop. Backspace goes up one level in the same window, to
keep the taskbar tidy.

## Editor

Asks for the file and hands it to the ROM edit, in the same window.

## Network

Shows the state of the relay and lists the other Mosaic computers on the
local network. It needs a modem on the computer to find the neighbours.

## Peripherals

Lists everything connected, on which side, and the methods each one has.
Use it to find the right name before writing code.

## Tasks

What is running, how much memory, and the button to close it. This is
where you kill a frozen program.

## Settings

The topics are in the list on the left: General (computer name, taskbar
clock and wallpaper), Startup, Sound, Relay, Network and Cluster.

Startup has the programs that open with the computer. Click one to tick it.
See Always on, in Getting started.

In Advanced, the See all button lists everything that starts with mosaic.
and lets you edit it by hand.

## Notes and Clock

Notes keeps text in /home. The clock shows real time and game time.

## Calculator

Four tabs: math, block shapes with a drawing and 3D, function graphs, and
stack and chest conversions. It has its own chapter further on.

## Music and Cluster

The player and the panel for several computers have their own chapters.

## Remote control

Sends Lua code to another Mosaic computer over the local network. It asks
for the target ID. The other side needs its network on, and the password
if one was set.

## Update OS

Compares the files here with the repository and downloads only what
changed. Click Check, then Update. Restart at the end.

It only touches the system. Your programs in /apps and your files in /home
stay as they are; to update a program, use Install.

## Wallpaper

Put the image at /home/wallpaper.nfp and turn Wallpaper on in Settings. An
image the size of the screen in characters (51 x 19) draws as usual. A
LARGER one is read in high resolution, with each pixel of the file
becoming a sub-pixel: 102 x 57 on a standard screen.
