# Cluster: several computers as one system

A Minecraft computer is small: 1 MB of disk, and a time budget the game
cuts at seven seconds. Changing the language does not lift that: the limit
belongs to the mod, not to Lua.

The way to grow without anything outside the game is to have **more
computers**. Each one brings its own disk and its own CPU time.

The cluster makes them behave like one system, instead of islands you
visit one by one.

## Setting it up

Each computer needs a **modem** next to it (or equipped, for a turtle) and
the network turned on.

In **Settings**, under Network and Cluster:

1. turn the network on;
2. give the computer a **name**;
3. set the same **password** on all of them. Without a password a computer
   only answers queries and refuses every command;
4. pick the **role**: one of them is `master`, all the others are `node`;
5. write the **group**, if you want to split the fleet (`north-mine`,
   `farm`).

Restart. In seconds the master's panel shows everyone.

## The panel

The **Cluster** app only makes sense on the master. It lists the fleet by
group, with the name, type and Mosaic version of each one, how long ago it
spoke, and the fuel of the turtles.

With a node selected, **Actions** has:

| action | what it does |
|---|---|
| Details | peripherals, disk space, what it is running |
| Remote terminal | opens a terminal on that computer |
| Run Lua | sends a piece of code |
| Update this node | makes it identical to the master |
| Update group | the same, for everyone in the group |
| Clean up leftovers | deletes files the master no longer has |
| Restart | one, or the whole group |
| Forget this node | takes it off the list (it returns if it checks in) |

## Groups

A group is just a name you write. It keeps things apart: the turtles in
the mine do not get the order meant for the farm.

A computer belongs to one group, and group actions reach all of them at
once.

## Spreading Mosaic

Only the master needs internet. **Update this node** compares its files
with the master's, sends only what differs, and restarts the other one.

Programs you installed in /apps belong to each computer: the master does
not send or delete them.

So a new turtle joins the fleet with Mosaic installed by hand **once**, and
from then on it is updated along with the rest.

## Why the node speaks first

Each computer **pushes** a heartbeat to the master every few seconds. The
master does not go around asking.

It looks like a detail and it is not. When nobody is nearby, the chunk
unloads and the computer **does not pause**: it loses everything it was
doing and comes back to an empty shell. A computer reborn like that simply
starts checking in again, and nobody needs to notice it was gone.

That is also why the master's list goes to disk: restarting the master
does not erase the fleet.

Three missed heartbeats count as offline. One is the network, two is bad
luck, three is absence.

## Turtles

A turtle is a computer that walks. Install Mosaic on it as on any other,
equip a modem, and it becomes a node like the rest, with its fuel showing
on the panel.

## What gets in the way, with no fix in code

**Unloaded chunks.** If nobody is near, the computer stops existing until
someone comes back. In a spread out base this is problem number one, and
the answer is a chunk loader, or accepting that the far arm sleeps.

**Modem range.** Wireless reaches 64 blocks, and more the higher it is. An
*ender* modem has no limit and crosses dimensions: for a spread out fleet
it is practically required.

**The network is open.** Any computer in range hears what goes by. The
Mosaic password signs the commands, so nobody gives orders in your place,
but the content of the messages travels in plain sight.
