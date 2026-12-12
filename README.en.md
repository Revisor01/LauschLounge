<p align="center">
  <img src="ICON.png" alt="Lausch Lounge" width="128" height="128">
</p>

<h1 align="center">Lausch Lounge</h1>

<p align="center">
  The iPhone app for everything you listen to:<br>
  music, audiobooks, podcasts and radio from your own sources, on the iPhone and over AirPlay.
</p>

<p align="center">
  <a href="README.md">Deutsch</a> · <b>English</b>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-iOS%2018%2B-blue" alt="Platform">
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
and no third-party account. Everything plays on the iPhone, and AirPlay carries
the sound to any speaker.

## Features

- **Music** — from Plex, Jellyfin and Subsonic servers such as Navidrome: home,
  albums, artists and playlists; with several libraries, a button switches
  between them
- **Crossfade** — optionally, tracks flow into each other, never within an album
- **Audiobooks** — from Audiobookshelf: continue listening, series, chapters,
  narrators, sleep timer, speed; progress syncs with the server
- **Podcasts** — straight from their feeds: search, subscribe by address or
  OPML file, episodes with played state, show notes, links and chapters; a
  started episode plays on with the next unplayed ones
- **Radio** — from the open directory radio-browser.info: popular stations,
  search, favorites
- **Claude as DJ** — with your own key, Claude builds playlists from your
  library by mood, genre and sound
- **Search** — across all connected sources
- **iCloud** — podcast subscriptions, episode progress and favorite stations on
  all your devices
- **Scrobbling** — tracks heard go to ListenBrainz and Last.fm, from every
  server
- **Now Playing** — artwork, scrubbing, volume, shuffle and repeat; adjustable
  skips for audiobooks and podcasts
- **Queue** — view, reorder, play next or add to the end
- **Downloads** — episodes, audiobooks and Plex music for listening offline
- **Profiles** — separate progress for each person, including a kids' profile
- **Widgets** — home and lock screen with play, pause and next; Control Center
  toggle
- **Shortcuts and Siri** — play or pause, next track
- German and English, light and dark, VoiceOver

## Installation

Lausch Lounge is in development and not yet in the App Store.

> In the source code the Xcode targets are still called **Lampion** and
> **LampionKit**, the app's earlier working title.

Every source is optional; tabs show only for connected sources.

- **Plex** — sign in through plex.tv
- **Audiobookshelf** — server address and an API key
- **Navidrome and other Subsonic servers** — address, user name and password
- **Jellyfin** — address, user name and password; only the token from signing
  in is kept
- **Podcasts and radio** — no account needed
- **Claude** — your own API key from the Claude Console, only if you want the
  assistant

## Compatibility

| Counterpart | Required | Last tested against |
|-------------|----------|---------------------|
| **Plex Media Server** | music library; moods and sonic paths need music analysis | 1.43.6 |
| **Audiobookshelf** | API key | 2.38 |
| **iOS** | 18.0 or later | – |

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
open Lampion.xcodeproj
```

Xcode 26 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen),
targeting iOS 18. Set your own team in the signing settings, then run on a
device or simulator. There are no external dependencies.

The logic can be tested without a simulator: `cd LampionKit && swift test`.

## Architecture

```
LauschLounge
├── Lampion/         — the app (SwiftUI): music, audiobooks, podcasts, radio,
│                      player, assistant, settings
├── LampionWidget/   — widgets and Control Center toggle
├── Shared/          — App Intents used by app and widget
├── LampionKit/      — Plex, Subsonic, Jellyfin, Audiobookshelf, feeds, radio
│                      and Claude; over 500 tests, run on every pull request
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
SDKs. It only talks to the sources you connect, to the station directory
radio-browser.info and to Apple's podcast directory for search. Credentials are
kept in the device keychain; passwords are not stored.

If you use the Claude assistant with your own key, your requests and the parts
of your library needed for them (titles, artists, genres, moods) go to
Anthropic. Without a key, nothing goes there.

## License

Lausch Lounge is licensed under the
[GNU Affero General Public License v3.0](LICENSE). If you modify Lausch Lounge
and make it available to others, including as a web service, you publish your
source code under the same license. Contributions:
[CONTRIBUTING.md](CONTRIBUTING.md).

The App Store builds are distributed by the author as the copyright holder.

## Disclaimer

Lausch Lounge is an independent app. It is not an official product of, nor
endorsed or reviewed by, Plex, Audiobookshelf, Jellyfin, Navidrome or Anthropic.

## Contact

Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
