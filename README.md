<p align="center">
  <img src="ICON.png" alt="Lausch Lounge" width="128" height="128">
</p>

<h1 align="center">Lausch Lounge</h1>

<p align="center">
  Die iPhone-App für alles, was du hörst:<br>
  Musik, Hörbücher, Podcasts und Radio aus deinen eigenen Quellen, auf iPhone, iPad und in CarPlay.
</p>

<p align="center">
  <b>Deutsch</b> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Plattform-iOS%2017%2B-blue" alt="Plattform">
  <img src="https://img.shields.io/itunes/v/6842652031?label=App%20Store&color=green" alt="Version im App Store">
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
auf dem Gerät, AirPlay trägt den Ton an jeden Lautsprecher, CarPlay ins Auto.

## Funktionen

- **Eine Warteschlange für alles** — Musik, Hörbuch und Podcast nacheinander,
  jede Sorte mit ihren eigenen Bedienelementen
- **Musik** — von Plex, Jellyfin und Subsonic-Servern wie Navidrome:
  Startseite, Alben, Künstler:innen, Playlists und Songtexte; mehrere Server
  erscheinen zusammengefasst, ein Album auf zwei Servern nur einmal
- **Überblenden** — wahlweise gehen Titel fließend ineinander über, nicht
  innerhalb eines Albums
- **Hörbücher** — von Audiobookshelf, Jellyfin und Plex: Weiterhören, Reihen,
  Kapitel, Sprecher:innen, Lesezeichen, Tempo je Buch und Schlaf-Timer bis zum
  Kapitelende; der Hörstand landet auf dem Server
- **Podcasts** — direkt aus den Feeds: suchen, per Adresse oder OPML-Datei
  abonnieren, Kapitel mit Bildern, Transkripte zum Mitlesen, Shownotes je
  Kapitel, Stimmverstärker, Pausen kürzen und Mitteilungen bei neuen Folgen
- **Radio** — aus dem offenen Senderverzeichnis radio-browser.info oder als
  eigener Stream: beliebte Sender, Suche, Favoriten
- **Suche** — über alle verbundenen Quellen, auf eine Medienart eingrenzbar
- **Profile** — eigene Quellen, Konten, Hörstände und Downloads je Person;
  Kinderprofile sind mit einem Code oder Face ID gesichert und spielen nur, was
  die Eltern freigeben
- **CarPlay** — Musik, Hörbücher, Podcasts und Radio, mit Kapiteln und Suche
- **iPad** — im Querformat steht der Player neben der Bibliothek
- **Laden** — Folgen, Hörbücher und Musik für unterwegs ohne Netz
- **iCloud** — Podcast-Abos, Stand der Folgen und Lieblingssender auf allen
  eigenen Geräten
- **Hörprotokoll** — gehörte Titel gehen auf Wunsch an ListenBrainz und
  Last.fm, von jedem Server
- **Verlauf und Statistik** — was wann wie lange gehört wurde, auch auf
  anderen Abspielern des Servers
- **Widgets, Kurzbefehle und Siri** — Abspielen, Pause und Weiter auf Home-
  und Sperrbildschirm und im Kontrollzentrum
- Deutsch und Englisch, Hell und Dunkel, VoiceOver

## Installation

**[Im App Store laden »](https://apps.apple.com/app/id6842652031)** — ab iOS
und iPadOS 17, kostenlos.

> Auf Englisch heißt die App **Listen Lounge**. Interne Kennungen wie die
> Bundle-ID `de.godsapp.lampion` tragen noch den früheren Arbeitstitel; sie
> bleiben, damit Updates Einstellungen, Zugänge und Downloads behalten.

Jede Quelle ist freiwillig; Tabs erscheinen nur für verbundene Quellen.

- **Plex** — Anmeldung über plex.tv, auch als Nutzer:in eines Plex Home
- **Audiobookshelf** — Adresse des Servers, dazu Benutzername und Passwort oder
  ein API-Schlüssel
- **Navidrome und andere Subsonic-Server** — Adresse, dazu Benutzername und
  Passwort oder ein API-Schlüssel
- **Jellyfin** — Adresse, dazu Benutzername und Passwort oder ein
  API-Schlüssel
- **Podcasts und Radio** — ohne Konto

## Welche Server passen

| Gegenstück | Nötig | Zuletzt geprüft gegen |
|------------|-------|-----------------------|
| **Plex Media Server** | Musik- oder Hörbuchbibliothek | 1.43.6 |
| **Audiobookshelf** | Konto auf dem Server | 2.39.0 |
| **Navidrome** | Subsonic-API ab 1.16.1 | 0.65.0 |
| **Jellyfin** | Musik- oder Hörbuchbibliothek | – |
| **iOS und iPadOS** | ab 17.0; Suche in CarPlay ab 27 | – |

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
open LauschLounge.xcodeproj
```

Xcode 26 oder neuer und [XcodeGen](https://github.com/yonaskolb/XcodeGen), Ziel
ist iOS 17. In den Signierungs-Einstellungen das eigene Team eintragen, dann
auf Gerät oder Simulator starten. Die App kommt ohne fremde Bibliotheken aus.

Die Logik lässt sich ohne Simulator prüfen:

```bash
cd LauschLoungeKit && swift test
```

## Aufbau

```
LauschLounge
├── LauschLounge/         — die App (SwiftUI): Musik, Hörbücher, Podcasts, Radio,
│                      Player, CarPlay, Einstellungen
├── LauschLoungeWidget/   — Widgets und Schalter fürs Kontrollzentrum
├── Shared/          — App Intents, von App und Widget genutzt
├── LauschLoungeKit/      — Anbindung an Plex, Subsonic, Jellyfin, Audiobookshelf,
│                      Feeds und Radio; über 600 Tests, laufen bei jedem
│                      Pull Request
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
Bausteine, kein Server des Entwicklers. Die App spricht mit den Quellen, die du
verbindest, mit den Feeds deiner Podcasts, dem Podcast-Verzeichnis von Apple
für die Suche und dem Senderverzeichnis radio-browser.info. Nur wenn du es
einschaltest, fragt sie Songtexte bei LRCLIB an und meldet Gehörtes an
ListenBrainz oder Last.fm. Zugänge liegen im Schlüsselbund des Geräts,
Passwörter werden nicht gespeichert.

Die vollständige Erklärung steht unter
[simonluthe.de/apps/lauschlounge/datenschutz](https://simonluthe.de/apps/lauschlounge/datenschutz/),
die Nachweise für Bilder und Dienste unter
[simonluthe.de/apps/lauschlounge/lizenzen](https://simonluthe.de/apps/lauschlounge/lizenzen/).

## Lizenz

Lausch Lounge steht unter der
[GNU Affero General Public License v3.0](LICENSE). Wer Lausch Lounge verändert
und anderen zur Verfügung stellt, auch als Webdienst, legt seinen Quelltext
unter derselben Lizenz offen. Für Beiträge gilt
[CONTRIBUTING.md](CONTRIBUTING.md).

Die Fassungen im App Store verteilt der Urheber als Rechteinhaber selbst.

## Hinweis

Lausch Lounge ist eine unabhängige App. Sie ist kein offizielles Produkt von
Plex, Audiobookshelf, Jellyfin oder Navidrome und wird von keinem
dieser Projekte oder Unternehmen unterstützt oder geprüft.

## Kontakt

Pastor Simon Luthe · [mail@simonluthe.de](mailto:mail@simonluthe.de) ·
[simonluthe.de](https://simonluthe.de)
