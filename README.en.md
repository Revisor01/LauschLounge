<p align="center">
  <img src="ICON.png" alt="Lampion" width="128" height="128">
</p>

<h1 align="center">Lampion</h1>

<p align="center">
  A native iPhone app for everything you listen to:<br>
  music, audiobooks, podcasts and radio, on the iPhone and over AirPlay.
</p>

<p align="center">
  <a href="README.md">Deutsch</a> · <b>English</b>
</p>

## What it is about

Music lives on Plex, Jellyfin or Navidrome, audiobooks on Audiobookshelf, podcasts in their
feeds, radio on the web. Lampion brings it into one app: fast, built from iOS
controls, with widgets and shortcuts. It talks directly to your sources; no
server in between and no third-party account. Everything plays on the iPhone,
and AirPlay carries the sound to any speaker.

## Features

- **Music** — from Plex, Jellyfin and Subsonic servers such as Navidrome: home, albums,
  artists and playlists; with several libraries, a button switches between them
- **Audiobooks** — from Audiobookshelf: continue listening, series, chapters,
  narrators, sleep timer, speed; progress syncs with the server
- **Podcasts** — straight from their feeds: search, subscribe by address or
  OPML file, episodes with played state, show notes, links and chapters
- **Radio** — from the open directory radio-browser.info: popular stations,
  search, favorites
- **Search** — across all connected sources
- **iCloud** — podcast subscriptions, episode progress and favorite stations on
  all your devices
- **Scrobbling** — tracks heard go to ListenBrainz and Last.fm, from every
  server
- **Now Playing** — artwork, scrubbing, volume, shuffle and repeat; adjustable
  skips for audiobooks and podcasts
- **AirPlay** — sound goes to any AirPlay speaker
- **Queue** — view, reorder, play next or add to the end
- **Downloads** — episodes, audiobooks and Plex music for listening offline
- **Widgets** — home and lock screen with play, pause and next; Control Center
  toggle
- **Shortcuts and Siri** — play or pause, next track
- German and English, light and dark, VoiceOver

## Installation

Lampion is in development and not yet in the App Store.

Every source is optional; tabs show only for connected sources.

- **Plex** — sign in through plex.tv
- **Audiobookshelf** — server address and an API key
- **Navidrome and other Subsonic servers** — address, user name and password
- **Jellyfin** — address, user name and password; only the token from signing
  in is kept
- **Podcasts and radio** — no account needed

## Compatibility

| Counterpart | Required | Last tested against |
|-------------|----------|---------------------|
| Audiobookshelf | API key | 2.38 |
| iOS | 18.0 or later | – |

## Versions

What changed when is in [CHANGELOG.md](CHANGELOG.md) (in German, following
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/)). The
[releases](https://github.com/Revisor01/Lampion/releases) summarise each version.

## Building it yourself

Requirements: Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/Revisor01/Lampion.git
cd Lampion
xcodegen generate
open Lampion.xcodeproj
```

The logic can be tested without a simulator: `cd LampionKit && swift test`.

## Structure

```
Lampion
├── Lampion/         — the app (SwiftUI)
├── LampionWidget/   — widgets and Control Center toggle
├── Shared/          — App Intents used by app and widget
├── LampionKit/      — Plex, Subsonic, Jellyfin, Audiobookshelf, feeds and radio
└── project.yml      — project description for XcodeGen
```

## Contributing

Bug reports and suggestions are welcome as an
[issue](https://github.com/Revisor01/Lampion/issues). Please report security
issues privately as described in [SECURITY.md](SECURITY.md). See
[CONTRIBUTING.md](CONTRIBUTING.md) for pull requests.

## Privacy

Lampion collects nothing. It only talks to the sources you connect, to the
station directory radio-browser.info and to Apple's podcast directory for
search. Credentials are kept in the device keychain; passwords are not stored.

## License

Lampion is licensed under the [GNU Affero General Public License v3.0](LICENSE).
If you modify Lampion and make it available to others, you publish your source
code under the same license. The App Store version is distributed by the author.

Lampion is an independent project and not an official product of Plex or
Audiobookshelf.

## Contact

Pastor Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
