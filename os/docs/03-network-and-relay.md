# Network and relay

These are two different networks, and neither depends on the other.

## Local network (rednet)

Connects Mosaic computers to each other inside the game. It needs a modem
on the computer. Turn it on in Settings, under Network.

The Network app looks for neighbours and shows the ID, name and version of
each one. With Remote control you run Lua code on one of them.

The password is in Settings, under Network, and it is what allows remote
commands. WITHOUT a password the computer only answers queries: it says
who it is, which version it has and what is connected to it, and refuses
anything that changes something. To control it, both sides need the SAME
password.

The password never travels over the network. What goes with the request is
a signature (HMAC-SHA1) made with it: without the password nobody can
produce the signature, and listening to the network does not reveal it.
The request also carries the time and a unique number, and the computer
refuses old or repeated requests. Otherwise recording a message and
sending it again later would be enough to control someone else's computer.

In practice, a computer with an old Mosaic does not talk to an updated one
when there is a password. The message is "request without a signature".
Update both.

## Relay (outside the game)

The relay is a server that runs on your PC, outside Minecraft. With it you
see and control the computer from the browser, and Claude Code can operate
the machine directly.

On the PC:

```
cd relay
npm install
node relay.js
```

It prints the address and a token. In Settings, fill in:

```
ws://YOUR_IP:8765/ws/computer
```

and the token. Click Test before saving, and restart afterwards: the relay
service only starts if the URL is already set at boot.

## Which address to use

The in-game computer makes the connection, going out from the server to
your PC. So the address must be one the SERVER can see, not one that only
works on your PC.

- Local world: use localhost.
- Server on your home network: the IP of your machine on that network.
- Remote server with Radmin or Hamachi: the VPN IP.
- Remote server without a VPN: a port opened on the router, or a tunnel.

## When Test fails

The Test button swaps ws for http and calls /api/ping. It tests the
network without the websocket, so it tells the problems apart:

- No answer: the server does not reach your PC, or the firewall blocks it.
- The http API is disabled: the admin has to turn it on in the server.
- It answers, but the connection does not come up: it is the websocket.

Watch out for one trap: CC:Tweaked blocks private IP ranges by default
(192.168, 10., 172.16 to 31, 127.). On a server in your home network that
blocks the connection until the admin allows the address. Radmin (26.) and
Hamachi (25.) IPs are outside those ranges and go through.
