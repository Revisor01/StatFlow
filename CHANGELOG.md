# Changelog

Alle nennenswerten Änderungen an diesem Projekt werden in dieser Datei dokumentiert.

Das Format basiert auf [Keep a Changelog 1.1.0](https://keepachangelog.com/de/1.1.0/),
und dieses Projekt folgt [Semantic Versioning 2.0.0](https://semver.org/lang/de/).

Die App hieß in ihrer Entwicklungsgeschichte zunächst *InsightFlow*, dann *PrivacyFlow*
und trägt seit März 2026 den Namen **StatFlow** — im App Store als *StatsFlow*, da der
kürzere Name dort bereits vergeben war. Der Xcode-Zielname `InsightFlow` ist aus dieser
Historie erhalten geblieben.

Die Versionen 1.0 bis 1.0.6 sind die im App Store ausgelieferten Releases. Die Versionen
0.1.0 bis 1.3.0 stammen aus der Vorgeschichte als InsightFlow bzw. PrivacyFlow, vor der
ersten Store-Veröffentlichung.

## [2.4.0] – 2026-12-16

### Hinzugefügt

- Auswertungen (Funnels, Ziele, UTM, Attribution) haben eine eigene Zeitraumwahl samt eigenem Zeitraum.
- In den Einstellungen führt „Rezension schreiben“ direkt zur Bewertungsseite von StatsFlow im App Store.
- Funnels zeigen ab Umami 3.5.1 die Konversion im Zeitverlauf, die Zeit zwischen den Schritten und eine Aufschlüsselung nach Gerät, Browser, System oder Land.
- Ein Schalter „Strenge Reihenfolge“ zählt einen Funnel so, dass jeder Schritt unmittelbar folgen muss; er steht zu Beginn so, wie der Funnel in Umami gespeichert ist.
- Über jedem Funnel steht eine Zusammenfassung der Konversion.
- Ziele lassen sich antippen und zeigen ab Umami 3.5.1 eine Zusammenfassung mit Zeit bis zum Ziel, den Verlauf und eine Aufschlüsselung.
- Bei Ereigniseigenschaften steht die Gesamtsumme; liefert Umami nicht alle Werte, erscheint der Rest als „Sonstige“.

### Geändert

- Der Zeitraum gilt überall gleich: Was im Dashboard gewählt ist, gilt auch in der Website, in den Auswertungen, bei Ereignissen, Sitzungen und Seiten, und ein Wechsel dort gilt zurück im Dashboard.
- Statt der einmaligen Erinnerung bittet StatsFlow jetzt bei jeder fünften Öffnung abwechselnd um Unterstützung oder um eine Bewertung, nur in der Website-Übersicht und nie mitten in einer Website, einem Formular oder der Anmeldung; wer schon unterstützt hat, wird nur noch um eine Bewertung gebeten.
- Unterstützung und Rezension stehen jetzt ganz oben in den Einstellungen.

### Behoben

- Beim Wechsel des Zeitraums zeigten Dashboard und Website bis zum Ende des Ladens die Zahlen des vorigen Zeitraums und einen zu einem Block gestapelten Graphen; jetzt erscheinen sofort die Werte des neuen Zeitraums oder ein leerer Platz, bis sie da sind.
- Der Zeitraumwechsel im Dashboard geht schneller, weil die übrigen Zeiträume samt Graphen schon vorab geladen werden.
- Im Modus „Alle Konten“ lud ein Zeitraumwechsel nur die Websites des aktiven Kontos neu.
- Zwei verschiedene eigene Zeiträume zeigten zeitweise dieselben zwischengespeicherten Zahlen.
- Bei den Ladezeiten erscheinen Tage und Seiten ohne Messung nicht mehr als 0 ms: Im Verlauf bleibt eine Lücke, in der Seitenliste steht „Keine Messung“ am Ende.

## [2.3.0] – 2026-11-17

### Hinzugefügt

- Verlangt ein Umami-Server die Bestätigung in zwei Schritten, die für das Konto noch nicht eingerichtet ist, erklärt die Anmeldung jetzt, dass sie zuerst in der Umami-Weboberfläche eingerichtet werden muss, statt leere Ansichten zu zeigen.
- Meldet ein Umami-Server beim Anmelden, dass noch das Standardpasswort gesetzt ist, weist ein schließbarer Hinweis im Dashboard darauf hin, es in der Umami-Weboberfläche zu ändern.
- Lässt sich eine gewählte Cohort nicht mehr auswerten, weil sie eine von Umami abgeschaffte Aktion nutzt, erklärt die Website-Ansicht das und bietet an, ohne Cohort weiterzuarbeiten, statt leere Kacheln zu zeigen.

### Geändert

- Fehlermeldungen bei Anmeldung und Serverfehlern erscheinen jetzt auch auf Englisch, wenn das Gerät nicht auf Deutsch eingestellt ist.
- Die deutschen Fehlermeldungen sprechen jetzt wie der Rest der App mit Du an.
- Neue Lizenz: GNU AGPL v3.0 statt GPL-3.0: Die Pflicht, Änderungen offenzulegen, gilt jetzt auch für den Betrieb als Webdienst.

### Sonstiges

- Der Build läuft ohne Compiler-Warnungen; das Lesen von Zahlenwerten aus Umami-Antworten ist jetzt durch Tests abgesichert.
- Release-Builds entstehen jetzt in Xcode Cloud; der Release-Knopf auf GitHub startet sie und wartet darauf.
- README, Vorlagen für Issues und Pull Requests sowie die Hinweise zu Sicherheit und Mitmachen gibt es jetzt auch auf Englisch.
- Die einzige Abhängigkeit des Repos, `actions/checkout` im Release-Workflow, wurde
  von v4 auf v7.0.1 gehoben und auf den Commit gepinnt. Die App selbst hat keine
  Paketabhängigkeiten.
- Die Kompatibilitätsübersicht nennt den Stand von Oktober 2026: Umami 3.4.1 ist ein
  reiner Sicherheits-Hotfix ohne API-Änderung, Plausible CE 3.2.1 bleibt die aktuelle
  Fassung.
- Die englischen Hinweise für Beiträge sind jetzt so vollständig wie die deutschen.

## [2.2.0] – 2026-09-18

### Hinzugefügt

- **Anmeldung mit API-Schlüssel bei eigenen Instanzen**: Statt Benutzername und Passwort
  lässt sich jetzt auch ein API-Schlüssel eintragen. Er umgeht die Bestätigung in zwei
  Schritten und läuft nicht ab — praktisch, wenn die Sitzung sonst regelmäßig abgemeldet
  wird. Angelegt wird er in Umami unter Einstellungen → API-Schlüssel; die Funktion setzt
  Umami 3.4 voraus. Benutzername und Passwort funktionieren unverändert weiter.
- **Vermerke**: Notizen zum Verlauf einer Website — „Newsletter verschickt", „Beitrag im
  Gemeindebrief", „Relaunch". Sie erscheinen als Markierung im Diagramm der Website: eine
  senkrechte Linie mit Lesezeichen an der betreffenden Stelle. Tippt man den Punkt an,
  steht die Notiz neben dem Wert, und ein Knopf legt für genau diesen Zeitpunkt einen
  neuen Vermerk an — in der Tagesansicht für den Tag, in der Stundenansicht auf die
  Uhrzeit genau. Verwalten lassen sie sich zusätzlich in einer eigenen Liste unter den
  Auswertungen: anlegen, bearbeiten, löschen. Wahlweise für einen ganzen Tag oder auf die
  Uhrzeit genau. Die Funktion setzt Umami 3.4 voraus; auf
  älteren Servern erscheint statt der Liste ein Hinweis. Zum Anlegen und Ändern werden
  Bearbeitungsrechte an der Website benötigt — mit reinem Leserecht bleiben die Vermerke
  sichtbar, aber unveränderlich.

### Geändert

- **Umami 3.4**: Auf Servern ab Umami 3.4 nutzt die App die neuen Auswertungs-Adressen
  für Ziele, Trichter, Wiederkehr, Pfade, Zuordnung und Ladezeiten. Welche Adressen ein
  Server versteht, erkennt die App selbst; auf älteren Umami-Versionen fragt sie
  unverändert wie bisher. Die angezeigten Zahlen bleiben in beiden Fällen dieselben —
  geprüft gegen Umami 3.4.0 und 3.3.0.
- Bei der Wiederkehr-Auswertung richten sich die Tagesgrenzen auf Servern ab Umami 3.4
  nach der Zeitzone des Geräts statt nach UTC. Dadurch können die Werte geringfügig von
  früheren abweichen; sie passen jetzt zu den übrigen Auswertungen.

### Behoben

- Beim Verlassen der Website-Ansicht während des Ladens blieb der Ladekreis stehen und war
  beim nächsten Öffnen sofort wieder zu sehen, bis ein Ladevorgang vollständig durchlief.
- Beim Anmelden an Umami Cloud blieb der Knopf grau, obwohl der API-Schlüssel eingetragen
  war — die Eingabeprüfung verlangte dort weiterhin einen Benutzernamen.

### Sonstiges

- Die Auslieferung signiert jetzt mit festen Profilen statt bei jedem Lauf neue
  Zertifikate anzulegen. Das Kontingent lief sonst nach wenigen Releases voll und
  blockierte weitere Veröffentlichungen.

## [2.1.0] – 2026-09-18

### Hinzugefügt

- **Umami Cloud**: Konten bei Umami Cloud lassen sich jetzt verbinden. Dafür wird der
  API-Schlüssel aus den Umami-Einstellungen eingetragen; eine Anmeldung mit Benutzername
  und Passwort bietet Umami Cloud nicht an. Selbst gehostete Instanzen melden sich
  unverändert mit Benutzername und Passwort an.

### Behoben

- Beim Verbinden eines Umami-Cloud-Kontos fragte die App nach Benutzername und Passwort
  und meldete danach nur „Anmeldung fehlgeschlagen". Sie fragt jetzt nach dem
  API-Schlüssel und sagt, wo er zu finden ist.
- Wird die Adresse von Umami Cloud von Hand eingetragen, erklärt die Meldung jetzt den
  Grund, statt einen Anmeldefehler anzuzeigen.
- Beim Wechsel zwischen mehreren Konten konnten die Zugangsdaten des zuvor geöffneten
  Kontos bestehen bleiben. Verläufe, Orte, Ziele und alle übrigen Auswertungen blieben
  dann gleichzeitig leer, ohne dass die App zur Anmeldung zurückkehrte. Die Zugangsdaten
  werden jetzt bei jedem Kontowechsel vollständig ersetzt. Wer betroffen war, braucht das
  Konto nicht mehr neu einzurichten.
- Dasselbe konnte ohne eigenes Zutun passieren, wenn im Hintergrund die täglichen
  Zusammenfassungen für mehrere Konten erstellt wurden. Danach gilt wieder das Konto,
  das in der App ausgewählt ist.

## [2.0.0] – 2026-08-16

### Hinzugefügt

- **Teams**: Websites aus Umami-Teams erscheinen jetzt in der Übersicht — bisher zeigte
  die App nur die eigenen. Sie sind mit dem Teamnamen gekennzeichnet und lassen sich
  wie eigene Websites auswerten. Auch im Widget stehen sie zur Auswahl. Es genügt eine
  Mitgliedschaft im Team; die Rolle „nur lesen" reicht aus.
- **Ladezeiten (Web Vitals)**: Neue Auswertung zeigt, wie schnell die eigenen Seiten laden —
  mit farblicher Bewertung nach den offiziellen Schwellenwerten und den langsamsten Seiten.
- **Besuchszeiten**: Wochen-Übersicht, die auf einen Blick zeigt, an welchen Tagen und zu
  welchen Uhrzeiten die Website besucht wird.
- **Umsatz**: Auswertung der Umsatzdaten inklusive Umsatz je Nutzer und Vergleich zur
  Vorperiode; Währung wählbar.
- **Segmente und Cohorts**: In der Website-Ansicht lassen sich gespeicherte Segmente auswählen
  und Auswertungen darauf einschränken.
- **Erweiterte Filter**: Mehrere Filterwerte gleichzeitig, Und-/Oder-Verknüpfung sowie die
  Möglichkeit, Absprünge auszuschließen.
- **Scrolltiefe und Verweildauer** bei Plausible: neue Kennzahlen dazu, wie weit Besucher
  auf einer Seite scrollen und wie lange sie bleiben.
- **Verhaltensfilter** bei Plausible: Auswertungen lassen sich auf Besucher einschränken, die
  ein bestimmtes Ziel erreicht (oder nicht erreicht) haben.

- **Akquisekanäle** bei Plausible: neue Aufschlüsselung, woher Besucher kommen
  (Direkt, Suche, Soziale Netzwerke, Verweise).
- **Conversion-Raten** bei Plausible-Zielen sowie Anteilswerte in Aufschlüsselungen.
- **Ereignis-Kennzahlen und -Verlauf** bei Umami, dazu Werteliste für Filtervorschläge
  und der Zeitraum, für den überhaupt Daten vorliegen.
- **Anmeldung mit Bestätigung in zwei Schritten** bei Umami: Ist für das Konto ein zweiter
  Faktor eingerichtet, fragt die App nach dem Code aus der Authenticator-App. Alternativ
  lässt sich ein Backup-Code verwenden. Das gilt beim ersten Anmelden ebenso wie beim
  Hinzufügen weiterer Konten.

Die neuen Auswertungen setzen Umami ab Version 3 voraus und sind bei Plausible-Konten
entsprechend nicht sichtbar.

Abgeglichen wurde gegen **Umami 3.3.0** und **Plausible Community Edition 3.2.1**;
alle Abfragen sind gegen laufende Instanzen dieser Versionen geprüft.

### Geändert

- Das Dashboard lädt die Verlaufskurven aller Websites jetzt gebündelt statt einzeln.
  Bei vielen Websites baut sich die Übersicht dadurch spürbar schneller auf. Setzt
  Umami 3.3 voraus; auf älteren Servern lädt die App wie bisher.
- Das gebündelte Laden gilt jetzt auch für „Heute" und „Gestern", sofern der Server
  die stündliche Auflösung liefert. Tut er das nicht, lädt die App die Kurven wie
  bisher einzeln — die angezeigten Werte bleiben in beiden Fällen dieselben.

### Behoben

- Bei Umami wurden nur die ersten zwanzig Websites angezeigt. Wer mehr hat, sah den Rest
  weder in der Übersicht noch in der Widget-Auswahl.
- Das Widget stand nur auf sehr neuen iOS-Versionen zur Verfügung, obwohl die App selbst
  ab iOS 18 läuft. Es lässt sich jetzt auf allen von der App unterstützten Geräten
  einrichten.
- Filter mit „enthält nicht" wurden von Plausible abgelehnt, weil die App eine ungültige
  Schreibweise verwendet hat.
- Bei Plausible blieben Listen mit begrenzter Länge leer — darunter die Top-Seiten und
  Länder in der Echtzeit-Ansicht —, weil die Anfrage in einer Form gestellt wurde, die
  aktuelle Plausible-Versionen zurückweisen.
- Die Report-Übersicht zeigte bei Plausible-Konten Auswertungen an, die es dort nicht
  gibt; sie erscheinen jetzt mit einem Hinweis statt mit Fehlern.
- Kacheln in der Report-Übersicht waren unterschiedlich hoch.
- Die Diagramme im Dashboard und in der Website-Ansicht zeigten bei Umami unabhängig
  vom gewählten Zeitraum eine flache Linie mit einem Anstieg am Ende, weil das
  Datumsformat der Messwerte nicht gelesen werden konnte und alle Punkte auf den
  aktuellen Zeitpunkt fielen.
- Für „Heute" und „Gestern" saßen die Stundenwerte um den Zeitzonen-Abstand versetzt
  im Diagramm, einzelne Randstunden fehlten ganz. App und Widget zeigen jetzt
  dieselbe Kurve.
- Abmelden entfernte die Konten nicht wirklich: Nach einem Neustart waren alle
  wieder da, und die App sprang zwischenzeitlich auf ein Konto eines anderen
  Anbieters. Der Knopf heißt jetzt „Von allen Konten abmelden" und tut das auch.
- Widgets zeigten bei Umami dauerhaft null aktive Besucher an.
- Widgets und App konnten für denselben Zeitraum unterschiedliche Zahlen anzeigen, weil die
  Zeitzone des Geräts nicht überall berücksichtigt wurde.
- Funktionen, die es auf selbst gehosteten Plausible-Servern nicht gibt (Websites anlegen,
  Ziele verwalten, Share-Links), melden das jetzt verständlich statt mit einem Serverfehler.

### Sonstiges

- Das README zeigt Screenshots, und die Dokumentation nennt die unterstützten Versionen von
  Umami und Plausible samt bekannter Einschränkungen.

## [1.0.6] – 2026-07-21

Bugfix-Release auf Basis von Nutzerrückmeldungen (Build 7).

### Behoben

- Löschen einer Umami-Website erfordert jetzt die Eingabe des Website-Namens als Bestätigung.
- Report-Attribution zeigt alle Quellen an und dedupliziert UTM-Parameter korrekt.
- Ausgewählter Zeitraum bleibt beim erneuten Öffnen einer Ansicht erhalten.
- Texte der Zusammenfassungs-Benachrichtigungen werden lokalisiert statt fest auf Deutsch ausgegeben.
- Leere Event-Properties auf dem Umami-Detailscreen behoben.

## [1.0.5] – 2026-06-10

Build 5 und 6.

### Hinzugefügt

- Detail-Diagramm lädt cache-first mit Lade-Skeleton statt leerer Ansicht.

### Behoben

- Absturz (`EXC_BREAKPOINT`) durch Nebenläufigkeitsfehler im täglichen Background-Task behoben.
- Alle Benachrichtigungen werden beim Wechsel in den Vordergrund neu geplant.

## [1.0.4] – 2026-06-08

Build 4.

### Behoben

- Umami-API-Filter werden vor der Hintergrundaktualisierung zurückgesetzt — Push-Benachrichtigungen
  zeigten dadurch teilweise Nullwerte an.

## [1.0.3] – 2026-05-23

Build 3.

### Hinzugefügt

- Dashboard aktualisiert nach dem Prinzip *stale-while-revalidate* beim Tab-Wechsel.
- Detailansicht aktualisiert Tagesstatistiken periodisch im Hintergrund, solange sie geöffnet ist.

### Behoben

- Eingefrorener Statistik-Tab beim Neuladen: Account-Kontext der Detailansicht korrigiert,
  Dashboard lädt nur noch einmalig.

## [1.0.2] – 2026-05-21

Build 2.

### Behoben

- Stunden-Balken der Tagesansicht verloren durch UTC-Verschiebung einzelne Datenpunkte.
- Benachrichtigungstexte werden über den Background-Task-Handler aktualisiert.

## [1.0.1] – 2026-04-24

### Hinzugefügt

- Filter für Umami: Quelle, Browser, Betriebssystem, Gerät, Land und Seite.

### Geändert

- iPad-Unterstützung entfernt — die App erscheint als reine iPhone-App.
- Onboarding zeigt eine Feature-Übersicht statt eines Anbietervergleichs.
- App im Store zu *StatsFlow* umbenannt.

### Behoben

- Umami-Login sendet Benutzername und E-Mail gemeinsam.
- Filter-Sheet zeigt einen Ladeindikator statt einer leeren Vollbildansicht.
- Darstellung der Filter-Chips und des Logout-Buttons korrigiert.

## [1.0] – 2026-04-04

Erstes App-Store-Release (Build 1).

Native iOS-App für Umami und Plausible Analytics mit Multi-Account-Unterstützung,
Echtzeit-Dashboard, Detailanalysen, Periodenvergleich, Events und Reports,
Home-Screen-Widgets, Push-Benachrichtigungen, Offline-Modus, Dark Mode sowie
deutscher und englischer Lokalisierung.

Der Entwicklung ging eine umfangreiche Überarbeitung voraus: Security-Hardening
(Zugangsdaten pro Account isoliert in der iOS-Keychain), Aufbau der Unit-Test-Suite,
vollständige Umami- und Plausible-API-Abdeckung sowie die Umbenennung von PrivacyFlow
zu StatFlow.

## [1.3.0] – 2026-01-10

Als *PrivacyFlow* veröffentlicht.

### Hinzugefügt

- Verbesserungen an den Dashboard-Einstellungen.

## [1.2.0] – 2026-01-10

### Hinzugefügt

- Anpassungsmodus für das Dashboard.

## [1.0.0] – 2026-01-09

### Geändert

- App umbenannt zu *PrivacyFlow*.

### Hinzugefügt

- Umsortieren der Websites auf dem Dashboard.

## [0.1.0] – 2025-12-18

Erste Fassung als *InsightFlow*.

### Hinzugefügt

- Native iOS-App für Umami-Analytics mit Dashboard, Detailansichten und Diagrammen.
- Offline-Caching und verbesserte Diagrammskalierung.
- Datenschutzerklärung im README.

[Unreleased]: https://github.com/Revisor01/StatFlow/compare/2.3.0...HEAD
[2.4.0]: https://github.com/Revisor01/StatFlow/compare/2.3.0...2.4.0
[2.3.0]: https://github.com/Revisor01/StatFlow/compare/v2.2.0...2.3.0
[2.2.0]: https://github.com/Revisor01/StatFlow/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/Revisor01/StatFlow/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/Revisor01/StatFlow/compare/v1.0.6...v2.0.0
[1.0.6]: https://github.com/Revisor01/StatFlow/compare/v1.0.5...v1.0.6
[1.0.5]: https://github.com/Revisor01/StatFlow/compare/v1.0.4...v1.0.5
[1.0.4]: https://github.com/Revisor01/StatFlow/compare/v1.0.3...v1.0.4
[1.0.3]: https://github.com/Revisor01/StatFlow/compare/v1.0.2...v1.0.3
[1.0.2]: https://github.com/Revisor01/StatFlow/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/Revisor01/StatFlow/compare/v1.0...v1.0.1
[1.0]: https://github.com/Revisor01/StatFlow/compare/v1.3.0...v1.0
[1.3.0]: https://github.com/Revisor01/StatFlow/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/Revisor01/StatFlow/compare/v1.0.0...v1.2.0
[1.0.0]: https://github.com/Revisor01/StatFlow/commit/4a74e96
[0.1.0]: https://github.com/Revisor01/StatFlow/commit/49bcf4c
