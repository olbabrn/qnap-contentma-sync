# Nachprüfen: was hat der Sync letzte Nacht gemacht, und kommt alles an?

Alles hier liest nur. Am Sync, am Cron und an den Shares ändert sich nichts. Alle Befehle laufen als admin auf dem TS-216. Er erreicht nas-trm-u301 über den Sync-Key, deshalb muss auf u301 nichts eingefügt werden.

## 0. Einmal einfügen

`ssh admin@192.168.16.188`, dann den ganzen Inhalt von `paste-pruefen-ts216.txt` einfügen. Das legt vier kleine Skripte nach `/share/CACHEDEV1_DATA/scripts/`. Sie liegen nicht im PATH, deshalb stehen alle Befehle hier mit vollem Pfad.

## 1. Was war letzte Nacht?

```sh
/share/CACHEDEV1_DATA/scripts/nachtcheck.sh 16
```

Die Zahl gibt an, wie viele Stunden zurück ausgewertet werden. Bei 16 Stunden ist das um 8 Uhr der Zeitraum ab 16 Uhr gestern. Der Bericht zeigt für TS-216 und u301 nacheinander:

| Abschnitt | Was gut aussieht |
|---|---|
| Cron | TS-216 `*/30 * * * * …/sync-contentma.sh`, u301 `15 */8 * * * …/sync-contentma-u301.sh` |
| Letzter guter Abgleich | `state.local` höchstens 30 Minuten alt, auf beiden NAS etwa dieselbe Zeit. Die Datei wird nur am Ende eines Laufs ohne Fehler geschrieben, auch von der Gegenseite. Ein frischer Zeitstempel beweist also, dass der letzte Lauf durchging. |
| Lock | „kein Lock“, oder ein Lock, der nur wenige Minuten alt ist |
| Log | Jeder Lauf endet mit `end rc=0 pushed=… pulled=…` (rc 0 = gut). Vor dem Update vom 9.10. schrieb ein guter Lauf gar nichts. Sonst stehen im Log gelöschte Dateien (`local/remote recycled …`) und Fehler. `OK: keine Fehlerzeilen` ist das Ziel. |
| .sync-recycle | Ein Ordner pro Lauf, der etwas ersetzt oder gelöscht hat. Das zeigt, wann über Nacht tatsächlich etwas passiert ist. |
| angekommen oder geändert | Dateien, die in dem Zeitraum auf diesem NAS geschrieben wurden, also vom Sync oder von Usern |
| Besitzer (nur u301) | `OK: alle haben AD-Besitzer und AD-Gruppe` |

Zum Schluss vergleicht ein rsync-Trockenlauf beide Shares. Er kopiert nichts. `OK: beide Shares haben dieselben Dateien mit denselben Staenden` heißt, es ist alles drüben. Steht dort etwas, ist es meist erst seit dem letzten Lauf geändert worden. Dann einen Lauf von Hand machen (siehe unten) und nochmal prüfen.

Lauf von Hand, wenn du nicht auf den Cron warten willst:

```sh
ls -d /tmp/sync-contentma.lock 2>/dev/null && echo "laeuft gerade, kurz warten" || { /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo "Exit-Code $?"; }
```

`Exit-Code 0` heißt, der Lauf ist durch. Die anderen Codes stehen im README. Einen Lauf, der wegen des Locks nicht startet, meldet das Skript ebenfalls mit 0, deshalb erst das Lock prüfen, wie oben.

## 2. Testfälle vom User-PC

Am PC als AD-User mit R/W auf `\\nas-trm-u301\Data-ContentMA` (oder dem DFS-Pfad) anmelden. Für die Seite des TS-216 als `marketing` auf `\\192.168.16.188\Public`. Alles passiert im Ordner `_synctest`, den der AD-User auf u301 anlegt.

Nach jeder Runde auf dem TS-216 als admin den Block der Runde einfügen. Jeder Block ist für sich komplett: Er startet einen Lauf und vergleicht dann die Dateien der Runde.

Für jeden Pfad steht dann je eine Zeile pro NAS: vorhanden, MD5, Größe, Datum, Besitzer und Rechte sowie Kopien in `.sync-recycle`. Danach folgt das Urteil `=> gleich`, `=> auf beiden Seiten weg` oder `=> UNTERSCHIED`.

### Runde A: anlegen

| # | Wer, wo | Aktion |
|---|---|---|
| A1 | AD-User, u301 | `_synctest\neu-ad.txt` anlegen, Text rein |
| A2 | AD-User, u301 | Ordner `_synctest\Ordner mit Leerzeichen`, darin `Prüfung äöü ß.txt` |
| A3 | AD-User, u301 | eine große Datei (ein paar hundert MB, z.B. ein Video) nach `_synctest\gross.mp4` kopieren |
| A4 | marketing, TS-216 | `_synctest\neu-marketing.txt` anlegen |

Auf dem TS-216:

```sh
ls -d /tmp/sync-contentma.lock 2>/dev/null && echo "laeuft gerade, kurz warten und nochmal einfuegen" || { /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo "Exit-Code $?"; }
/share/CACHEDEV1_DATA/scripts/vergleich.sh _synctest/neu-ad.txt "_synctest/Ordner mit Leerzeichen/Prüfung äöü ß.txt" _synctest/gross.mp4 _synctest/neu-marketing.txt
```

