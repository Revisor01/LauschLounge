# Changelog

Alle nennenswerten Änderungen an diesem Projekt werden in dieser Datei dokumentiert.

Das Format basiert auf [Keep a Changelog 1.1.0](https://keepachangelog.com/de/1.1.0/),
und dieses Projekt folgt [Semantic Versioning 2.0.0](https://semver.org/lang/de/).

## [Unreleased] - 0.1.0

### Hinzugefügt

- Podcasts direkt auf dem iPhone abonnieren, ohne Music Assistant: nach Namen suchen, eine Feed-Adresse einfügen oder die Liste aus einer anderen Podcast-App als OPML-Datei holen.
- Die Podcasts aus Music Assistant lassen sich mit einem Tipp aufs iPhone übernehmen, samt dem, was schon gehört ist.
- Abonnierte Folgen spielen direkt auf dem iPhone, setzen an der gehörten Stelle fort und lassen sich über AirPlay auf Lautsprecher schicken.
- Die eigenen Abos lassen sich als OPML-Datei für andere Podcast-Apps exportieren.
- Anmeldung an einem Music-Assistant-Server, der im eigenen Netz automatisch gefunden oder per Adresse eingetragen wird.
- Bibliothek mit Musik, Hörbüchern samt „Weiterhören“, Podcasts und Radio sowie eine Suche über alle Quellen.
- Wiedergabe mit Cover, Spulen, Lautstärke, Zufall und Wiederholen, bei Hörbüchern und Podcasts mit 15 Sekunden zurück und 30 vor.
- Lautsprecher wählen, ihre Lautstärke einstellen und die Wiedergabe auf einen anderen Lautsprecher verschieben.
- Warteschlange ansehen und Titel als Nächstes oder hinten anstellen.
- Kurzbefehle und Siri für Abspielen, Pause und den nächsten Titel.
- Widgets für Home- und Sperrbildschirm mit Abspielen, Pause und Weiter sowie ein Schalter im Kontrollzentrum.
- Wiedergabe direkt auf dem iPhone, auch im Hintergrund und mit Steuerung auf dem Sperrbildschirm.
- Musik mit Startseite, Album-, Künstler- und Playlist-Seiten, Radio aus jedem Titel, Favoriten und „Zur Bibliothek hinzufügen“.
- Jeder Titel zeigt, aus welcher Quelle er stammt, und die Musik lässt sich nach Quelle filtern; Hörbücher und Podcasts erscheinen nicht unter Musik.
- Warteschlange umsortieren, einzelne Titel entfernen und leeren.
- Hörbücher mit Weiterhören, Filter und Sortierung sowie einer Seite mit Kapiteln, Sprecher, Verlag und Beschreibung.
- Podcasts mit Folgenliste, Gehört-Stand, Shownotes, Links und Kapiteln.
- Kapitelmarken im Fortschrittsbalken, Wiedergabetempo und Schlaf-Timer bis zum Ende des Kapitels oder der Folge.
- Fortschrittsbalken als Wellenform bei Musik.
- Nach dem Antippen zeigt die App sofort „Wird gestartet …“, weitere Tipper starten nichts doppelt.
- Hörbücher mit Übersicht aus Weiterhören, Zuletzt hinzugefügt und Reihe fortsetzen sowie eigenen Reitern für Reihen und alle Bücher.
- Podcasts mit der neuesten Folge jeder Sendung, einer Wiedergabeliste aus den neuesten ungehörten Folgen und einer Liste aller Folgen.
- Bibliothek, Reihen, Folgen und Cover bleiben auf dem Gerät gespeichert und erscheinen beim Start sofort, frische Daten kommen im Hintergrund nach.
- Das Hörbuchregal lädt etwa doppelt so schnell.
- Freiwillige Unterstützung der Entwicklung.
- Mehrere Lautsprecher spielen gleichzeitig dasselbe: einzeln zuschalten oder alle auf einmal, mit gemeinsamer Lautstärke.
- Eine zweite Adresse für unterwegs, auf die die App wechselt, wenn zu Hause kein Server antwortet.
- Einstellbare Sprungweiten für Hörbücher und Podcasts sowie ein Knopf zum Leeren des Zwischenspeichers.
- Claude als Assistent: Mit dem eigenen API-Schlüssel sucht und spielt Claude auf Zuruf Musik, Hörbücher, Podcasts und Radio, steuert die Lautstärke und gruppiert Lautsprecher.
- Eine Speicherseite in den Einstellungen zeigt, wie viel Platz Listen und Cover belegen, und entfernt sie einzeln oder zusammen.
- Podcastfolgen zeigen in jeder Liste ihr Cover.
- Podcastfolgen lassen sich aufs iPhone laden, auch bei gesperrtem Bildschirm, und spielen dann ohne Server, etwa unterwegs ohne Netz.
- Was ohne Server gehört wurde, kommt beim nächsten Verbinden als Hörstand beim Server an.
- Ein eigener Reiter zeigt alle geladenen Folgen; die Speicherseite zeigt ihren Platz und entfernt sie.
- Beim Laden von Hörbüchern, Reihen und neuen Podcast-Folgen zeigt ein Balken, wie weit es ist („34 von 95“).
- Reihen, die beim Laden nicht geantwortet haben, behalten ihren letzten Stand und lassen sich mit einem Tipp erneut abfragen.
- Die Wellenform bei Musik ist feiner, füllt sich flüssig, zeigt einen Abspielkopf, beim Spulen die Zielzeit und unter dem Balken auch die Gesamtdauer.
- Hörbücher von Audiobookshelf lassen sich aufs iPhone laden und ohne Server hören; dafür trägt man einmal einen eigenen Audiobookshelf-Schlüssel in den Einstellungen ein.
- Geladene Hörbücher erscheinen in der Hörbuch-Übersicht unter „Geladen“.
- Anmeldung bei Plex über plex.tv; die App wählt denselben Plex-Server, den Music Assistant nutzt, und erreicht ihn zu Hause wie unterwegs.
- Titel, Alben und Playlists aus Plex lassen sich aufs iPhone laden, mit Fortschritt „7 von 12 geladen“.
- Geladene Musik spielt ohne Server am Stück, mit Weiter, Zurück, „Als Nächstes“ und Sperrbildschirm.
- Eine Seite „Geladen“ und ein Regal auf der Musik-Startseite zeigen alle geladenen Alben und Playlists, mit „Alles zufällig“.
- Geladene Titel tragen in jeder Liste ein Zeichen.

### Behoben

- Cover von fremden Adressen laden ohne die Anmeldedaten des Servers; die gehen nur noch an den eigenen Server.
- Gruppen lassen sich frei zusammenstellen: Das iPhone erscheint in jeder Gruppe, jeder Lautsprecher behält dort seine eigene Lautstärke, und wer die Gruppe führt, kann sie verlassen, die Musik spielt dann auf den übrigen weiter.
- Hörbücher und Reihen laden wieder bei großen Sammlungen: Die App fragt den Server nicht mehr mit allem auf einmal an, und eine Reihe, die nicht antwortet, leert nicht mehr die ganze Übersicht.
- Folgen, die schon gehört sind, verschwinden aus „Neu“.
- Lädt das Cover einer Folge nicht, erscheint das Cover des Podcasts.
- Der Abspielknopf bei Folgen und Hörbüchern zeigt wieder sein Symbol, und die Dauer einer neuen Folge steht nicht mehr doppelt da.
- Bei Wiedergabe auf dem iPhone folgen Regler und Lautstärketasten derselben Lautstärke, und der Server sieht jede Änderung.
- „Zuletzt hinzugefügt“ unter Musik mischt die Quellen, statt nach einem großen Import nur eine zu zeigen.
- Reihen und neue Podcast-Folgen laden zu Ende, auch wenn man die Ansicht vorher verlässt; ein unvollständiger Stand gilt nicht mehr als aktuell.
