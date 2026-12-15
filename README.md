<p align="center">
  <img src="ICON.png" alt="Lausch Lounge" width="128" height="128">
</p>

<h1 align="center">Lausch Lounge</h1>

<p align="center">
  Die iPhone-App für alles, was du hörst:<br>
  Musik, Hörbücher, Podcasts und Radio aus deinen eigenen Quellen, auf dem iPhone und über AirPlay.
</p>

<p align="center">
  <b>Deutsch</b> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Plattform-iOS%2018%2B-blue" alt="Plattform">
  <img src="https://img.shields.io/badge/Swift-6.0-orange?logo=swift" alt="Swift">
  <img src="https://img.shields.io/badge/Abh%C3%A4ngigkeiten-keine-brightgreen" alt="Abhängigkeiten">
  <img src="https://img.shields.io/github/license/Revisor01/LauschLounge" alt="Lizenz">
</p>

## Worum es geht

Musik liegt bei Plex, Jellyfin oder Navidrome, Hörbücher bei Audiobookshelf,
Podcasts in ihren Feeds, Radio im Netz. Jede Quelle hat ihre eigene App, keine
davon kann alles.

Lausch Lounge holt das in eine App: schnell, mit den Bedienelementen von iOS,
mit Widgets und Kurzbefehlen. Die App spricht direkt mit deinen Quellen; ein
Zwischenserver oder ein Konto bei einem Dritten ist nicht nötig. Alles spielt
auf dem iPhone, AirPlay trägt den Ton an jeden Lautsprecher.

## Funktionen

- **Musik** — von Plex, Jellyfin und Subsonic-Servern wie Navidrome:
  Startseite, Alben, Künstler:innen und Playlists; bei mehreren Bibliotheken
  wechselt ein Knopf zwischen ihnen
- **Überblenden** — wahlweise gehen Titel fließend ineinander über, nicht
  innerhalb eines Albums
- **Hörbücher** — von Audiobookshelf: „Weiterhören“, Reihen, Kapitel,
  Sprecher:innen, Schlaf-Timer, Tempo; der Hörstand gleicht sich mit dem Server ab
- **Podcasts** — direkt aus den Feeds: suchen, per Adresse oder OPML-Datei
  abonnieren, Folgen mit Gehört-Stand, Shownotes, Links und Kapiteln; eine
  gestartete Folge spielt mit den nächsten ungehörten weiter
- **Radio** — aus dem offenen Senderverzeichnis radio-browser.info: beliebte
  Sender, Suche, Favoriten
- **Claude als DJ** — mit eigenem Schlüssel stellt Claude Playlists aus deiner
  Bibliothek zusammen, nach Stimmung, Genre und Klang
- **Suche** — über alle verbundenen Quellen
- **iCloud** — Podcast-Abos, Stand der Folgen und Lieblingssender auf allen
  eigenen Geräten
- **Hörprotokoll** — gehörte Titel gehen an ListenBrainz und Last.fm, von jedem
  Server
- **Jetzt läuft** — Cover, Spulen, Lautstärke, Zufall und Wiederholen; bei
  Hörbüchern und Podcasts einstellbare Sprünge zurück und vor
- **Warteschlange** — ansehen, umsortieren, Titel „als Nächstes“ oder hinten
  anstellen
- **Laden** — Folgen, Hörbücher und Plex-Musik für unterwegs ohne Netz
- **Profile** — eigene Hörstände je Person, auch mit Kinderprofil
- **Widgets** — auf dem Home- und Sperrbildschirm mit Abspielen, Pause und
  Weiter; Schalter im Kontrollzentrum
- **Kurzbefehle und Siri** — Abspielen oder Pause, nächster Titel
- Deutsch und Englisch, Hell und Dunkel, VoiceOver

## Installation

Lausch Lounge ist in Entwicklung und noch nicht im App Store.

> Im Quelltext heißen die Xcode-Ziele noch **Lampion** und **LampionKit**,
> der frühere Arbeitstitel der App.

Jede Quelle ist freiwillig; Tabs erscheinen nur für verbundene Quellen.