Erwartet wird bei allen vier `=> gleich`. Auf u301 gehören A1 bis A3 dem AD-User, A4 gehört `10022127:10000514` (svc-contentma-sync / Domänen-Benutzer). Das Gruppenrecht ist `7` oder `6` an zweiter Stelle, zum Beispiel `770` oder `664`. Dann öffnet der AD-User am PC auf u301 `neu-marketing.txt`, schreibt etwas dazu und speichert. Klappt das, hat der AD-User auch auf Dateien vom TS-216 Schreibrecht.

### Runde B: ändern

| # | Wer, wo | Aktion |
|---|---|---|
| B1 | AD-User, u301 | `neu-ad.txt` ändern, speichern |
| B2 | AD-User, u301 | `neu-marketing.txt` ändern (falls in A noch nicht gemacht) |
| B3 | marketing, TS-216 | `Ordner mit Leerzeichen\Prüfung äöü ß.txt` ändern |

Auf dem TS-216:

```sh
ls -d /tmp/sync-contentma.lock 2>/dev/null && echo "laeuft gerade, kurz warten und nochmal einfuegen" || { /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo "Exit-Code $?"; }
/share/CACHEDEV1_DATA/scripts/vergleich.sh _synctest/neu-ad.txt _synctest/neu-marketing.txt "_synctest/Ordner mit Leerzeichen/Prüfung äöü ß.txt"
```

Erwartet wird `=> gleich` mit neuem MD5. Auf der Seite, die die neue Version bekommen hat, liegt die alte in `.sync-recycle` (B1/B2 auf dem TS-216, B3 auf u301).

### Runde C: umbenennen und löschen

| # | Wer, wo | Aktion |
|---|---|---|
| C1 | AD-User, u301 | `neu-ad.txt` in `umbenannt-ad.txt` umbenennen |
| C2 | AD-User, u301 | Ordner `Ordner mit Leerzeichen` löschen |
| C3 | marketing, TS-216 | `neu-marketing.txt` löschen |

Auf dem TS-216:

```sh
ls -d /tmp/sync-contentma.lock 2>/dev/null && echo "laeuft gerade, kurz warten und nochmal einfuegen" || { /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo "Exit-Code $?"; }
/share/CACHEDEV1_DATA/scripts/vergleich.sh _synctest/umbenannt-ad.txt _synctest/neu-ad.txt "_synctest/Ordner mit Leerzeichen/Prüfung äöü ß.txt" _synctest/neu-marketing.txt
```

Erwartet:

- `umbenannt-ad.txt`: `=> gleich`
- die anderen drei: `=> auf beiden Seiten weg`
- C1 und C2 tauchen in `.sync-recycle` auf dem TS-216 auf, C3 in `.sync-recycle` auf u301
- Im Log steht pro Datei eine Zeile `recycled`. Das Löschen am PC landet zusätzlich im QNAP-Papierkorb `@Recycle` von u301, den der Sync nicht anfasst.

### Runde D: Konflikt

| # | Wer, wo | Aktion |
|---|---|---|
| D1 | AD-User, u301 | `_synctest\konflikt.txt` anlegen, dann auf dem TS-216 einmal den Block unter dieser Tabelle einfügen (erwartet `=> gleich`), erst danach D2 |
| D2 | marketing, TS-216 | `konflikt.txt` öffnen, „Version TS“ reinschreiben, speichern |
| D3 | AD-User, u301 | eine Minute später `konflikt.txt` öffnen, „Version u301“ reinschreiben, speichern |

Nach D3 auf dem TS-216:

```sh
ls -d /tmp/sync-contentma.lock 2>/dev/null && echo "laeuft gerade, kurz warten und nochmal einfuegen" || { /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo "Exit-Code $?"; }
/share/CACHEDEV1_DATA/scripts/vergleich.sh _synctest/konflikt.txt
```

Erwartet wird `=> gleich`, beide haben „Version u301“, weil die neuere Änderung gewinnt. Die „Version TS“ liegt in `.sync-recycle` auf dem TS-216. Anschauen mit:

```sh
cat /share/CACHEDEV1_DATA/Public/.sync-recycle/*/_synctest/konflikt.txt
```

| # | Wer, wo | Aktion |
|---|---|---|
| D4 | AD-User, u301 | `konflikt.txt` löschen |
| D5 | marketing, TS-216 | vor dem nächsten Lauf `konflikt.txt` ändern |

Auf dem TS-216:

```sh
ls -d /tmp/sync-contentma.lock 2>/dev/null && echo "laeuft gerade, kurz warten und nochmal einfuegen" || { /share/CACHEDEV1_DATA/scripts/sync-contentma.sh; echo "Exit-Code $?"; }
/share/CACHEDEV1_DATA/scripts/vergleich.sh _synctest/konflikt.txt
```

Erwartet wird `=> gleich`: Die Datei ist auf u301 wieder da, mit der Änderung vom TS-216. Löschen auf der einen und Ändern auf der anderen Seite heißt: die Änderung gewinnt, so ist es gewollt.

## Aufräumen

Der AD-User löscht `_synctest` auf u301. Nach dem nächsten Lauf ist er auch auf dem TS-216 weg, die Kopie liegt in dessen `.sync-recycle`. Die `.sync-recycle`-Ordner auf beiden NAS können gelöscht werden, sobald niemand mehr etwas daraus braucht.

Bei einem `FEHLER` oder `UNTERSCHIED`, das nach einem weiteren Lauf bleibt, bitte die Ausgabe hier einfügen.
