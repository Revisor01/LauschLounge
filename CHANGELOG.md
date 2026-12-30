# Changelog

Alle nennenswerten Änderungen an diesem Projekt werden in dieser Datei dokumentiert.

Das Format basiert auf [Keep a Changelog 1.1.0](https://keepachangelog.com/de/1.1.0/),
und dieses Projekt folgt [Semantic Versioning 2.0.0](https://semver.org/lang/de/).

## [Unreleased]

## [1.1.0] – 2026-12-30

### Hinzugefügt

- In CarPlay lässt sich das Profil wechseln; aus einem Kinderprofil heraus bleiben die anderen Profile dort gesperrt.
- Siri spielt auf Zuruf aus der eigenen Bibliothek, etwa ein Hörbuch, Album, Podcast oder einen Sender; in CarPlay steht dafür eine Siri-Zeile über den Listen, auch wenn die Tastatur während der Fahrt gesperrt ist.
- „Alle ungehörten“ und „Neue Folgen“ bei den Podcasts haben einen Knopf, der alle Folgen der Liste nach einer Rückfrage als gehört markiert.

### Geändert

- Ein einzeln gestartetes Hörbuch spielt danach die noch nicht gehörten Bände seiner Reihe ab; der Schalter dafür heißt jetzt „Automatisch weiterspielen“.

### Behoben

- Hörbücher und Folgen, deren Stream kurz vor Schluss abreißt, bleiben nicht mehr am Ende stehen: sie gelten als gehört, und das Nächste in der Warteschlange startet.
- Eine zu Ende gehörte Folge oder ein Hörbuch verschwindet aus dem Player und vom Sperrbildschirm, wenn nichts mehr folgt.

### Sonstiges

- Ordner, Ziele und Module im Quelltext tragen jetzt den Namen der App statt des früheren Arbeitstitels.

## [1.0.0] – 2026-12-17

Die erste Veröffentlichung.

### Hinzugefügt

- Musik, Hörbücher, Podcasts und Radio in einer App und einer gemeinsamen Warteschlange; Tabs erscheinen nur für verbundene Quellen, Podcasts und Radio lassen sich ausblenden.
- Musik von Plex, Jellyfin, Navidrome und anderen Subsonic-Servern: Startseite, Alben, Künstler, Playlists, Suche und Downloads; Titel, die auf mehreren Servern liegen, erscheinen nur einmal.
- Songtexte im Player, synchron mitlaufend, von Plex oder auf Wunsch aus der freien Sammlung LRCLIB.
- Überblenden zwischen Musiktiteln, automatisches Weiterspielen mit ähnlichen Titeln, Lautheit angleichen und Sterne für Titel aus Plex.
- Hörbücher von Audiobookshelf, Jellyfin und Plex mit Weiterhören, Reihen, Kapiteln, Sprechern, Lesezeichen und Downloads; der Hörstand und die Hörsitzungen landen auf dem Server, auch nachgereicht nach einer Fahrt ohne Netz.
- „Reihe fortsetzen“ mit dem zuletzt gehörten Buch vorn; Reihen lassen sich ausblenden oder nach 4, 8 oder 16 Wochen ohne Hören automatisch entfernen.
- Podcasts direkt aus den Feeds: suchen, per Adresse oder OPML-Datei abonnieren, Weiterhören, eine Playlist mit allen ungehörten Folgen und Mitteilungen bei neuen Folgen.
- Kapitel mit Bildern und eigenen Shownotes, Transkripte zum Mitlesen, auch bei Podcasts mit eingefügter Werbung.
- Eigene Einstellungen je Podcast: Tempo, Intro und Outro überspringen, wann eine Folge als gehört gilt, Reihenfolge und Downloads.
- Radio aus dem offenen Senderverzeichnis radio-browser.info oder als eigener Stream, mit Favoriten.
- Ein Player mit Kapitelzeit, Tempo je Buch, Stimmverstärker, „Pausen kürzen“, Schlaf-Timer bis zum Kapitelende und Rücksprung nach Pausen und Durchsagen.
- Eine Suche über alle Quellen, auf eine Medienart eingrenzbar; Umlaute und Wortreihenfolge spielen keine Rolle.
- Profile mit eigenen Quellen, Konten, Hörständen, Downloads und Verlauf; Kinderprofile sind mit einem Eltern-Code oder Face ID gesichert, spielen nur freigegebene Podcasts und Sender und öffnen keine Links.
- CarPlay mit Musik, Hörbüchern, Podcasts und Radio, Buchseiten mit Kapiteln, Kapitelpfeilen im Player und einer Suche ab iOS 27.
- Auf dem iPad im Querformat der Player als Panel neben der Bibliothek.
- Verlauf und Hörstatistik über alle Medien, auch mit Zeit von anderen Abspielern des Servers.
- Abgleich von Podcast-Abos, Folgenständen und Lieblingssendern über iCloud.
- Hörprotokoll an ListenBrainz und Last.fm, von jedem Server.
- Widgets für Home- und Sperrbildschirm, ein Schalter im Kontrollzentrum, Kurzbefehle und Siri auf Deutsch und Englisch.
- Eigene Hauptfarbe, Hell und Dunkel, VoiceOver, ab iOS und iPadOS 17.
- „Nachweise und Lizenzen“ in den Einstellungen und ein freiwilliges Trinkgeld.

### Sonstiges

- Die App erhebt keine Daten und verfolgt niemanden; Zugänge liegen im Schlüsselbund, Passwörter werden nicht gespeichert.
