# Vela for Mac

A glass-style media player and library app for macOS. You bring your own sources: Vela does not include, host or provide any movies, shows, channels, addons or streams.

It is an early release and I would love your feedback. Please open an issue with bugs, ideas or screenshots of anything that looks wrong.

![Home](screenshots/home.png)

## Features

- **Home** with a rotating hero banner, spotlight rows, Continue Watching and My List
- **Movies and Series** with TMDB filters (language, sort, search) or any catalog from your installed addons
- **Info pages** with trailers and videos, seasons and episodes, and watched marks
- **Addons**: add Stremio-style addons by manifest URL (catalog, stream, subtitles, meta and live TV roles), switch them on or off, and reorder them
- **Streams table** with sort and quality filters, size, source, codec and language columns
- **Vela Player** powered by mpv: plays MKV and other formats, hardware decoding, glass controls, audio and subtitle tracks, online subtitle search with timing adjustment, speed and aspect ratio, full screen, and resume where you left off
- **External players**: open any stream in IINA, VLC, Infuse or VidHub
- **Live TV**, an in-app **Websites** and **Sports** browser, themes (including a see-through Mac Glass theme) and custom wallpapers

![Info page](screenshots/info.png)
![Themes](screenshots/themes.png)

## Requirements

- A Mac with Apple Silicon
- macOS 26 (Tahoe) or newer
- A free TMDB account and API key (see below)

## Install

1. Download the latest `Vela-mac.zip` from the Releases page and unzip it.
2. Drag **Vela** into your **Applications** folder.
3. The first time, macOS will refuse to open Vela, because it is not notarized by Apple (that needs a paid Apple Developer account). To allow it, try to open Vela once and close the warning. Then go to **System Settings, Privacy & Security**, scroll to the Security section, click **Open Anyway** next to Vela, and enter your password. Alternatively, run `xattr -dr com.apple.quarantine /Applications/Vela.app` in Terminal and open Vela normally. Only do this if you are comfortable running an app from an independent developer; the full source code is in this repository.

## First launch

1. **TMDB key.** Vela uses TMDB for posters, details, episodes and trailers. Create a free account at themoviedb.org, open Settings, then API, request a key, and paste it into Vela under **Settings, TMDB integration**. The key is stored only on your Mac.
2. **Addons.** Vela comes with none. Open the **Addons** tab and paste the manifest URL of any addon you want to use. Catalog addons appear in the Catalog menu of Movies and Series, and stream addons provide the streams on info pages.
3. Optional: install IINA, VLC or Infuse if you like to play in those apps.

## Build from source

You need Xcode. The player engine, MPVKit, is added through Swift Package Manager and downloads on the first build.

~~~
git clone https://github.com/tsquare2811-ui/vela-mac.git
cd vela-mac
./build.sh
~~~

If you build in the Xcode app instead, open the target's Signing and Capabilities tab and, under App Sandbox, tick **Outgoing Connections (Client)** and set **User Selected File** to Read Only. The macOS deployment target should be 26.0.

## Feedback

This is an early test build, and I would love to hear what works and what does not. Please open an issue and include your Mac model, your macOS version, what you did, and a screenshot if it helps (hide anything private).

Known limits: Apple Silicon only, macOS 26 or newer, and the app is not notarized, so the first launch needs the steps above.

## Disclaimer

Vela is a player and organizer. It does not host, provide, index or distribute any media, and it ships without addons or sources. You choose what to add, and you are responsible for it and for following the laws of your country and the terms of any service you use.

## Privacy

Vela collects nothing and has no accounts or analytics. See [PRIVACY.md](PRIVACY.md).

## Credits

- This product uses the TMDB API but is not endorsed or certified by TMDB.
- Playback uses [mpv](https://mpv.io) through [MPVKit](https://github.com/mpvkit/MPVKit) (LGPL).
- Online subtitles come from the OpenSubtitles public feed.
- Vela is released under the MIT license.
