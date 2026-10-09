# TS-216 zu Hause: marketing-Zugriff und Internet für den Laptop

Zu Hause steckt der Laptop an eth0 (10.0.0.101). Er bekommt per DHCP eine 10.0.0.2–100, das ist schon eingerichtet. eth1 hängt am Heimrouter und bekommt per DHCP eine Adresse und das Default-Gateway. Der Laptop soll das SMB-Share nutzen und über den TS-216 ins Internet kommen, also auch VPN, Teams und Updates wie im Büro.

Ein Paste-Block auf dem TS-216 (`ssh admin@192.168.16.188`, ganzen Inhalt von `paste-zuhause-ts216.txt` einfügen) erledigt zwei Dinge:

1. **marketing darf alles in Public lesen und schreiben.** Die Dateien gehören wegen u301 dem AD-Konto `10022127:10000514` mit Rechten 770. Der lokale User `marketing` (uid 1001) ist in keiner dieser Gruppen. Er bekommt deshalb einen ACL-Eintrag, auf jedem Ordner auch als Standard für neue Dateien. Dateien, die der Sync von u301 holt, erben ihn ebenfalls. Besitzer und Rechte für den Sync bleiben unverändert, und u301 sieht die ACLs nie, weil der Sync sie nicht kopiert. Der Block prüft danach als marketing jede Datei und jeden Ordner.
2. **NAT ins Internet, immer an.** `homenet.sh` läuft jede Minute aus dem Cron und sorgt für MASQUERADE von 10.0.0.0/24 auf eth1 und für die Weiterleitung eth0 -> eth1 mit den Antworten zurück. Fehlt eine Regel, etwa nach einem Neustart oder wenn QTS die Firewall neu lädt, setzt er sie wieder. QTS-eigene Ketten wie `SYSNAT` bleiben unberührt. Zu Hause sind SMB, ssh und die Web-Oberfläche des NAS damit auch aus dem Heimnetz erreichbar, geschützt nur durch die Passwörter.

## Was nach dem Einfügen erscheinen muss

- unter `=== Cron` die Sync-Zeile und `* * * * * /share/CACHEDEV1_DATA/scripts/homenet.sh`
- unter `=== NAT` eine `MASQUERADE`-Zeile für 10.0.0.0/24 auf eth1, zwei `FORWARD`-Zeilen und `1`
- unter `=== marketing` nach ein paar Minuten `OK: marketing kann alles in Public lesen und schreiben`

Meldet der Block `FEHLER: setfacl geht hier nicht`: In QTS unter Systemsteuerung > Freigabeordner > Erweiterte Berechtigungen „Erweiterte Ordnerberechtigungen aktivieren“ anhaken, dann den Block nochmal einfügen.

Wer später in der QTS-Oberfläche die Rechte von Public mit „auf Unterordner anwenden“ ändert, kann den Eintrag für marketing überschreiben. Dann diesen Befehl nochmal ausführen:

```sh
/share/CACHEDEV1_DATA/scripts/marketing-acl.sh
```

## Zu Hause prüfen, ohne heimzufahren

Im Büro eth1 vom Mgmt-Switch ziehen und an irgendeinen Router mit DHCP und Internet stecken, z.B. einen Mobilfunk-Router. Den Laptop an eth0 stecken. Auf dem TS-216 (über `ssh admin@10.0.0.101` vom Laptop aus):

```sh
ip -4 addr show eth1; ip route | grep default; iptables -t nat -S POSTROUTING | grep 10.0.0.0
```

eth1 muss eine Adresse vom Router haben, die Default-Route muss über eth1 gehen, und die `MASQUERADE`-Zeile muss da sein. Am Laptop (cmd):

```bat
ipconfig | findstr /i "10.0.0"
ping -n 2 10.0.0.101
ping -n 2 1.1.1.1
nslookup www.microsoft.com
net use M: \\10.0.0.101\Public /user:nas-trm-u302\marketing
```

Wenn alles klappt, steht M: zur Verfügung, und der Laptop hat Internet. Zum Schluss eth1 wieder ans Mgmt-Netz stecken.

`nslookup` braucht einen DNS-Server aus dem DHCP von eth0. Liefert der DHCP-Server keinen oder 10.0.0.101, im QTS-DHCP-Server für eth0 als DNS `1.1.1.1` und `9.9.9.9` eintragen.

## Laufwerk am Laptop

Diese Datei als `M-verbinden.cmd` auf den Laptop legen, für den Autostart oder per Doppelklick. Zu Hause verbindet sie M: mit dem TS-216, im Büro mit u301. Den u301-Pfad bitte an den gewohnten Pfad (z.B. DFS) anpassen.

```bat
@echo off
net use M: /delete /y >nul 2>&1
ping -n 1 -w 500 10.0.0.101 | find "TTL=" >nul
if %errorlevel%==0 (
  net use M: \\10.0.0.101\Public /user:nas-trm-u302\marketing /persistent:no
) else (
  net use M: \\nas-trm-u301\Data-ContentMA /persistent:no
)
```

Einmal das Passwort speichern, damit keine Abfrage kommt (cmd als der Laptop-User):

```bat
cmdkey /add:10.0.0.101 /user:nas-trm-u302\marketing /pass
```

## Falls etwas nicht geht

- **Windows 11 meldet beim Verbinden einen Signatur- oder Zugriffsfehler.** Windows 11 24H2 verlangt SMB-Signierung. In QTS unter Systemsteuerung > Netzwerk- & Dateidienste > Win/Mac/NFS > Microsoft-Netzwerk > Erweiterte Optionen die SMB-Signierung erlauben, höchste Version SMB 3, niedrigste SMB 2.
- **Zugriff auf 10.0.0.101 bricht ab, sobald das Firmen-VPN steht.** Das VPN schickt dann den ganzen Verkehr in den Tunnel, auch 10.0.0.0/24. Für das VPN-Profil muss lokaler LAN-Zugriff erlaubt sein, oder 10.0.0.0/24 muss vom Tunnel ausgenommen werden.
- **Kein Internet am Laptop.** Prüfen, ob die Default-Route des NAS über eth1 geht (`ip route | grep default`) und ob der DHCP-Server auf eth0 10.0.0.101 als Gateway verteilt (`ipconfig` am Laptop).
