<p align="center">
  <img src="ICON.png" alt="Lampion" width="128" height="128">
</p>

<h1 align="center">Lampion</h1>

<p align="center">
  A native iPhone app for Music Assistant:<br>
  music, audiobooks, podcasts and radio on every speaker in the house.
</p>

<p align="center">
  <a href="README.md">Deutsch</a> · <b>English</b>
</p>

## What it is about

[Music Assistant](https://www.music-assistant.io) brings together streaming
services, your own collection, audiobooks, podcasts and radio and plays them
on speakers throughout the house. Until now it is used in the browser or
through Home Assistant.

Lampion is a standalone iPhone app for it: fast, built from iOS controls, with
widgets and shortcuts. It talks directly to your own Music Assistant server and
needs no third-party account.

## Features

- **Music** — home, albums, artists, tracks and playlists with their source
  and a filter by source, radio from any track, favorites
- **Audiobooks** — “Continue Listening”, chapters, narrator, sleep timer, speed
- **Podcasts** — episodes with played state, show notes, links and chapters
- **Search** — across all sources, your library first
- **Now Playing** — artwork, scrubbing, volume, shuffle and repeat; 15 seconds
  back and 30 forward for audiobooks and podcasts
- **Speakers** — choose one, including the iPhone itself, set volume per
  device, move playback elsewhere
- **Queue** — view and reorder it, play next or add to the end
- **Widgets** — Home and Lock Screen with play, pause and next; Control Center
  toggle
- **Shortcuts and Siri** — play or pause, next track
- **Finding the server** — automatically on your network, otherwise by address
- English and German, light and dark, VoiceOver

## Installation

Lampion is in development and not yet in the App Store. You need a running
Music Assistant server (as a Home Assistant app or standalone) and an account
on it.

## Compatibility

| Counterpart | Required | Last tested against |
|-------------|----------|---------------------|
| Music Assistant | 2.7 or later (schema 28) | 2.10.15 |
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
├── LampionKit/      — connection, models and commands for Music Assistant
└── project.yml      — project description for XcodeGen
```

## Contributing

Bug reports and suggestions are welcome as an
[issue](https://github.com/Revisor01/Lampion/issues). Please report security
issues privately as described in [SECURITY.md](SECURITY.md). See
[CONTRIBUTING.md](CONTRIBUTING.md) for pull requests.

## Privacy

Lampion collects nothing. It only talks to the Music Assistant server you
enter. The sign-in token is kept in the device keychain; the password is not
stored.

## License

Lampion is licensed under the [GNU Affero General Public License v3.0](LICENSE).
If you modify Lampion and make it available to others, you publish your source
code under the same license. The App Store version is distributed by the author.

Lampion is an independent project and not an official product of Music
Assistant or Home Assistant.

## Contact

Pastor Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
