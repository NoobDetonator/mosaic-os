# Files and shortcuts

The desktop is a real folder: /home/desktop. Whatever is inside shows on
screen, and whatever you delete from it is really gone.

## Where things are

```
/home/desktop     the desktop
/home/programs    the program shortcuts
/home/downloads   and images, documents
/apps             the installed programs
```

Names have no accents on purpose: the CC font goes byte by byte, and a
UTF-8 name shows up as garbage on screen.

## Single and double click

One click SELECTS. Two clicks OPEN. That way you can pick an icon to
rename, copy or see its properties without opening the program.

On the keyboard: the arrows move around the grid and Enter opens the
selected one.

## Shortcuts

A shortcut is an ordinary .lnk file. It can point to three things:

- a program: Files, Settings, or one you installed
- a folder: the Programs folder is a shortcut like that
- any file, with arguments if you want

To create one: right-click the empty space of the desktop and choose New
shortcut. Or right-click a program in the Start menu and choose Create
shortcut.

Renaming a shortcut changes the name shown AND the file name, so the two
never differ.

Deleting a shortcut is final: it does NOT come back on the next system
update. That is on purpose, so the desktop is yours. It does not remove
the program; use Install for that. If the whole folder is gone, then the
system creates everything again.

## Right click

It works everywhere:

- On an icon: Open, Cut, Copy, Rename, Delete, Properties, and Shortcut on
  the desktop when you are somewhere else
- On the empty space: New folder, New file, New shortcut, Paste and
  Update. The desktop also has New program, Terminal, Settings and About
- In the Start menu: Open, Create shortcut, Properties

## Cut, copy and paste

It works between windows: cut in Files, open another folder and paste.
Both windows see the same clipboard.

```
Ctrl+X  cut          F2   rename
Ctrl+C  copy         Del  delete
Ctrl+V  paste        F5   update
```

A name that already exists becomes "note (2).txt" instead of overwriting.
Pasting a folder inside itself is refused, or the system would go into
endless recursion.

## What opens each file

- .nfp and .nft: Paint
- .lua: asks whether to Run or Edit
- .txt, .md, .json, .cfg, .log and .lst: Editor
- a folder: a folder window
- anything else: use Open with...

## The Files app

The column on the left has Places (the usual folders) and Disks (the
computer disk and each mounted floppy). On a narrow screen it hides by
itself so the panel fits; F9 turns it on and off by hand.

Backspace goes up one level. Go to opens any path you type.

## Floppy disks

Putting in or taking out a floppy updates the list of Disks and shows a
notice. If you were inside the floppy that left, Files goes back to /home
instead of being stuck in a folder that no longer exists.
