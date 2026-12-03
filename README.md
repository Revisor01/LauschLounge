<p align="center">
  <img src="ICON.png" alt="Lampion" width="128" height="128">
</p>

<h1 align="center">Lampion</h1>

<p align="center">
  Eine native iPhone-App für Music Assistant:<br>
  Musik, Hörbücher, Podcasts und Radio auf jedem Lautsprecher im Haus.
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

[Music Assistant](https://www.music-assistant.io) führt Musikdienste, eigene
Sammlungen, Hörbücher, Podcasts und Radio zusammen und spielt sie auf
Lautsprechern im ganzen Haus ab. Bedient wird es bisher über den Browser oder
Home Assistant.

Lampion ist eine eigenständige iPhone-App dafür: schnell, mit den Bedienelementen
von iOS, mit Widgets und Kurzbefehlen. Die App spricht direkt mit deinem eigenen
Music-Assistant-Server; ein Konto bei einem Dritten braucht sie nicht.

## Funktionen

- **Musik** — Startseite, Alben, Künstler, Titel und Playlists mit Angabe der
  Quelle und Filter danach, Radio aus jedem Titel, Favoriten
- **Hörbücher** — „Weiterhören“, Kapitel, Sprecher, Schlaf-Timer, Tempo
- **Podcasts** — Folgen mit Gehört-Stand, Shownotes, Links und Kapiteln
- **Suche** — über alle Quellen, eigene Bibliothek zuerst
- **Jetzt läuft** — Cover, Spulen, Lautstärke, Zufall und Wiederholen; bei
  Hörbüchern und Podcasts 15 Sekunden zurück, 30 vor
- **Lautsprecher** — wählen, auch das iPhone selbst, Lautstärke je Gerät,
  Wiedergabe auf einen anderen Lautsprecher verschieben
- **Warteschlange** — ansehen, umsortieren, Titel „als Nächstes“ oder hinten
  anstellen
- **Widgets** — auf dem Home- und Sperrbildschirm mit Abspielen, Pause und
  Weiter; Schalter im Kontrollzentrum
- **Kurzbefehle und Siri** — Abspielen oder Pause, nächster Titel
- **Server finden** — im eigenen Netz automatisch, sonst per Adresse
- Deutsch und Englisch, Hell und Dunkel, VoiceOver

## Installation

Lampion ist in Entwicklung und noch nicht im App Store.

Zum Loslegen brauchst du einen laufenden Music-Assistant-Server (als App in
Home Assistant oder eigenständig) und ein Konto darauf. Unterwegs ist der
Server über ein VPN oder den Fernzugriff von Music Assistant erreichbar.

## Kompatibilität

| Gegenstück | Nötig | Zuletzt geprüft gegen |
|------------|-------|-----------------------|
| Music Assistant | ab 2.7 (Schema 28) | 2.10.15 |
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
├── LampionKit/      — Verbindung, Modelle und Befehle für Music Assistant
└── project.yml      — Projektbeschreibung für XcodeGen
```

**Worauf es beim Bauen ankommt:**
- **Ein Kanal zum Server.** Die App spricht über eine WebSocket-Verbindung und
  folgt den Ereignissen des Servers, statt abzufragen. Widgets und Intents
  nutzen denselben Befehlssatz über HTTP.
- **Nachsichtig lesen.** Unbekannte Felder und Werte aus neueren
  Server-Versionen werden übergangen, nicht als Fehler behandelt.
- **Der Server entscheidet.** Lampion zeigt den Stand des Servers und speichert
  nichts nach, außer dem Anmeldeschlüssel und dem gewählten Lautsprecher.

## Mitmachen

Fehlermeldungen und Vorschläge sind willkommen — gern als
[Issue](https://github.com/Revisor01/Lampion/issues). Sicherheitslücken bitte
vertraulich melden, wie in [SECURITY.md](SECURITY.md) beschrieben. Pull
Requests laufen durch Tests und einen Secret-Scan; die Grundsätze für
Beiträge stehen in [CLAUDE.md](CLAUDE.md).

## Datenschutz

Lampion sammelt nichts. Die App spricht nur mit dem Music-Assistant-Server,
den du einträgst. Der Anmeldeschlüssel liegt im Schlüsselbund des Geräts, das
Passwort wird nicht gespeichert.

## Lizenz

Lampion steht unter der [GNU Affero General Public License v3.0](LICENSE).
Wer Lampion verändert und anderen zur Verfügung stellt, legt seinen Quelltext
unter derselben Lizenz offen. Beiträge: [CONTRIBUTING.md](CONTRIBUTING.md).
Die Fassung im App Store verteilt der Urheber selbst.

## Hinweis

Lampion ist ein unabhängiges Projekt und kein offizielles Produkt von Music
Assistant oder Home Assistant.

## Kontakt

Pastor Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
