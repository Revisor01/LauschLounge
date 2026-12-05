<p align="center">
  <img src="ICON.png" alt="Lampion" width="128" height="128">
</p>

<h1 align="center">Lampion</h1>

<p align="center">
  Eine native iPhone-App für alles, was du hörst:<br>
  Musik, Hörbücher, Podcasts und Radio, auf dem iPhone und über AirPlay.
</p>

<p align="center">
  <b>Deutsch</b> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Plattform-iOS%2018%2B-blue" alt="Plattform">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/github/license/Revisor01/Lampion" alt="Lizenz">
</p>

## Worum es geht

Musik liegt bei Plex, Jellyfin oder Navidrome, Hörbücher bei Audiobookshelf, Podcasts in
ihren Feeds, Radio im Netz. Lampion holt das in eine App: schnell, mit den
Bedienelementen von iOS, mit Widgets und Kurzbefehlen. Die App spricht direkt
mit deinen Quellen; ein Zwischenserver oder ein Konto bei einem Dritten ist
nicht nötig. Alles spielt auf dem iPhone, AirPlay trägt den Ton an jeden
Lautsprecher.

## Funktionen

- **Musik** — von Plex, Jellyfin und Subsonic-Servern wie Navidrome: Startseite, Alben,
  Künstler und Playlists; bei mehreren Bibliotheken wechselt ein Knopf zwischen
  ihnen
- **Hörbücher** — von Audiobookshelf: „Weiterhören“, Reihen, Kapitel, Sprecher,
  Schlaf-Timer, Tempo; der Hörstand gleicht sich mit dem Server ab
- **Podcasts** — direkt aus den Feeds: suchen, per Adresse oder OPML-Datei
  abonnieren, Folgen mit Gehört-Stand, Shownotes, Links und Kapiteln
- **Radio** — aus dem offenen Senderverzeichnis radio-browser.info: beliebte
  Sender, Suche, Favoriten
- **Suche** — über alle verbundenen Quellen
- **iCloud** — Podcast-Abos, Stand der Folgen und Lieblingssender auf allen
  eigenen Geräten
- **Hörprotokoll** — gehörte Titel gehen an ListenBrainz und Last.fm, von jedem
  Server
- **Jetzt läuft** — Cover, Spulen, Lautstärke, Zufall und Wiederholen; bei
  Hörbüchern und Podcasts einstellbare Sprünge zurück und vor
- **AirPlay** — der Ton geht an jeden AirPlay-Lautsprecher
- **Warteschlange** — ansehen, umsortieren, Titel „als Nächstes“ oder hinten
  anstellen
- **Laden** — Folgen, Hörbücher und Plex-Musik für unterwegs ohne Netz
- **Widgets** — auf dem Home- und Sperrbildschirm mit Abspielen, Pause und
  Weiter; Schalter im Kontrollzentrum
- **Kurzbefehle und Siri** — Abspielen oder Pause, nächster Titel
- Deutsch und Englisch, Hell und Dunkel, VoiceOver

## Installation

Lampion ist in Entwicklung und noch nicht im App Store.

Jede Quelle ist freiwillig; Tabs erscheinen nur für verbundene Quellen.

- **Plex** — Anmeldung über plex.tv
- **Audiobookshelf** — Adresse des Servers und ein API-Schlüssel
- **Navidrome und andere Subsonic-Server** — Adresse, Benutzername und Passwort
- **Jellyfin** — Adresse, Benutzername und Passwort; gespeichert wird nur der
  Schlüssel aus der Anmeldung
- **Podcasts und Radio** — ohne Konto

## Kompatibilität

| Gegenstück | Nötig | Zuletzt geprüft gegen |
|------------|-------|-----------------------|
| Audiobookshelf | API-Schlüssel | 2.38 |
| iOS | ab 18.0 | – |

## Versionen

Was sich wann geändert hat, steht in [CHANGELOG.md](CHANGELOG.md) — nach
[Keep a Changelog](https://keepachangelog.com/de/1.1.0/), aus Sicht der
Nutzer:innen geschrieben. Die
[Releases](https://github.com/Revisor01/Lampion/releases) fassen jede Version
zusammen.

## Selbst bauen

Voraussetzungen: Xcode 26 und [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone https://github.com/Revisor01/Lampion.git
cd Lampion
xcodegen generate
open Lampion.xcodeproj
```

Die Logik lässt sich ohne Simulator prüfen:

```bash
cd LampionKit && swift test
```

## Aufbau

```
Lampion
├── Lampion/         — die App (SwiftUI)
├── LampionWidget/   — Widgets und Schalter fürs Kontrollzentrum
├── Shared/          — App Intents, von App und Widget genutzt
├── LampionKit/      — Anbindung an Plex, Subsonic, Jellyfin, Audiobookshelf, Feeds und Radio
└── project.yml      — Projektbeschreibung für XcodeGen
```

**Worauf es beim Bauen ankommt:**
- **Ein Modell für alles.** Jede Quelle liefert dieselben Einträge, die Listen
  und der Player unterscheiden nicht, woher etwas kommt.
- **Ein Player.** Alles spielt im Player des iPhones.
- **Nachsichtig lesen.** Unbekannte Felder und Werte werden übergangen, nicht
  als Fehler behandelt.
- **Schlüssel bleiben beim Server.** Ein Zugang geht nur an den Server, zu dem
  er gehört, nie an fremde Adressen wie Cover-Server.

## Mitmachen

Fehlermeldungen und Vorschläge sind willkommen — gern als
[Issue](https://github.com/Revisor01/Lampion/issues). Sicherheitslücken bitte
vertraulich melden, wie in [SECURITY.md](SECURITY.md) beschrieben. Pull
Requests laufen durch Tests und einen Secret-Scan; die Grundsätze für
Beiträge stehen in [CLAUDE.md](CLAUDE.md).

## Datenschutz

Lampion sammelt nichts. Die App spricht nur mit den Quellen, die du verbindest,
mit dem Senderverzeichnis radio-browser.info und mit dem Podcast-Verzeichnis
von Apple für die Suche. Zugänge liegen im Schlüsselbund des Geräts,
Passwörter werden nicht gespeichert.

## Lizenz

Lampion steht unter der [GNU Affero General Public License v3.0](LICENSE).
Wer Lampion verändert und anderen zur Verfügung stellt, legt seinen Quelltext
unter derselben Lizenz offen. Beiträge: [CONTRIBUTING.md](CONTRIBUTING.md).
Die Fassung im App Store verteilt der Urheber selbst.

## Hinweis

Lampion ist ein unabhängiges Projekt und kein offizielles Produkt von Plex oder
Audiobookshelf.

## Kontakt

Pastor Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
