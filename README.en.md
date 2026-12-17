<p align="center">
  <img src="ICON.png" alt="Lausch Lounge" width="128" height="128">
</p>

<h1 align="center">Lausch Lounge</h1>

<p align="center">
  The iPhone app for everything you listen to:<br>
  music, audiobooks, podcasts and radio from your own sources, on iPhone, iPad and in CarPlay.
</p>

<p align="center">
  <a href="README.md">Deutsch</a> · <b>English</b>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-iOS%2017%2B-blue" alt="Platform">
  <img src="https://img.shields.io/itunes/v/6842652031?label=App%20Store&color=green" alt="App Store version">
  <img src="https://img.shields.io/badge/Swift-6.0-orange?logo=swift" alt="Swift">
  <img src="https://img.shields.io/badge/Dependencies-Zero-brightgreen" alt="Dependencies">
  <img src="https://img.shields.io/github/license/Revisor01/LauschLounge" alt="License">
</p>

## About

Music lives on Plex, Jellyfin or Navidrome, audiobooks on Audiobookshelf,
podcasts in their feeds, radio on the web. Every source has its own app, and
none of them does it all.

Lausch Lounge brings it into one app: fast, built from iOS controls, with
widgets and shortcuts. It talks directly to your sources; no server in between
and no third-party account. Everything plays on the device;
AirPlay carries the sound to any speaker, CarPlay into the car.

## Features

- **One queue for everything** — music, an audiobook and a podcast in a row,
  each kind with its own controls
- **Music** — from Plex, Jellyfin and Subsonic servers such as Navidrome:
  home, albums, artists, playlists and lyrics; several servers are merged, an
  album on two servers shows once
- **Crossfade** — optionally, tracks flow into each other, never within an album
- **Audiobooks** — from Audiobookshelf, Jellyfin and Plex: continue listening,
  series, chapters, narrators, bookmarks, speed per book and a sleep timer to
  the end of the chapter; progress is saved on the server
- **Podcasts** — straight from their feeds: search, subscribe by address or
  OPML file, chapters with pictures, transcripts to read along, show notes per
  chapter, voice boost, trim silence and notifications for new episodes
- **Radio** — from the open directory radio-browser.info or as your own
  stream: popular stations, search, favorites
- **Search** — across all connected sources, narrowed to one kind if you like
- **Profiles** — own sources, accounts, progress and downloads for each person;
  children's profiles are locked with a code or Face ID and only play what
  parents allow
- **CarPlay** — music, audiobooks, podcasts and radio, with chapters and search
- **iPad** — in landscape the player sits next to the library
- **Downloads** — episodes, audiobooks and music for listening offline
- **iCloud** — podcast subscriptions, episode progress and favorite stations on
  all your devices
- **Scrobbling** — tracks heard go to ListenBrainz and Last.fm if you like,
  from every server
- **History and statistics** — what you heard, when and for how long, including
  other players of your server
- **Widgets, Shortcuts and Siri** — play, pause and next on the home and lock
  screen and in Control Center
- German and English, light and dark, VoiceOver

## Installation

**[Download on the App Store »](https://apps.apple.com/app/id6842652031)** —
iOS and iPadOS 17 or later, free.

> In German the app is called **Lausch Lounge**. Internal identifiers such as
> the bundle ID `de.godsapp.lampion` still carry the earlier working title; they
> stay so that updates keep settings, credentials and downloads.

Every source is optional; tabs show only for connected sources.

- **Plex** — sign in through plex.tv, also as a Plex Home user
- **Audiobookshelf** — server address, plus user name and password or an API key
- **Navidrome and other Subsonic servers** — address, plus user name and
  password or an API key
- **Jellyfin** — address, plus user name and password or an API key
- **Podcasts and radio** — no account needed

## Compatibility

| Counterpart | Required | Last tested against |
|-------------|----------|---------------------|
| **Plex Media Server** | music or audiobook library | 1.43.6 |
| **Audiobookshelf** | an account on the server | 2.39.0 |
| **Navidrome** | Subsonic API 1.16.1 or later | 0.65.0 |
| **Jellyfin** | music or audiobook library | – |
| **iOS and iPadOS** | 17.0 or later; search in CarPlay from 27 | – |

## Versions

What changed when is in [CHANGELOG.md](CHANGELOG.md) (in German, following
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/)). The
[releases](https://github.com/Revisor01/LauschLounge/releases) summarise each
version.

## Build from source

```bash
git clone https://github.com/Revisor01/LauschLounge.git
cd LauschLounge
xcodegen generate
open LauschLounge.xcodeproj
```

Xcode 26 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen),
targeting iOS 17. Set your own team in the signing settings, then run on a
device or simulator. There are no external dependencies.

The logic can be tested without a simulator: `cd LauschLoungeKit && swift test`.

## Architecture

```
LauschLounge
├── LauschLounge/         — the app (SwiftUI): music, audiobooks, podcasts, radio,
│                      player, CarPlay, settings
├── LauschLoungeWidget/   — widgets and Control Center toggle
├── Shared/          — App Intents used by app and widget
├── LauschLoungeKit/      — Plex, Subsonic, Jellyfin, Audiobookshelf, feeds and
│                      radio; over 600 tests, run on every pull request
└── project.yml      — project description for XcodeGen
```

## Contributing

Bug reports and suggestions are welcome — please open an
[issue](https://github.com/Revisor01/LauschLounge/issues); English or German is
fine. Report security issues privately as described in
[SECURITY.md](SECURITY.md). Pull requests run through tests and a secret scan;
see [CONTRIBUTING.md](CONTRIBUTING.md).

## Privacy

Lausch Lounge collects nothing: no analytics, no advertising, no third-party
SDKs, no server run by the developer. It talks to the sources you connect, to
your podcasts' feeds, to Apple's podcast directory for search and to the
station directory radio-browser.info. Only if you turn it on does it fetch
lyrics from LRCLIB and send what you heard to ListenBrainz or Last.fm.
Credentials are kept in the device keychain; passwords are not stored.

The full statement is at
[simonluthe.de/apps/lauschlounge/datenschutz](https://simonluthe.de/apps/lauschlounge/datenschutz/)
(German), credits for images and services at
[simonluthe.de/apps/lauschlounge/lizenzen](https://simonluthe.de/apps/lauschlounge/lizenzen/).

## License

Lausch Lounge is licensed under the
[GNU Affero General Public License v3.0](LICENSE). If you modify Lausch Lounge
and make it available to others, including as a web service, you publish your
source code under the same license. Contributions:
[CONTRIBUTING.md](CONTRIBUTING.md).

The App Store builds are distributed by the author as the copyright holder.

## Disclaimer

Lausch Lounge is an independent app. It is not an official product of, nor
endorsed or reviewed by, Plex, Audiobookshelf, Jellyfin or Navidrome.

## Contact

Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
