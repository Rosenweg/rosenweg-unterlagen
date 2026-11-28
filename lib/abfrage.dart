// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'stand.dart';
import 'unterlagen_api.dart';
import 'verweis.dart';

const _schluesselSeit = 'abfrage_seit';
const _schluesselOrdner = 'abfrage_ordner';

/// Abfrage im Hintergrund (Entscheid E3 28.11.2026, Basis-Bausteine
/// [HintergrundAbfrage] und [Benachrichtigung], ohne Push-Dienst):
/// „Neu in …“ nur fuer die Ordner, die die Person gewaehlt hat (Glocke im
/// Ordner). Die API vergleicht die Aenderungszeit, also kommt auch, was
/// ueber Samba oder die Nextcloud abgelegt wurde.
///
/// Beim ersten Mal und nach einer Aenderung der Ordnerwahl still (nur
/// merken). Nie auf geteilten Telefonen (Basis), Android etwa alle 15
/// Minuten, iOS wann das System will, am Computer solange die App laeuft.
Future<void> unterlagenAbfrage(HintergrundKontext k, {AppSpeicher? oberflaeche}) async {
  final ui = oberflaeche ?? await AppSpeicher.app();
  final roh = await ui.lesen(schluesselBenachrichtigen);
  final ordner = [for (final o in (roh is List ? roh : const [])) '$o']..sort();
  if (ordner.isEmpty) {
    await k.speicher.schreiben(_schluesselSeit, null);
    return;
  }
  final api = UnterlagenApi(k.sitzung);
  final seitRoh = await k.speicher.lesen(_schluesselSeit);
  final vorherOrdner = await k.speicher.lesen(_schluesselOrdner);
  final gleich = vorherOrdner is List && vorherOrdner.map((e) => '$e').join('|') == ordner.join('|');
  final seit = seitRoh is int && gleich ? DateTime.fromMillisecondsSinceEpoch(seitRoh, isUtc: true) : null;
  final r = await api.neu(seit: seit ?? DateTime.now(), ordner: ordner);
  await k.speicher.schreiben(_schluesselOrdner, ordner);
  await k.speicher.schreiben(_schluesselSeit, (r.stand ?? DateTime.now()).toUtc().millisecondsSinceEpoch);
  if (seit == null || r.dateien.isEmpty) return;
  if (r.dateien.length > 3) {
    await Benachrichtigung.zeigen(
      id: Benachrichtigung.idFuer('neu-sammel'),
      titel: '${r.dateien.length}${r.mehr ? '+' : ''} neue Unterlagen',
      text: r.dateien.take(3).map((d) => d.name).join(', '),
      ziel: neuZiel,
      kanal: 'unterlagen',
    );
    return;
  }
  for (final d in r.dateien) {
    await Benachrichtigung.zeigen(
      id: Benachrichtigung.idFuer('datei-${d.id ?? d.pfad}'),
      titel: 'Neu in ${_ordnerName(d.ordner, ordner)}',
      text: d.name,
      ziel: dateiZiel(id: d.id, pfad: d.pfad),
      kanal: 'unterlagen',
    );
  }
}

/// Kurzer Ordnername fuer die Meldung: der gewaehlte Ordner, in dem die Datei liegt.
String _ordnerName(String ordner, List<String> gewaehlt) {
  final g = gewaehlt.where((o) => ordner == o || ordner.startsWith('$o/')).fold<String>('', (a, b) => b.length > a.length ? b : a);
  final p = g.isEmpty ? ordner : g;
  return p.isEmpty ? 'Unterlagen' : p.split('/').last;
}

/// Nur fuer Hinweise in der Oberflaeche.
String ordnerAnzeige(String pfad) => pfad.isEmpty ? 'Unterlagen' : pfad.split('/').last;
