# Nachttest: läuft der Sync, und kommen Änderungen in beide Richtungen an?

Zwei Prüfungen laufen parallel über Nacht, beide Geräte im Büro, 10.0.0.x-Kabel steckt:

- **`check-sync.sh`** auf jedem NAS wertet das Sync-Log aus (jeder Lauf schreibt jetzt eine Zeile `end rc=...`), prüft Cron, Lock und Owner und vergleicht beide Shares per rsync-Trockenlauf. Am Ende steht `ERGEBNIS ...: OK` oder `FEHLER`.
- **`synctest.sh`** auf dem TS-216 prüft Testdateien, die ein AD-User per SMB auf nas-trm-u301 und `marketing` auf dem TS-216 anlegen, ändern und löschen. Verglichen werden Prüfsumme, AD-Besitzer und Gruppenrechte auf u301 und die Kopie in `.sync-recycle`.

## Heute Abend

### 1. Update einspielen (beide NAS)

Wie gehabt als admin per ssh, den ganzen Block einfügen:

- nas-trm-u301: `ssh admin@192.168.16.221`, dann `paste-u301.txt` einfügen.
- TS-216: `ssh admin@192.168.16.188`, dann `paste-ts216.txt` einfügen.

Neu sind die Zeile `end rc=...` im Log, `check-sync.sh` und auf dem TS-216 zusätzlich `synctest.sh`. Der Cron auf nas-trm-u301 läuft jetzt um :15 (00:15, 08:15, 16:15), damit er nicht zur selben Minute startet wie der TS-216 (:00/:30). Ein laufender Sync wird nicht gestört.

Am Ende werden wieder die zwei Key-Zeilen gezeigt. Die Keys sind schon eingetragen, da ist nichts zu tun. Auf nas-trm-u301 läuft vorher noch die Owner-Korrektur über die ganze Share, das kann ein paar Minuten dauern.

### 2. Kurz testen, ob die Prüfung läuft

Auf dem TS-216:

```sh
/share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo $?
/share/CACHEDEV1_DATA/scripts/check-sync.sh 1
```

Das muss `0` und am Ende `ERGEBNIS TS-216: OK` zeigen.

### 3. Testdateien, Schritt 1

Im Explorer bei ausgeblendeten Endungen nur den Namen ohne `.txt` eingeben. In jede Datei kurz irgendeinen Text schreiben.

**Als AD-User** (mit R/W auf Data-ContentMA) auf `\\nas-trm-u301\Data-ContentMA` (bzw. über den DFS-Pfad), dort den Ordner `_synctest` anlegen und darin:

- `von-u301.txt`
- `u301-aendern.txt`
- `u301-loeschen.txt`

**Als `marketing`** auf `\\192.168.16.188\Public`, Ordner `_synctest` anlegen und darin:

- `von-u302.txt`
- `u302-aendern.txt`
- `u302-loeschen.txt`

Dann auf dem TS-216 einen Lauf starten und Schritt 1 prüfen:

```sh
/share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo $?
/share/CACHEDEV1_DATA/scripts/synctest.sh 1
```

Alle sechs Zeilen müssen `OK` sein und am Ende `ERGEBNIS synctest 1: OK` stehen. Steht bei Dateien „fehlt auf ...“, lief gerade ein Cron-Lauf parallel; dann eine Minute warten und beide Befehle wiederholen. Das Skript merkt sich dann den Stand. Es reicht nicht, nur auf den Cron zu warten: Gelöschte Dateien erkennt der Sync nur, wenn sie vorher in einem Lauf auf beiden Seiten waren.

### 4. Testdateien, Schritt 2

**Als AD-User** auf nas-trm-u301 in `_synctest`:

- `u301-aendern.txt` öffnen, eine Zeile dazuschreiben, speichern
- `von-u302.txt` (kommt vom TS-216) öffnen, eine Zeile dazuschreiben, speichern. Das zeigt, dass der AD-User Dateien vom TS-216 schreiben kann.
- `u301-loeschen.txt` löschen
- `u301-neu.txt` neu anlegen

**Als `marketing`** auf dem TS-216 in `_synctest`:

- `u302-aendern.txt` ändern und speichern
- `von-u301.txt` (kommt von u301) ändern und speichern
- `u302-loeschen.txt` löschen
- `u302-neu.txt` neu anlegen

Klappt eines davon nicht (Zugriff verweigert), ist das schon ein Befund, bitte notieren.

Danach nichts mehr von Hand starten. Der TS-216 synct alle 30 Minuten, nas-trm-u301 um 16:15, 00:15 und 08:15.

## Morgen früh

Die Zahl ist die Anzahl Stunden, die ausgewertet werden, also ungefähr die Zeit seit dem Update gestern Abend.

Auf dem TS-216:

```sh
/share/CACHEDEV1_DATA/scripts/check-sync.sh 14
/share/CACHEDEV1_DATA/scripts/synctest.sh 2
```

Auf nas-trm-u301:

```sh
/share/ZFS18_DATA/scripts/check-sync.sh 14
```

So sieht es aus, wenn alles passt:

- TS-216: etwa 28 Läufe `ok`, keine fehlgeschlagenen, letzter erfolgreicher Lauf vor höchstens 30 Minuten, „beide Shares haben dieselben Dateien und Staende“, `ERGEBNIS TS-216: OK`.
- nas-trm-u301: 1 bis 2 eigene Läufe (00:15 und eventuell 08:15). Einzelne „uebersprungen (Lock)“ sind normal, dann war gerade der TS-216 dran. Dazu „keine Datei in Data-ContentMA gehoert root, jbadmin, ...“ und `ERGEBNIS nas-trm-u301: OK`.
- synctest 2: alle acht Zeilen `OK`. Die geänderten Dateien sind „geaendert, beide gleich“, die neuen „beide gleich“, die gelöschten „auf beiden Seiten weg, Kopie in .sync-recycle“. Hinter `u301:` stehen Besitzer und Rechte auf nas-trm-u301. Für die Dateien des AD-Users ist das dessen Konto, für die vom TS-216 `svc-contentma-sync`, die Gruppe ist jeweils Domänen-Benutzer mit Schreibrecht.

Zum Schluss öffnet der AD-User auf nas-trm-u301 `u302-neu.txt` und `marketing` auf dem TS-216 `u301-neu.txt`. Lässt sich beides öffnen und speichern, ist auch der Zugriff in beide Richtungen bestätigt.

`WARNUNG` heißt: kein Fehler, aber anschauen. „noch nicht synchron“ direkt nach einer Änderung ist normal; nach dem nächsten Lauf nochmal prüfen. Bei `FEHLER` stehen die betroffenen Läufe und Log-Zeilen direkt darunter. Diese Ausgabe bitte hier einfügen.

## Aufräumen

Den Ordner `_synctest` als AD-User auf nas-trm-u301 löschen. Der nächste Lauf verschiebt ihn auf dem TS-216 nach `.sync-recycle`, das ist gleich noch ein Löschtest. Die Ordner `.sync-recycle/<Datum_Zeit>` auf beiden NAS können weg, sobald niemand mehr etwas daraus braucht:

```sh
ls /share/CACHEDEV1_DATA/Public/.sync-recycle/     # TS-216
ls /share/ZFS18_DATA/Data-ContentMA/.sync-recycle/ # nas-trm-u301
```

`check-sync.sh` kann jederzeit wieder laufen, zum Beispiel nachdem der TS-216 von zu Hause zurück ist: `check-sync.sh 2` gleich nach dem ersten Lauf im Büro. Solange der TS-216 zu Hause ist, zeigt er „nicht per Ping erreichbar“ als Warnung, das ist dann normal.
