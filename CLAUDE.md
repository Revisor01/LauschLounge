# Hinweise für Coding-Agenten

Projektanweisungen, Übergaben, Planung und Betriebswissen zu diesem Repository
liegen nicht hier, sondern in der Werkstatt des Autors: im privaten Repository
`Revisor01/werkstatt`, Ordner `lauschlounge/` (GitHub-Name in Kleinbuchstaben). Vor
der Arbeit dort `CLAUDE.md` und `HANDOFF.md` lesen, am Ende `HANDOFF.md`
fortschreiben. Notizen, Übergaben, Pläne und Audits kommen dorthin, nie in
dieses Repository.

## Grundsätze

- Änderungen nur über einen Pull Request auf `main`: ein Arbeitsbranch je
  Sitzung, einzelne Commits, am Ende ein Squash-Merge.
- Commits auf Deutsch nach
  [Conventional Commits](https://www.conventionalcommits.org/de/), Betreff im
  Präsens, höchstens 72 Zeichen, Prüfvermerk im Text („Geprüft: …“ oder
  „Ungetestet: …“).
- Jede Änderung, die Nutzer:innen bemerken, kommt im selben PR in
  `CHANGELOG.md` unter `[Unreleased]`
  ([Keep a Changelog](https://keepachangelog.com/de/1.1.0/)).
- Neues Verhalten bekommt einen Test, eine Fehlerbehebung zuerst den Test, der
  den Fehler zeigt.
- Keine neuen Abhängigkeiten ohne Rücksprache.
- Das Repository wird so geführt, als könnte es morgen öffentlich werden:
  keine Zugangsdaten, Hostnamen eigener Server, lokalen Pfade, Testkonten oder
  Arbeitsnotizen, auch nicht in Commit-Nachrichten, PR-Texten oder
  Kommentaren. Ein Pre-Commit-Hook prüft auf Zugangsdaten; er wird nicht
  umgangen.
- Dokumentation, Commits und Kommentare auf Deutsch.
- Das Xcode-Projekt entsteht aus `project.yml` (`xcodegen generate`); wer
  Ziele oder Einstellungen ändert, ändert `project.yml` und erzeugt neu.
- Die Logik liegt in `LauschLoungeKit` und wird dort mit `swift test` geprüft; die
  Oberfläche spricht nur über `MAClient` mit dem Server.

## Kommentare

> **Kommentare.** Ein Kommentar ist eine Zeile und sagt, warum etwas so ist.
> Nicht, was der Code tut, nicht, wie es dazu kam, keine Merksätze, keine
> Erklärprosa. So reicht es: „Deploy-Skript statt Portainer-Webhook: auf dem
> Zielserver läuft kein Portainer.“ Zwei Zeilen nur, wenn sonst ein Fehler
> droht; Vorgeschichte gehört in die Commit-Nachricht. Ein Dateikopf nennt in
> einer Zeile, was die Datei ist, dazu höchstens der Aufruf. Der Quelltext ist
> zum Veröffentlichen geschrieben: keine Hostnamen, IPs, Server- oder
> Proxy-Aufbau, Stack- oder Registry-IDs, Auftragsnummern, Befundkennungen,
> Agenten, Namen außer dem Autor, keine wörtlichen Zitate von Entscheidungen,
> kein Verweis auf die Werkstatt. Kein `TODO` ohne Issue-Nummer, kein
> auskommentierter Code. Wer einen Kommentar anfasst, kürzt ihn auf diese
> Regel. Gegenprobe vor jedem Merge: der Prüf-Scan des Repos meldet „Prüfung
> ohne Treffer"; wo es einen Quelltext-Export gibt, ist das `node
> scripts/quelltext-export/export.mjs HEAD`, sonst gitleaks mit der
> Konfiguration der Werkstatt.
