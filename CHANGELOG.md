# Changelog

Alle nennenswerten Änderungen an diesem Projekt werden in dieser Datei dokumentiert.

Das Format basiert auf [Keep a Changelog 1.1.0](https://keepachangelog.com/de/1.1.0/),
und dieses Projekt folgt [Semantic Versioning 2.0.0](https://semver.org/lang/de/).

## [Unreleased] - 0.1.0

### Hinzugefügt

- Überblenden zwischen Musiktiteln als Option in den Musikeinstellungen, 2 bis 12 Sekunden; nicht innerhalb eines Albums und nicht bei Hörbüchern oder Podcasts.
- Claude legt auf wie ein DJ: Es sieht zuerst, welche deiner Künstler:innen zur gewünschten Stimmung passen, plant aus eigenem Musikwissen, prüft die Auswahl gegen deine Bibliothek und ergänzt aus Stimmungen, Genres und Klanganalyse deiner Musik; Genrewechsel laufen über einen Weg im Klang statt eines harten Sprungs.
- Claude Haiku ist jetzt das voreingestellte Modell, weil es zum Zusammenstellen reicht und am wenigsten kostet.
- Claude als Assistent mit eigenem API-Schlüssel: In den Einstellungen Schlüssel hinterlegen und Modell wählen (Opus, Sonnet oder Haiku), dann über die Funken oben oder im Player Wünsche äußern; Claude sucht in Musik, Hörbüchern und Podcasts und spielt ab.
- „Playlist für heute“: Claude stellt die aktuellen ungehörten Podcastfolgen zusammen und mischt die Musik des Tages dazwischen.
- Eine angetippte Podcastfolge zieht die nächsten Folgen ihrer Sendung in der Reihenfolge der Liste nach; zu Ende gehörte werden übersprungen. Abschaltbar in den Wiedergabe-Optionen unter „Automatisch weiterspielen“.
- „Reihe abspielen“ auf der Seite einer Hörbuchreihe spielt alle noch nicht gehörten Bücher nacheinander; ein einzelnes Buch spielt weiter für sich.
- Songtext und Transkript öffnen sich im Player an der Stelle des Covers; ein Knopf öffnet sie groß, ein zweiter bringt das Cover zurück. Neben dem Kapitelnamen springen zwei Knöpfe zum vorigen oder nächsten Kapitel.
- Die Details einer Folge zeigen, wie viele Kapitel und Kapitelnotizen sie hat und ob es ein Transkript gibt; ein Tipp darauf öffnet das Transkript zum Lesen, auch ohne dass die Folge läuft. Die Details eines Hörbuchs zeigen die Zahl der Kapitel. Die Medien-Infos im Player nennen Kapitel und Transkript, bei Liedern, ob es einen Songtext gibt.
- Auf dem iPad im Querformat steht der Player als Panel rechts neben der Bibliothek, mit Cover, Steuerung, Kapiteln und Transkript; die Leiste unten entfällt dann. Ein Knopf oben blendet das Panel ein und aus, die Wahl bleibt je Profil erhalten.
- Songtexte im Player, groß auf der Farbe des Covers: synchronisiert, wo möglich, die gesungene Zeile leuchtet und läuft mit, ein Tipp auf eine Zeile springt an die Stelle. Wer selbst blättert, kommt mit „Mitlesen“ zurück. Zuerst von Plex, sonst auf Wunsch aus der freien Sammlung LRCLIB.
- Stimmverstärker und „Pausen kürzen“ für Podcasts, direkt im Tempo-Menü des Players: leise Stimmen werden lauter, Pausen laufen doppelt so schnell. Während eine Pause gekürzt wird, zeigt die Tempo-Anzeige live, wie schnell sie gerade läuft.
- Bietet ein Podcast ein Transkript an, lässt es sich neben dem Titel im Player öffnen, im selben Stil wie die Songtexte; die gerade gesprochene Stelle ist hervorgehoben, läuft mit, und ein Tipp springt dorthin. Schon abonnierte Podcasts werden dafür einmal neu eingelesen.
- Lesezeichen mit Notiz für Hörbücher und Folgen: im Player setzen, anspringen, Notiz ändern oder löschen. Bei Hörbüchern aus Audiobookshelf liegen sie auf dem Server und erscheinen auch dort, bei Folgen kommen sie über iCloud auf die anderen Geräte.
- Die Hörbuch-Übersicht zeigt oben, wie viele Bücher in den letzten 7, 30 oder 365 Tagen zu Ende gehört wurden und wie lang sie zusammen sind.
- „Alle Bücher“ lässt sich auf heruntergeladene Bücher, eine Sprache oder ein Genre eingrenzen.
- Medien-Infos über das Info-Zeichen neben dem Titel im Player: ob aus dem Netz oder heruntergeladen, Codec, Container, Bitrate, Kanäle, Abtastrate und Dateigröße.
- Ein Hörbuch kann im Tempo-Menü ein eigenes Tempo bekommen; alle anderen behalten das allgemeine.
- Der Player kann ganz in der Farbe des Covers erscheinen statt nur mit einem Schein dahinter.
- Für den Bilder-Speicher lässt sich eine Grenze festlegen; darüber gehen die am längsten nicht gezeigten Cover zuerst.
- Folgen lassen sich als Link teilen, auf Wunsch ab der Stelle, an der man gerade ist.
- Auf Wunsch steht die Zahl neuer, ungehörter Folgen am App-Symbol.
- Wiedergabe-Optionen für Hörbücher und Podcasts:
  - Kapitelzeit statt Buchzeit in Player, Sperrbildschirm und CarPlay.
  - Restzeit des Buchs auf dem Sperrbildschirm; der Regler dort lässt sich abschalten, damit niemand versehentlich springt.
  - Nach einer Pause springt die Wiedergabe je nach Pausenlänge ein Stück zurück, nach Anrufen oder Navigationsansagen um einstellbare Sekunden; kurz nach einem Kapitelanfang geht es an diesem Anfang weiter.
  - Mehrmaliges schnelles Tippen auf Vor oder Zurück springt jedes Mal weiter.
  - Der Bildschirm bleibt auf Wunsch an, solange das Gerät lädt und der Player offen ist.
- Schlaf-Timer bis zum Ende des nächsten oder eines gewählten Kapitels. Er blendet am Ende aus und startet auf Wunsch neu, wenn man innerhalb von fünf Minuten weiterhört.
- Der Player zeigt mittig unter dem Balken, wie lange es beim eingestellten Tempo noch dauert, und neben dem Kapitel, das wievielte es ist.
- Eltern können in den Einstellungen einen eigenen Code mit 4 bis 8 Ziffern für Kinderprofile festlegen. Er öffnet das Kinderprofil zum Verlassen und für die Einstellungen; Face ID, Touch ID oder der Gerätecode gehen weiterhin, lassen sich aber abschalten, wenn die Kinder den Gerätecode kennen. Nach fünf falschen Versuchen wartet die Eingabe eine Minute.
- Die Statusleiste mit Uhrzeit und Akku lässt sich unter „Darstellung“ ausblenden, etwa für ein iPad im Wandrahmen.
- Der Verlauf zeigt bei jedem Eintrag vorn, wie lange er insgesamt gehört wurde, statt wie oft er gestartet wurde. Für ältere Einträge zählen zu Ende gehörte Durchgänge mit ihrer vollen Länge und der angefangene Teil; ab jetzt wird jede Minute gezählt, auch Hörzeit von anderen Playern des Hörbuchservers.
- Die Playlists „Neue Folgen“ und „Alle ungehörten“ im Podcast-Tab lassen sich antippen und zeigen ihre Folgen in der Reihenfolge, in der sie spielen; der Abspielknopf startet sie weiter direkt.
- Im Kinderprofil und unter iOS 17 steht der kleine Player immer fest über der Tab-Leiste, auch auf Seiten tiefer im Reiter wie einer Reihe oder einem Hörbuch, damit Kinder ihn jederzeit finden.
- Die App läuft jetzt schon ab iOS und iPadOS 17, also auch auf älteren iPads wie dem iPad der 6. Generation; dort fehlt nur der Schalter im Kontrollzentrum.
- Bei den Hörbüchern lassen sich die Reihen und die Bücher einer Reihe wie „Alle Bücher“ als Liste oder als Kacheln zeigen; die Liste nennt bei jeder Reihe, wie viele Bücher schon gehört sind.
- In den Einstellungen gibt es „Nachweise und Lizenzen“: Copyright, genutzte Dienste und Verzeichnisse, Herkunft der Bilder und Markenhinweise, auch ohne Netz lesbar.
- Lausch Lounge läuft jetzt auch in CarPlay, mit Musik, Hörbüchern, Podcasts und Radio.
- Bei jeder fünften Öffnung bittet die App abwechselnd um ein freiwilliges Trinkgeld und um eine Bewertung im App Store; die Bitte um Unterstützung endet mit dem ersten Trinkgeld, wie oft die Bewertung erscheint, begrenzt iOS. In Kinderprofilen und bei offenem Player fragt sie nie. Ganz oben in den Einstellungen stehen „Projekt unterstützen“ und „Rezension schreiben“.
- Die App gibt es auf Englisch als „Listen Lounge“, auf dem Homescreen „Listen“; auf Deutsch bleibt sie „Lausch Lounge“ und „Lausch“.
- In der unteren Leiste des Players führt ein Knopf zum Album, zum Podcast oder zum Hörbuch des Laufenden: Der Player schließt sich, und die Seite öffnet sich im passenden Tab.
- Die Seite einer Podcastfolge zeigt die vollständigen Shownotes mit Überschriften, Listen und allen Links statt nur der kurzen Beschreibung, bei den neuesten 30 Folgen jedes Podcasts.
- Im Player liegen die Shownotes des laufenden Kapitels einen Wisch nach links neben dem Cover und wechseln mit dem Kapitel mit.
- Kapitel von Podcasts zeigen ihre eigenen Shownotes, auch bei einer Folge, die vor dem Aktualisieren des Feeds gestartet wurde, wenn die Folge sie unter dem Kapiteltitel führt, etwa die Quellen bei der Lage der Nation: In der Kapitelliste im Player und bei der Folge öffnet das Notizsymbol neben dem Kapitel dessen Notizen mit allen Links.
- Nach einem Profilwechsel und zurück steht die zuletzt gespielte Wiedergabe wieder pausiert im Player, mit Warteschlange und Stelle; ebenso nach einem Neustart der App.
- Langes Drücken auf eine Podcastfolge unter „Weiterhören“ öffnet dasselbe Menü wie in der Folgenliste: abspielen, als Nächstes, in die Warteschlange, als gehört markieren und laden.
- Der Podcast-Tab hat neben „Neue Folgen“ eine zweite Playlist „Alle ungehörten“: alle noch nicht zu Ende gehörten Folgen aller Podcasts, die neuesten zuerst, mit einem Tipp abspielbar.
- Navidrome und Jellyfin lassen sich wahlweise mit Name und Passwort oder mit einem API-Schlüssel verbinden. Bei Jellyfin gehört zum Schlüssel der Name des Benutzers, dessen Bibliothek erscheinen soll; die Einstellungen zeigen, wenn ein Konto per Schlüssel angemeldet ist.
- Musik von mehreren Servern wird zusammengefasst: In der Suche, auf der Startseite und in den Listen unter „Alle Quellen“ erscheinen Künstler, Alben und Titel, die auf mehreren Servern liegen, nur einmal, mit dem Zeichen jedes Servers, der sie hat. Gespielt wird vom zuerst genannten.
- Der Hörbuch-Tab zeigt oben neben der Ansicht eine Auswahl der Server, wenn Hörbücher von mehreren kommen: alle zusammen oder nur Audiobookshelf, Jellyfin oder Plex, wie im Musik-Tab.
- Die Suche lässt sich auf eine Medienart beschränken: Alles, Musik, Hörbücher oder Podcasts. Sender sucht man im Radio-Tab.
- Der Musik-Tab hat eine eigene Suche nach Künstlern, Alben und Titeln, wie die Tabs Hörbücher, Podcasts und Radio.
- Jedes Profil verwaltet seine Podcasts und Sender in seinen eigenen Einstellungen: suchen, per Link hinzufügen, aus dem eigenen Profil übernehmen oder entfernen; ein Kinderprofil bekommt dort Kindersender vorgeschlagen.
- Radiosender lassen sich wie Podcasts per Link hinzufügen: mit der Adresse des Streams oder einer .pls- oder .m3u-Datei; sie landen bei den Favoriten.
- Ein Profil kann sich bei Plex als eingeschränkter Nutzer aus dem eigenen Plex Home anmelden, auf Wunsch mit dessen PIN; Plex zeigt ihm dann nur die freigegebenen Bibliotheken.
- Profile für andere Personen und für Kinder: Jedes Profil hat eigene Server-Konten, Folgenstände, Downloads und einen eigenen Verlauf. Ein Kinderprofil spielt nur die Podcasts und Sender, die die Eltern auswählen; neue Podcasts suchen, Abos kündigen und die Einstellungen öffnen geht dort nur mit Face ID oder dem Gerätecode, ebenso das Verlassen des Profils. Auf einem Gerät ohne Gerätecode bleibt niemand darin gefangen. Das eigene Profil bekommt einen Namen, andere Profile lassen sich in der Liste per Wischen entfernen.
- Die Einstellungen zeigen bei Plex, Audiobookshelf, Jellyfin und Navidrome, mit welchem Konto die App angemeldet ist.
- Hörbücher unter „Weiterhören“ lassen sich lange gedrückt aus der Reihe nehmen, auf den Anfang zurücksetzen oder als beendet markieren; das gilt auch in Audiobookshelf.
- Abgleich über iCloud: Abonnierte Podcasts, der Stand jeder Folge und die Lieblingssender sind auf iPhone und iPad gleich (Einstellungen, an).
- Hörprotokoll: Gehörte Titel gehen an ListenBrainz (mit dem eigenen Token) und an Last.fm, von jedem Server; der laufende Titel erscheint dort als „läuft gerade“ (Einstellungen > Musikwiedergabe).
- Musik von Jellyfin: Startseite mit zuletzt gehörten, neuen, oft gehörten und Lieblingsalben, dazu Alben, Künstler (auch in großen Bibliotheken ohne lange Wartezeit), Playlists, Suche, Downloads in beiden Qualitäten und automatisches Weiterspielen über den Mix des Servers; gehörte Titel zählt der Server mit.
- Hörbücher von Jellyfin: alle Bücher mit Serien, Weiterhören, Kapiteln, Sprechern und Downloads; der Hörstand landet auf dem Server und gilt auch in Jellyfins eigenen Apps. Ein Buch aus mehreren Dateien erscheint als ein Buch. Ist auch Audiobookshelf verbunden, lassen sich die Jellyfin-Hörbücher in den Einstellungen zuschalten.
- Hörbücher von Plex: In den Einstellungen steht jede Plex-Bibliothek auf Musik, Hörbücher oder Aus. Jedes Album einer Hörbuch-Bibliothek erscheint als ein Buch mit Kapiteln, Weiterhören und Downloads, Autoren mit mehreren Büchern als Reihe; mehrere Hörbuch-Bibliotheken ergeben ein gemeinsames Regal. Der Hörstand landet auf dem Server und gilt auch in Plex' eigenen Apps. Bisher ausgeschaltete Bibliotheken bleiben aus.
- Musik von Navidrome und anderen Subsonic-Servern: Startseite mit zuletzt gehörten, neuen, oft gehörten und markierten Alben, dazu Alben, Künstler, Playlists, Suche, Sterne, Downloads in beiden Qualitäten und automatisches Weiterspielen; gehörte Titel zählt der Server mit.
- Automatisch weiterspielen: Endet die Warteschlange mit einem Titel aus Plex, folgen ähnlich klingende Titel aus der eigenen Bibliothek (Einstellungen > Musikwiedergabe, an).
- Titel aus Plex lassen sich im Menü mit einem bis fünf Sternen bewerten; die Sterne stehen in der Titelzeile und gelten auch in Plexamp.
- Albumseiten markieren die bekanntesten Titel mit einer Flamme, nach den Hörerzahlen, die Plex mitliefert.
- Kleinere Downloads: Musik aus Plex lässt sich als MP3 laden, das je nach Titel ein Fünftel bis die Hälfte weniger Platz braucht (Einstellungen > Musikwiedergabe).
- Lautheit angleichen: Musik aus Plex spielt etwa gleich laut, Alben behalten ihr eigenes Verhältnis (Einstellungen > Musikwiedergabe, an).
- Hörbücher und Podcasts haben oben wie Musik einen Knopf zu allem, was auf dem iPhone geladen ist; bei Podcasts ersetzt er den Reiter „Geladen“.
- Das Download-Menü eines Albums oder einer Playlist nennt den belegten Speicher.
- Album- und Playlist-Cover zeigen, ob alles geladen ist oder nur ein Teil (gestrichelter Rand).
- Langes Drücken auf eine Reihe oder ein Buch unter „Reihe fortsetzen“ blendet die Reihe dort aus oder holt sie zurück.
- Alben und Playlists haben auf ihrem Cover einen Abspielen-Knopf wie Hörbücher und Folgen; läuft das Album gerade, pausiert er es.
- In den Einstellungen zeigt ein Wiedergabe-Protokoll, wann die Wiedergabe begonnen, angehalten oder abgebrochen hat und warum, etwa durch eine Unterbrechung, einen Wechsel des Lautsprechers oder einen Ladefehler; es lässt sich teilen und leeren.
- Jeder Podcast kann bei neuen Folgen eine Mitteilung schicken; einschalten lässt sich das in seinen Einstellungen, ein Tipp auf die Mitteilung öffnet die Folge.
- Podcasts haben oben „Weiterhören“ mit den angefangenen Folgen als Karten, wie bei den Hörbüchern: zuletzt gehörte zuerst, mit Fortschritt im Cover und Restzeit.
- Jeder Podcast hat eigene Einstellungen: Geschwindigkeit, Intro und Outro überspringen, wann eine Folge als gehört gilt, Reihenfolge der Folgen und oben anheften, dazu wie bisher die Downloads.
- Im Menü eines Podcasts gibt es „Website öffnen“ und „Downloads entfernen“.
- Im Menü eines Podcasts lassen sich alle Folgen auf einmal als gehört markieren.
- In den Einstellungen lässt sich für Hörbücher und für Podcast-Folgen getrennt wählen, ab wie viel Prozent sie als beendet gelten (am Ende, ab 99, 98, 95 oder 90 %), damit Abspann und Outro nicht durchlaufen müssen; jeder Podcast kann es eigens festlegen.
- Der Hörstand-Knopf neben Play bietet immer beide Wege: als beendet markieren und auf Anfang zurücksetzen.
- Jedes Cover zeigt selbst, wie es um sein Stück steht: ein Balken am unteren Rand, solange es angefangen ist, oben rechts ein Haken, wenn es gehört ist, und ein Pfeil, wenn es auf dem iPhone liegt.
- Oben links zeigt ein kleiner Ring, wenn im Hintergrund etwas lädt; ein Tipp nennt, was gerade läuft und wie weit es ist.
- Unter Speicher stehen die gesicherten Buchdaten mit Anzahl und Größe und lassen sich dort erneuern.
- Der Fortschrittsbalken im Player zeigt heller, wie weit der Stream schon geladen ist; bei geladenen Folgen und Büchern ist er ganz gefüllt.
- Hörbücher bleiben auf dem Gerät: Kapitel und Dateien aller Bücher werden im Hintergrund gesichert, so öffnen sich Buchseiten sofort und auch ohne Verbindung.
- Die Hörstatistik ist klar gegliedert: Heute, Überblick und Wohin die Zeit ging stehen jeweils in eigenen Abschnitten mit sichtbaren Karten.
- Musik von Plex: Startseite mit zuletzt gehörten und neuen Alben, dazu Alben, Künstler und Playlists; Anmeldung über plex.tv, zu Hause wie unterwegs.
- „Alle Quellen“ im Musik-Tab: Startseite, Alben, Künstler und Playlists zeigen alle Plex-Bibliotheken zusammen, jedes Cover mit dem Zeichen seiner Quelle; einzeln wählen lassen sich die Quellen weiter oben rechts.
- Verlauf über die Uhr oben in jedem Tab: alles Gehörte nach Tagen, mit wie oft gestartet und wie oft zu Ende gehört; Einträge lassen sich wegwischen oder der Verlauf ganz leeren.
- Die Hörbuchseite zeigt „Gehört“ deutlich unter dem Titel und auf dem Cover, dazu wie oft; Genres, zuletzt gehört und Anzahl der Starts stehen als Kacheln, ein Genre öffnet seine Bücher, und die Kapitelliste lässt sich einklappen.
- Jedes Hörbuch, Album und jede Folge zeigt seinen Verlauf: wann es in die Bibliothek kam, wann und wie lange es gehört wurde, auch auf anderen Abspielern, und was dieses iPhone dazu weiß.
- Kacheln für Dateigröße, Aufnahmedatum, Wiedergaben und gehörte Zeit; mehrere Genres stehen zusammen in einer Kachel.
- Der Verlauf eines Albums zeigt jedes Hören auf jedem Gerät, mit Gerätename und wie viele Titel; Hörbücher zeigen, wann sie begonnen und zu Ende gehört wurden, auch auf anderen Abspielern.
- Buch- und Folgenseite: neben „Abspielen“ sitzen zwei kleine Knöpfe zum Laden und für den Hörstand (gehört, begonnen, neu); unter dem Titel steht, wann zuletzt zu Ende gehört und wie oft. Alle Kacheln sind gleich groß.
- Hörstatistik oben im Verlauf: heute gehört, die letzten sieben Tage als Balken, Tage am Stück, insgesamt, Lieblingstag und längster Tag, dazu wie sich die Zeit auf Musik, Hörbücher, Podcasts, Radio und andere Abspieler verteilt.
- Neue Regale „Am meisten gespielt“ bei Musik aus Plex und „Am meisten gehört“ bei Hörbüchern, gezählt über alle Abspieler des Servers.
- Eigene Hauptfarbe frei wählbar in den Einstellungen unter Darstellung; Flächen und Kacheln nutzen durchgehend denselben ruhigen Ton.
- Player neu geordnet: Wiedergabe als farbiger Knopf in der Mitte, daneben Zufall und Wiederholen bei Musik oder Tempo und Kapitel beim gesprochenen Wort; darunter eine ruhige Leiste mit Timer, Lautsprecher und Warteschlange.
- Der Schlaftimer steht jetzt bei allem bereit, auch bei Musik (bis zum Ende des Titels) und Radio.
- Folgen zeigen ihre Nummer und Staffel als Kachel, wo der Feed sie angibt.
- Die Kacheln mit Angaben zu Buch, Album und Folge stehen als Raster untereinander, ohne seitliches Scrollen.
- Der Verlauf zeigt auch Hörbücher, die mit anderen Abspielern an Audiobookshelf gehört wurden, etwa im Browser.
- Reihen lassen sich aus „Reihe fortsetzen“ ausblenden, über das Kontextmenü im Regal oder das Menü der Reihe; die Wahl gilt wie in Audiobookshelf auf allen Geräten und lässt sich in den Einstellungen zurücknehmen.
- Jeder Podcast hat eigene Download-Einstellungen in seinem Menü: wie viele neue Folgen vorgeladen werden und wann gehörte Folgen wieder gehen; ohne eigene Wahl gilt die allgemeine Einstellung.
- Gehörte Folgen können sofort, nach einem Tag, nach sieben oder dreißig Tagen oder nie entfernt werden, allgemein und je Podcast.
- Podcast-Kapitel vollständig: aus der Kapiteldatei des Feeds oder aus der Audiodatei selbst (MP3 und M4A), mit Kapitelbildern, die im Player an die Stelle des Covers treten, und Links je Kapitel.
- Kacheln auch bei Alben (Jahr, Titelzahl, Dauer, Genre, zuletzt gehört) und bei Podcastfolgen (wie oft gehört, zuletzt gehört).
- Speicher je Medienart: Musik, Hörbücher und Podcasts zeigen ihre Downloads mit Größe und lassen sich einzeln leeren; gehörte Folgen und beendete Bücher können automatisch verschwinden, und das automatische Laden der Podcasts sitzt jetzt hier.
- Hauptfarbe und Covergröße in den Einstellungen unter „Darstellung“ wählbar.
- Sind mehrere Musikbibliotheken verbunden, wechselt ein Knopf oben im Musik-Tab zwischen ihnen.
- Mehrere Plex-Musikbibliotheken: In den Einstellungen lässt sich jede Bibliothek ein- und ausschalten, im Musik-Tab wechselt der Knopf oben zwischen ihnen, und die Suche findet in allen eingeschalteten.
- Alle Hörbücher als Liste mit Länge oder Restzeit und Fortschritt, wahlweise als Raster; sortierbar nach neu, alt, Titel, Autor, Länge und Fortschritt.
- Die Seite eines Hörbuchs zeigt den Fortschritt auf dem Cover, Autor, Sprecher und Genres unter dem Titel, die Restzeit im Abspielknopf, Reihe, Dauer, Erscheinungsjahr und Verlag als kleine Kacheln (die Reihe öffnet sich mit einem Tipp) und die Kapitel in einem eigenen Block.
- Hörbücher direkt von Audiobookshelf mit Weiterhören, Reihen, allen Büchern, Kapiteln und Beschreibung; der Hörstand gleicht sich mit Audiobookshelf ab und wird nachgereicht, wenn unterwegs kein Netz da ist.
- Radio aus dem offenen Senderverzeichnis: beliebte Sender des eigenen Landes, Suche, zuletzt gehörte Sender und Favoriten zum Umsortieren.
- Podcasts direkt auf dem iPhone abonnieren: nach Namen suchen, eine Feed-Adresse einfügen oder die Liste aus einer anderen Podcast-App als OPML-Datei holen; die eigenen Abos lassen sich als OPML-Datei exportieren.
- Podcastfolgen automatisch laden: Unter Speicher festlegen, wie viele der neuesten ungehörten Folgen je Podcast auf dem iPhone liegen (1 bis 10); neue Folgen kommen von selbst, ab und zu auch im Hintergrund, auf Wunsch nur im WLAN.
- Podcasts mit der neuesten Folge jeder Sendung, einer Wiedergabeliste aus den neuesten ungehörten Folgen, allen Folgen, Shownotes, Links und Kapiteln.
- Alles spielt direkt auf dem iPhone, auch im Hintergrund und mit Steuerung auf dem Sperrbildschirm; über AirPlay geht der Ton an jeden AirPlay-Lautsprecher.
- Tabs erscheinen nur für verbundene Quellen: Musik mit Plex, Hörbücher mit Audiobookshelf; Podcasts und Radio lassen sich in den Einstellungen ausblenden.
- Eine Begrüßung beim ersten Start, auf der sich die Quellen gleich verbinden lassen.
- Eine Suche über Musik aller Quellen, Hörbücher (auch nach Reihe, Autor und Sprecher), abonnierte Podcasts mit ihren Folgen, und neue Podcasts zum Abonnieren; jeder Bereich zeigt erst fünf Treffer und klappt auf.
- Wiedergabe mit Cover, Spulen, Lautstärke, Zufall und Wiederholen, bei Hörbüchern und Podcasts mit einstellbaren Sprüngen zurück und vor.
- Warteschlange ansehen, Titel als Nächstes oder hinten anstellen, umsortieren, entfernen und leeren.
- Kapitelmarken im Fortschrittsbalken, Wiedergabetempo und Schlaf-Timer bis zum Ende des Kapitels oder der Folge; Radio zeigt „Live“ statt eines Balkens.
- Kurzbefehle und Siri für Abspielen, Pause und den nächsten Titel.
- Widgets für Home- und Sperrbildschirm mit Abspielen, Pause und Weiter sowie ein Schalter im Kontrollzentrum.
- Podcastfolgen, Hörbücher sowie Titel, Alben und Playlists aus Plex lassen sich aufs iPhone laden und spielen dann ohne Netz, mit Fortschritt „7 von 12 geladen“.
- Eine Seite „Geladen“ und ein Regal auf der Musik-Startseite zeigen alle geladenen Alben und Playlists, mit „Alles zufällig“; geladene Titel tragen in jeder Liste ein Zeichen.
- Listen und Cover bleiben auf dem Gerät gespeichert und erscheinen beim Start sofort; eine Speicherseite zeigt, wie viel Platz sie belegen, und entfernt sie.
- Freiwillige Unterstützung der Entwicklung.

### Geändert

- Auf Plex, Jellyfin, Navidrome, Last.fm und ListenBrainz meldet sich die App als Lausch Lounge, wie sie im App Store heißt.
- Rückfragen wie „Alle als gehört markieren?“, „Warteschlange leeren?“ und „Verlauf löschen?“ öffnen sich jetzt am Knopf, der sie ausgelöst hat, statt mitten in der Liste.
- Die Leiste unten im Player zeigt nur noch Symbole, damit nichts mehr umbricht; ein laufender Schlaf-Timer zeigt dort seine Restzeit.
- Die Medien-Infos öffnen sich jetzt über das Info-Zeichen neben dem Titel; in der Leiste darunter stehen bei Hörbüchern und Folgen die Lesezeichen.
- Ein Tipp auf einen Eintrag im Verlauf spielt ihn nicht mehr ab, sondern öffnet ihn dort, wo er hingehört: die Folge im Podcast-Tab, das Hörbuch, beim Titel das Album, beim Sender den Radio-Tab. Abspielen geht über langes Drücken.
- Unter „Aktuell“ im Podcast-Tab bleiben angefangene Folgen stehen, bis sie zu Ende gehört sind, auch ältere, die nicht mehr die neueste Folge ihres Podcasts sind.
- Neues App-Icon: ein geschwungenes L in Bordeaux auf hellem Grund.
- Die App heißt jetzt Lausch Lounge, im Store, in Widgets, Kurzbefehlen und Texten; unter dem Symbol auf dem Homescreen steht kurz „Lausch“, damit nichts abgeschnitten wird.
- Die Suche findet Titel auch, wenn die Wörter dort nicht nebeneinander stehen („Bibi weihnachtsmänner“ findet „Bibi Blocksberg und die Weihnachtsmänner“), und Umlaute dürfen als ä, ae oder a getippt werden; das gilt für die Suche und für die Filter in den Tabs Hörbücher und Podcasts.
- Die Warteschlange öffnet sich nur noch aus der Wiedergabe-Ansicht; der eigene Knopf bei Musik ist weg, denn sie gilt für Musik, Podcasts und Hörbücher gemeinsam.
- Hörbücher zeigen beim Öffnen keinen Ladebalken mehr; die gespeicherte Liste steht sofort da, neue Bücher kommen still dazu.
- Die Podcast-Startseite hat drei klare Abschnitte: Weiterhören, Playlist und Aktuell; die Tagesgruppen darunter bleiben beim Scrollen nicht mehr oben kleben.
- Der Umschalter auf der Musikseite scrollt mit wie bei Hörbüchern und Podcasts, statt fest oben zu hängen; Herunterziehen zeigt auch auf der Musik-Startseite eine Suche.
- Geladene Musik, Hörbücher und Podcast-Folgen stehen in gleich aufgebauten Listen mit Cover, Titel und Größe; Wischen nach links entfernt den Download.
- Hörbuch- und Folgenseiten zeigen den Fortschritt nur noch auf dem Cover; der lange Balken unter dem Abspielknopf ist weg, die Restzeit steht im Knopf.
- Das Widget ist neu gestaltet: Hintergrund in der Farbe des Covers, großes Cover, weißer Abspielknopf und ein mitlaufender Fortschrittsbalken.
- Kürzere Beschriftungen in den Einstellungen, damit Auswahl und Wert in eine Zeile passen.
- Bei Alben, Playlists und Künstlern ist „Zufällig“ ein kleiner Symbolknopf; der Abspielen-Knopf nennt bei Alben und Playlists die Gesamtdauer.
- Der Download-Knopf eines Albums oder einer Playlist zeigt nach dem Laden einen Haken, damit er sich vom Knopf zum Herunterladen unterscheidet.
- Downloads warten in einer gemeinsamen Warteschlange über alle Alben hinweg; es laden höchstens drei gleichzeitig, ein fehlgeschlagener Titel wird einmal wiederholt, und die Warteschlange läuft nach einem Neustart weiter.
- Folgenzeilen haben keinen eigenen Abspielen-Knopf mehr; abgespielt wird über die Folge selbst, langes Drücken oder Wischen.
- Unter „Weiterhören“ stehen im Podcast-Tab die neuen Folgen als eigene Playlist mit Cover, Länge und Abspielen-Knopf, darunter gegliedert nach Heute, Gestern, Diese Woche, Diesen Monat und Früher.
- Der Abstand zwischen Überschrift und Umschalter ist in Musik, Hörbüchern und Podcasts gleich.
- Auf den Seiten eines Hörbuchs oder einer Folge steht keine Quelle mehr im Cover.
- Woher ein Album, eine Playlist oder ein Titel kommt (Plex, Audiobookshelf), steht jetzt oben links im Cover statt als Kürzel neben dem Text.
- Alben und Playlists laden sich über einen quadratischen Knopf neben Abspielen und Zufällig, wie bei Hörbüchern; er zeigt den Fortschritt und bietet geladen das Entfernen an.
- Die Knöpfe beim Wischen über eine Zeile zeigen nur noch ihr Symbol und sind dadurch schmal; VoiceOver liest weiter ihren Namen.

### Entfernt

- Spotify ist nicht mehr dabei: Lampion ist eine App für eigene Server, Musik kommt aus der eigenen Bibliothek.
- Lampion braucht keinen Music-Assistant-Server mehr und verbindet sich direkt mit Plex, Audiobookshelf, Podcast-Feeds und Radiosendern; damit entfallen die Lautsprecherwahl des Servers, Lautsprechergruppen, Favoriten und Radio aus einem Titel.
- Der Claude-Assistent ist vorerst ausgebaut, bis er mit den neuen Quellen umgehen kann.

### Behoben

- Claude mischt in eine Musik-Playlist keine Podcasts mehr, wenn sie nicht verlangt sind, und wählt einzelne passende Titel, statt ganze Alben einzureihen.
- Ein Hörbuch setzte nach einem Neustart der App manchmal mehrere Kapitel zu früh fort, wenn der Server noch nicht geantwortet hatte; die zuletzt gehörte Stelle bleibt jetzt auf dem Gerät gespeichert.
- Das Fenster zum Ändern des Eltern-Codes schloss sich auf dem iPhone sofort wieder.
- Transkripte zeigen keine nummerierten Platzhalter wie „Speaker 0“ mehr, weder als Überschrift noch vor dem Text; echte Namen bleiben stehen.
- Transkripte liefen in Folgen mit eingespielter Werbung, etwa bei der Lage der Nation, hinter dem Gesprochenen her, nach jeder Werbepause etwas mehr. Sie folgen jetzt der Fassung, die tatsächlich läuft.
- Eine als gehört markierte Folge, die noch pausiert im Player lag, kam beim nächsten Start halb gehört zurück. Jetzt verlässt sie den Player, und auch eine laufende Folge macht die Markierung nicht mehr rückgängig.
- Die App stürzte manchmal kurz nach dem Wechsel des Profils ab, wenn noch neue Folgen des vorigen Profils geladen werden sollten.
- Transkripte mancher Podcasts, etwa von Podigee, erschienen leer; sie werden jetzt gelesen und laufen mit.
- Gehört-Markierungen von Podcastfolgen konnten beim Start der App verloren gehen, etwa wenn die Wiedergabe schon lief, bevor die gespeicherten Stände gelesen waren. Jetzt werden frühe Änderungen dazugelegt statt die Markierungen zu ersetzen, und eine unlesbare Datei wird aufbewahrt statt überschrieben.
- Automatische Downloads luden ältere Folgen nach, sobald die neueste als gehört markiert war; jetzt kommen nur die neuesten Folgen einer Sendung, gehörte werden nicht durch ältere ersetzt.
- Im Podcast-Tab blieb „Weiterhören“ leer, obwohl Folgen angefangen waren; die Cover stehen jetzt wieder oben, und langes Drücken auf ein Cover öffnet wieder das Menü der Folge.
- Hält das System die Wiedergabe an, etwa bei einem Anruf, Siri oder wenn AirPods beim Sprechen pausieren, geht sie danach von selbst weiter, sofern iOS das erlaubt.
- Ein Server, der gerade nicht erreichbar ist, verschwindet nicht mehr aus der App und den Einstellungen. Dort steht bei jedem Server, ob er antwortet; ist er nicht erreichbar, steht das mit dem Grund da, und „Erneut versuchen“ prüft neu und lädt die Bibliothek nach.
- Langes Drücken auf eine Folge unter „Weiterhören“ im Podcast-Tab hebt nur diese eine Folge hervor statt aller Karten der Reihe; das Menü wirkte schon vorher nur auf sie.
- Unter iOS 17 sprang die Wiedergabe wenige Sekunden nach dem Wechsel auf einen HomePod zurück aufs iPad; die App übergibt den Ton dort jetzt so an AirPlay wie gewöhnliche Apps.
- Unter iOS 17 fehlte das AirPlay-Symbol oben und im Player; es ist wieder da.
- Die Abfragen für Face ID und das lokale Netzwerk erscheinen auf Deutsch und nennen alle Server, nicht nur Plex und Audiobookshelf.
- Kapitelbilder erscheinen auch bei Podcasts mit eingefügter Werbung, etwa der Lage der Nation, und die Kapitel springen dort an die richtige Stelle statt bis zu vier Minuten zu früh, gestreamt wie heruntergeladen, auch wenn der Podcast jedes Mal andere Werbung einfügt.
- Im Player schneidet der Blätterbereich den Schatten des Covers nicht mehr ab; die Seitenpunkte stehen klein unter dem Cover.
- Kapitelbilder aus der Audiodatei laden schneller und werden erneut versucht, wenn der erste Versuch am Netz scheitert.
- In den Kachelansichten steht der Autor bei einzeiligen Titeln direkt unter dem Titel statt mit einer Leerzeile Abstand; die Cover einer Reihe bleiben gleich groß.
- Kapitelbilder von Podcasts erscheinen jetzt auch, wenn der Feed die Kapitel nur mit Titeln nennt und die Bilder in der Audiodatei stecken, etwa bei der Lage der Nation: Im Player ersetzt das Bild des Kapitels das Cover, in der Kapitelliste steht es neben dem Titel.
- Der Filter in den Listen Alben, Künstler und Wiedergabelisten sucht auch beim Server und findet so Einträge, die beim Scrollen noch nicht geladen waren.
- Hörbücher aus mehreren Dateien laden die nächste Datei schon während der laufenden; der Übergang zum nächsten Kapitel stockt nicht mehr.
- Der Lautsprecher-Knopf in der Wiedergabe öffnet die Auswahl wieder zuverlässig, auch mit einem Tipp auf die Beschriftung.
- Ein Album-Cover zeigt „ganz geladen“ nur noch, wenn wirklich alle Titel auf dem iPhone sind.
- Geladene Musik, Folgen und Hörbücher bleiben nach einem Neustart oder Update erhalten und werden nicht noch einmal heruntergeladen.
- Die Überschrift „Musik“ ist wieder zu sehen und verschwindet nicht mehr hinter der Leiste mit dem Umschalter.
- Der Abspielen-Knopf unter „Geladen“ und bei den neuen Folgen zeigt wieder sein Symbol.
- Cover in Regalen und Rastern sind gleich groß und stehen auf einer Linie, auch wenn ein Titel nur eine Zeile hat; Hörbücher zeigen Fortschritt und Haken nur noch einmal.
- Nach dem Wechsel auf AirPlay lief der Ton weiter, die App zeigte aber Pause an.
- Über der Tableiste stand eine leere Player-Leiste, auch wenn nichts lief; sie erscheint jetzt nur noch, wenn etwas spielt.
- Cover in anderen Formaten als quadratisch machten Kacheln unterschiedlich hoch; jetzt sind alle Cover gleich groß und quadratisch, auch Weiterhören hat dieselbe Größe wie die übrigen Reihen.
- Auf dem Abspielen-Knopf brach das Wort um, wenn die Dauer danebenstand; die Zeit steht jetzt klein darunter.
- Über AirPlay auf einem Apple TV ließ sich die Lautstärke vom iPhone aus nicht steuern.
- Das AirPlay-Symbol war kleiner als die Symbole daneben.
- Ein zu Ende gehörtes Buch oder eine Folge konnte beim Weiterspielen des nächsten Stücks wieder als nicht beendet gelten.
- Nach dem Wechsel der Hauptfarbe blieben Auswahlmenüs und einzelne Knöpfe in der alten Farbe.
- „Als beendet markieren“ und „Als nicht beendet markieren“ stehen jetzt auf Deutsch da.
- Die App hing beim Öffnen, vor allem im Musik-Tab, und wurde vom System beendet, sobald viele Podcast-Folgen abonniert waren; das Sortieren der Folgen nach Datum dauert jetzt einen Bruchteil einer Sekunde.
- Die Musik lädt nach dem Öffnen nicht mehr alles neu: Startseite und Listen erscheinen sofort wie zuletzt gesehen und werden im Hintergrund abgeglichen.

- Cover von fremden Adressen laden ohne Anmeldedaten; die gehen nur noch an den eigenen Server.
- Folgen, die schon gehört sind, verschwinden aus „Neu“.
- Lädt das Cover einer Folge nicht, erscheint das Cover des Podcasts.
- Der Abspielknopf bei Folgen und Hörbüchern zeigt wieder sein Symbol, und die Dauer einer neuen Folge steht nicht mehr doppelt da.
- „Zuletzt hinzugefügt“ bei Hörbüchern zeigt die neuesten Bücher statt der ersten im Alphabet; dasselbe gilt für die Sortierung nach neu und alt.
- Geladene Folgen, Titel und Hörbücher zeigen ihre echte Größe statt 0 kB; schon geladene werden beim nächsten Start nachgemessen.
- Radio spielt nach einer Pause wieder live weiter, statt den alten Rest aus dem Puffer nachzuholen.
- Hörbücher, die aus mehreren Dateien bestehen, spielen durchgehend, lassen sich über Dateigrenzen hinweg spulen und als Ganzes aufs iPhone laden.

### Sonstiges

- Die Speicher-Seite sagt jetzt, dass Downloads nicht ins iCloud-Backup gehen.
- Das Wiedergabe-Protokoll vermerkt bei Podcastfolgen, woher die Kapitel kamen und wie viele Bilder gefunden wurden.
- CarPlay: Musik, Hörbücher, Podcasts und Radio wie auf dem iPhone, mit zuletzt Gespieltem, Neuem, Playlists, Weiterhören, nächster Folge einer Serie und den eigenen Podcasts. Alben, Playlists und Podcasts lassen sich öffnen, Hörbücher und Folgen zeigen, wie weit sie gehört sind. Die Listen folgen dem iPhone, und „Jetzt läuft“ hat einen Knopf fürs Tempo.
