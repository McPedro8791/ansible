# Postfach von Microsoft 365 nach mail.haussl.at migrieren

`playbooks/mail-migration.yml` kopiert ein Postfach mit imapsync. Es löscht auf keiner Seite etwas und lässt sich beliebig oft
wiederholen: Schon kopierte Mails werden übersprungen. Kalender, Kontakte, Aufgaben, Regeln und das Online-Archiv kopiert es **nicht**.

Voraussetzung: Docker auf dem Rechner, auf dem das Playbook läuft, und ausgehende Verbindungen zu `login.microsoftonline.com:443`,
`outlook.office365.com:993` und zum Zielserver (Port 993 oder 143).

## 1. App in Entra ID anlegen

Im [Entra Admin Center](https://entra.microsoft.com):

1. **App-Registrierungen → Neue Registrierung**, Name z. B. `mail-migration`, nur dieses Verzeichnis, keine Umleitungs-URI.
2. Von der Übersicht notieren: **Anwendungs-ID (Client)** und **Verzeichnis-ID (Mandant)**.
3. **API-Berechtigungen → Berechtigung hinzufügen → Von meiner Organisation verwendete APIs → Office 365 Exchange Online →
   Anwendungsberechtigungen → `IMAP.AccessAsApp`**. Danach **Administratorzustimmung erteilen**.
4. **Zertifikate & Geheimnisse → Neuer geheimer Clientschlüssel**, kurze Laufzeit. Den **Wert** sofort sicher ablegen (nicht die
   Geheimnis-ID); er wird nur einmal angezeigt.
5. **Unternehmensanwendungen → `mail-migration`**: die dortige **Objekt-ID** notieren. Die Objekt-ID unter *App-Registrierungen*
   ist eine andere und führt zu einem Anmeldefehler.

## 2. Zugriff auf genau dieses Postfach freigeben

In der PowerShell, `name@firma.at` und die IDs ersetzen:

```powershell
Install-Module ExchangeOnlineManagement -Scope CurrentUser
Connect-ExchangeOnline
New-ServicePrincipal -AppId <CLIENT_ID> -ObjectId <OBJEKT_ID_DER_UNTERNEHMENSANWENDUNG> -DisplayName "mail-migration"
Add-MailboxPermission -Identity "name@firma.at" -User <OBJEKT_ID_DER_UNTERNEHMENSANWENDUNG> -AccessRights FullAccess
Set-CASMailbox -Identity "name@firma.at" -ImapEnabled $true
```

Die App kommt nur an Postfächer, für die `Add-MailboxPermission` gesetzt ist. Es kann eine Weile dauern, bis die Rechte wirken.

## 3. Kopieren

Vorher auf dem Zielserver das Postfach mit genug Speicherplatz anlegen. Dann das Playbook dreimal ausführen, jeweils mit anderem `action`:

1. `login-test`: prüft nur die Anmeldung auf beiden Seiten.
2. `dry-run`: zeigt, wie viele Mails kopiert würden. Im Log steht auch, welcher Ordner wohin geht (z. B. „Gesendete Elemente“ → „Sent“).
3. `sync`: kopiert. Der erste Lauf kann bei großen Postfächern Stunden dauern. Bricht er ab, einfach neu starten.

In ansible-gui werden Geheimnis und Passwort im Formular abgefragt. Auf der Kommandozeile gehören sie in eine Datei mit Rechten
`0600` außerhalb des Repositorys, nicht in den Aufruf:

```bash
ansible-playbook playbooks/mail-migration.yml -e @~/mail-migration.yml -e action=login-test
```

```yaml
source_mailbox: name@firma.at
tenant_id: ...
client_id: ...
client_secret: ...
target_user: name@haussl.at
target_password: ...
```

Die vollständigen Logs liegen in `~/mail-migration-logs`. Sie enthalten keine Passwörter, aber Ordnernamen und Adressen.

## 4. Umstellen

1. Kalender (ICS) und Kontakte (CSV) aus Outlook exportieren und im neuen System importieren.
2. Zieht die Domain mit um: TTL der DNS-Einträge einen Tag vorher senken, dann MX, SPF, DKIM, DMARC und Autodiscover umstellen.
   Behält die Domain ihre Einträge und nur die Adresse ändert sich: in Microsoft 365 eine Weiterleitung einrichten.
3. Nach der Umstellung `sync` noch ein- bis zweimal ausführen, damit Nachzügler mitkommen.
   Achtung: Mails, die auf dem neuen Server inzwischen gelöscht oder verschoben wurden, kopiert ein weiterer Lauf erneut.

## 5. Aufräumen

Erst wenn alles geprüft ist:

```powershell
Remove-MailboxPermission -Identity "name@firma.at" -User <OBJEKT_ID_DER_UNTERNEHMENSANWENDUNG> -AccessRights FullAccess
Remove-ServicePrincipal -Identity <OBJEKT_ID_DER_UNTERNEHMENSANWENDUNG>
```

Dann die App-Registrierung löschen, die Datei mit den Passwörtern entfernen und zuletzt die Lizenz kündigen. Ohne Lizenz löscht
Microsoft das Postfach nach etwa 30 Tagen.

## Fehlersuche

| Meldung | Ursache |
|---|---|
| `AADSTS7000215` | Falsches Geheimnis, oft die ID statt des Werts |
| `AADSTS700016` | Client-ID oder Tenant-ID falsch |
| Code 161 | Microsoft 365 lehnt die Anmeldung ab: falsche Objekt-ID, fehlende Administratorzustimmung oder Postfachfreigabe, IMAP deaktiviert, oder die Rechte wirken noch nicht |
| Code 102 | Zielserver nicht erreichbar, falscher Port, oder sein Zertifikat ist ungültig (es wird geprüft) |
| Code 12 | Zertifikat des Zielservers passt nicht zum Namen (bei `starttls`) |
| Code 162 | Login oder Passwort am Zielserver falsch |
| Code 113 | Zielpostfach voll |
| `Request is throttled` | Microsoft bremst: später erneut starten oder `imapsync_extra_args: ['--maxbytespersecond', '100000']` setzen |

Quelle für Schritt 1 und 2: [Microsoft: IMAP mit OAuth](https://learn.microsoft.com/en-us/exchange/client-developer/legacy-protocols/how-to-authenticate-an-imap-pop-smtp-application-by-using-oauth).