- **Plex** — Anmeldung über plex.tv
- **Audiobookshelf** — Adresse des Servers und ein API-Schlüssel
- **Navidrome und andere Subsonic-Server** — Adresse, Benutzername und Passwort
- **Jellyfin** — Adresse, Benutzername und Passwort; gespeichert wird nur der
  Schlüssel aus der Anmeldung
- **Podcasts und Radio** — ohne Konto
- **Claude** — ein eigener API-Schlüssel aus der Claude Console, nur wenn du
  den Assistenten nutzen willst

## Welche Server passen

| Gegenstück | Nötig | Zuletzt geprüft gegen |
|------------|-------|-----------------------|
| **Plex Media Server** | Musikbibliothek; Stimmungen und Klangweg brauchen die Musikanalyse | 1.43.6 |
| **Audiobookshelf** | API-Schlüssel | 2.38 |
| **iOS** | ab 18.0 | – |

## Versionen

Was sich wann geändert hat, steht in [CHANGELOG.md](CHANGELOG.md) — nach
[Keep a Changelog](https://keepachangelog.com/de/1.1.0/), aus Sicht der
Nutzer:innen geschrieben. Die
[Releases](https://github.com/Revisor01/LauschLounge/releases) fassen jede
Version zusammen.

## Selbst bauen

```bash
git clone https://github.com/Revisor01/LauschLounge.git
cd LauschLounge
xcodegen generate
open Lampion.xcodeproj
```

Xcode 26 oder neuer und [XcodeGen](https://github.com/yonaskolb/XcodeGen), Ziel
ist iOS 17. In den Signierungs-Einstellungen das eigene Team eintragen, dann
auf Gerät oder Simulator starten. Die App kommt ohne fremde Bibliotheken aus.

Die Logik lässt sich ohne Simulator prüfen:

```bash
cd LampionKit && swift test
```

## Aufbau

```
LauschLounge
├── Lampion/         — die App (SwiftUI): Musik, Hörbücher, Podcasts, Radio,
│                      Player, Assistent, Einstellungen
├── LampionWidget/   — Widgets und Schalter fürs Kontrollzentrum
├── Shared/          — App Intents, von App und Widget genutzt
├── LampionKit/      — Anbindung an Plex, Subsonic, Jellyfin, Audiobookshelf,
│                      Feeds, Radio und Claude; über 500 Tests, laufen bei
│                      jedem Pull Request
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
- **Keine fremden Bibliotheken.** Nur was Apple mitliefert.

## Mitmachen

Fehlermeldungen und Vorschläge sind willkommen — gern als
[Issue](https://github.com/Revisor01/LauschLounge/issues). Sicherheitslücken
bitte vertraulich melden, wie in [SECURITY.md](SECURITY.md) beschrieben. Pull
Requests laufen durch Tests und einen Secret-Scan; siehe
[CONTRIBUTING.md](CONTRIBUTING.md).

## Datenschutz

Lausch Lounge sammelt nichts. Keine Analyse, keine Werbung, keine fremden
Bausteine. Die App spricht nur mit den Quellen, die du verbindest, mit dem
Senderverzeichnis radio-browser.info und mit dem Podcast-Verzeichnis von Apple
für die Suche. Zugänge liegen im Schlüsselbund des Geräts, Passwörter werden
nicht gespeichert.

Wer den Claude-Assistenten mit eigenem Schlüssel nutzt, schickt seine Wünsche
und die dafür nötigen Ausschnitte der Bibliothek (Titel, Künstler:innen,
Genres, Stimmungen) an Anthropic. Ohne Schlüssel geht nichts dorthin.

## Lizenz

Lausch Lounge steht unter der
[GNU Affero General Public License v3.0](LICENSE). Wer Lausch Lounge verändert
und anderen zur Verfügung stellt, auch als Webdienst, legt seinen Quelltext
unter derselben Lizenz offen. Für Beiträge gilt
[CONTRIBUTING.md](CONTRIBUTING.md).

Die Fassungen im App Store verteilt der Urheber als Rechteinhaber selbst.

## Hinweis

Lausch Lounge ist eine unabhängige App. Sie ist kein offizielles Produkt von
Plex, Audiobookshelf, Jellyfin, Navidrome oder Anthropic und wird von keinem
dieser Projekte oder Unternehmen unterstützt oder geprüft.

## Kontakt

Pastor Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
