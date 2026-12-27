# Sound and music

Mosaic makes noise. Opening and closing a window has a sound, errors have
a sound, and so does starting up. And there is a music player that takes
YouTube links.

All of it needs one thing: a **speaker** next to the computer (or
connected by a wired modem). Without one nothing breaks, it is just quiet.

## Turning it on and off

**Settings** has a **Sound** topic, with a switch for the system sounds
and a volume from 0 to 3. If there is no speaker around, it says so there,
and that is checked on the spot.

Volume 0 is really silent, without turning the switch off.

## The player

The **Music** app has a field where you paste a link or type the name of
the song, and a queue below it.

- **Enter** in the field adds to the queue. If nothing is playing, it
  starts by itself.
- **Del** in the queue removes the selected song.
- **Enter** on a song in the queue jumps straight to it.
- The buttons do the obvious: Play, Pause, Next, Stop.

Closing the window **does not stop the music**. The Stop button does. The
queue lives in a service, not in the window, so you can close the player
and keep listening while you do something else.

Like any app, the player can go to a monitor: right-click its button on
the taskbar.

## When YouTube refuses

Sometimes YouTube starts asking for a login on almost every video. The
music goes on: the relay looks on SoundCloud for the **name** you typed or
the title of the **link** you pasted. It may find a different version from
the one you expected; check the title in the queue.

## Why it needs the relay

The Minecraft computer does not talk to YouTube. It could not: it does not
know what a video is, and it could not handle converting audio.

The **relay** does that, the program that runs on your PC. It downloads,
converts to the format the speaker understands, and serves it in chunks.
The computer only asks for chunks and pushes them to the speaker.

So, for the player to work:

1. the relay must be running on your PC;
2. its address must be in **Settings > Relay**;
3. the PC needs `yt-dlp` and `ffmpeg` installed.

If something is missing, the app says which one instead of staying silent.

## The first time takes a while

About **half a minute**: the relay has to download the song and convert
it. The app shows "Preparing" during that time. It is not frozen.

From the second time on the same song starts right away, because it is
kept on your PC.

## What to expect from the sound

It is mono, and the quality is close to AM radio. That is not our limit:
it is the only audio format ComputerCraft plays, one bit per sample.

Each chunk of music is worth 2.7 seconds of sound and takes the computer
38 milliseconds to decode. So playing music uses about 1% of the computer:
you can listen and work at the same time.
