// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

/// Angaben der App fuer rosenweg_basis.
///
/// kennung = applicationId (Android) = Bundle-ID (iOS/macOS) = GTK-ID (Linux)
/// = Schema des Ruecksprungs (ch.rosenweg4303.unterlagen:/anmeldung, in Authentik
/// bei rosenweg-apps eintragen) = Paket im App-Katalog (/apps, Updater).
const appAngaben = RosenwegApp(
  kennung: 'ch.rosenweg4303.unterlagen',
  name: 'Rosenweg Unterlagen',
  ordner: 'rosenweg-unterlagen',
  beschreibung: 'Die Unterlagen der Gemeinschaft: Ordner deiner STWEG ansehen, suchen, Neues sehen; für Ausschuss und Technik ablegen und ordnen.',
  quelle: 'https://github.com/Rosenweg/rosenweg-unterlagen',
  logo: AssetImage('assets/logo/rosenweg-unterlagen-512.png'),
  // Farbe des Anmeldeschirms wie der Logo-Grund (assets/logo/erzeugen.sh GRUPPE);
  // neue-app.sh setzt sie aus werkzeug/logo/flutter-apps.txt
  gruppe: RosenwegGruppe.bewohner,
  // Farbe nach der freigeschalteten Funktion (rosenweg_basis docs/gruppenfarbe.md,
  // Entscheid E2 28.11.2026): rot lesen; blau, wer irgendwo in der Ablage
  // schreiben darf (abgeleitetes Recht „dokumente“ = write in /api/auth/me:
  // Ausschuss, Verwaltung mit „projekte“ = schreiben); blau auch Technik/Praesident
  // (alles, auch gesperrte Ordner).
  farbGruppen: {RosenwegGruppe.verwaltung},
  farbRechte: {'dokumente'},
);

/// Zaehlt Meldungen (FCM oder eigene Verbindung), solange die App offen ist:
/// die Ansicht laedt dann neu (main.dart `RosenwegPush(beiNachricht: ...)`).
/// Die Vorfuehrung (`--dart-define=RW_ATTRAPPE=1` oder „Vorführung ansehen“
/// im Play-Build) steht in main.dart (`RosenwegVorfuehrung`).
final neueDaten = ValueNotifier<int>(0);

/// Laeuft gerade die Vorfuehrung (Play-Build „Vorführung ansehen“ oder
/// RW_ATTRAPPE=1)? Dann nichts Echtes: nichts beim System an- oder abmelden,
/// keine Erinnerungen planen, Einstellungen nur im Speicher.
bool get vorfuehrungLaeuft => rosenwegAttrappeSchalter || RosenwegVorfuehrung.laeuft.value;
