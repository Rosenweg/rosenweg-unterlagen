// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../stand.dart';

/// Abschnitte der App auf der Einstellungsseite der Basis (Konto-Menue →
/// „Einstellungen“): Benachrichtigungen je Ordner (nicht auf geteilten
/// Telefonen und Stationen) und fuer Technik/Praesident „Alles zeigen“.
List<Widget> unterlagenEinstellungen(UnterlagenStand stand) => [
      if (stand.benachrichtigenMoeglich) BenachrichtigungenAbschnitt(stand: stand),
      if (stand.rechte.technik) AnzeigeAbschnitt(stand: stand),
    ];

/// Ordner, die bei neuen Dateien melden. Eingeschaltet wird im Ordner
/// (Menue „Ordner“ → „Bei neuen Dateien benachrichtigen“), hier sieht und
/// schaltet man alle auf einen Blick.
class BenachrichtigungenAbschnitt extends StatelessWidget {
  const BenachrichtigungenAbschnitt({super.key, required this.stand});
  final UnterlagenStand stand;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: stand,
        builder: (context, _) {
          final ordner = stand.benachrichtigen.toList()..sort();
          return EinstellungsAbschnitt(
            titel: 'Bei neuen Dateien benachrichtigen',
            symbol: Icons.notifications_outlined,
            erklaerung: 'Für einen Ordner schaltest du das im Ordner ein: Menü „Ordner“ → „Bei neuen Dateien benachrichtigen“. '
                'Es gilt nur auf diesem Gerät.',
            zeilen: [
              if (ordner.isEmpty) const EinstellungsWert(titel: 'Ordner', wert: 'Noch für keinen Ordner eingeschaltet.'),
              for (final o in ordner)
                EinstellungsSchalter(
                  titel: o.split('/').last,
                  untertitel: o.contains('/') ? o : null,
                  symbol: Icons.folder_outlined,
                  wert: true,
                  onChanged: (v) => stand.benachrichtigenSetzen(o, v),
                ),
            ],
          );
        },
      );
}

/// Technik/Praesident: auch Druckertreiber und Systemdateien zeigen.
class AnzeigeAbschnitt extends StatelessWidget {
  const AnzeigeAbschnitt({super.key, required this.stand});
  final UnterlagenStand stand;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: stand,
        builder: (context, _) => EinstellungsAbschnitt(
          titel: 'Anzeige',
          symbol: Icons.visibility_outlined,
          zeilen: [
            EinstellungsSchalter(
              titel: 'Alles zeigen (auch Treiber, Systemdateien)',
              untertitel: 'Druckertreiber, .DS_Store und desktop.ini in den Ordnern zeigen.',
              wert: stand.allesZeigen,
              onChanged: stand.allesZeigenSetzen,
            ),
          ],
        ),
      );
}
