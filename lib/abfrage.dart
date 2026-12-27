// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'modelle.dart';
import 'stand.dart';
import 'unterlagen_api.dart';
import 'verweis.dart';

const _schluesselSeit = 'abfrage_seit';
const _schluesselOrdner = 'abfrage_ordner';
const _schluesselOffen = 'abfrage_offen';

/// Schluessel der Sammelmeldung („5 neue Unterlagen“).
const _sammel = 'neu-sammel';

/// Hoechstens so viele Kennungen je Abfrage pruefen (der Rest beim naechsten Mal).
const pruefungenJeLauf = 20;

/// Hoechstens so viele gezeigte Meldungen merken; ueberzaehlige bleiben
/// stehen, bis die Person sie wegwischt.
const _offenHoechstens = 60;

/// Abfrage im Hintergrund (Entscheid E3 28.11.2026, Basis-Bausteine
/// [HintergrundAbfrage] und [Benachrichtigung], ohne Push-Dienst):
/// „Neu in …“ nur fuer die Ordner, die die Person gewaehlt hat (Glocke im
/// Ordner). Die API vergleicht die Aenderungszeit, also kommt auch, was
/// ueber Samba oder die Nextcloud abgelegt wurde.
///
/// Beim ersten Mal und nach einer Aenderung der Ordnerwahl still (nur
/// merken). Nie auf geteilten Telefonen (Basis), Android etwa alle 15
/// Minuten, iOS wann das System will, am Computer solange die App laeuft.
///
/// Danach verschwinden Meldungen still, deren Datei geloescht oder nicht mehr
/// sichtbar ist oder in keinem gewaehlten Ordner mehr liegt (Entscheid Stefan
/// 27.12.2026).
Future<void> unterlagenAbfrage(HintergrundKontext k, {AppSpeicher? oberflaeche}) async {
  final ui = oberflaeche ?? await AppSpeicher.app();
  final roh = await ui.lesen(schluesselBenachrichtigen);
  final ordner = [for (final o in (roh is List ? roh : const [])) '$o']..sort();
  if (ordner.isEmpty) {
    await k.speicher.schreiben(_schluesselSeit, null);
    final offen = await _offeneLesen(k.speicher);
    for (final m in offen) {
      await Benachrichtigung.entfernen(Benachrichtigung.idFuer(m.schluessel));
    }
    if (offen.isNotEmpty) await _offeneSchreiben(k.speicher, const []);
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
  final gezeigt = seit == null ? const <String>{} : await _zeigen(k.speicher, r.dateien, r.mehr, ordner);
  await _abraeumen(k.speicher, api, ordner, gezeigt);
}

/// Neues zeigen und merken. -> Schluessel der gezeigten Meldungen
Future<Set<String>> _zeigen(AppSpeicher speicher, List<Datei> dateien, bool mehr, List<String> ordner) async {
  if (dateien.isEmpty) return const {};
  if (dateien.length > 3) {
    // Gekuerzte Liste oder Datei ohne Kennung: nicht vollstaendig pruefbar, bleibt stehen
    final pruefbar = !mehr && dateien.every((d) => d.id != null);
    await _merken(speicher, _Offen(_sammel, pruefbar ? [for (final d in dateien) d.id!] : const [], ''));
    await Benachrichtigung.zeigen(
      id: Benachrichtigung.idFuer(_sammel),
      titel: '${dateien.length}${mehr ? '+' : ''} neue Unterlagen',
      text: dateien.take(3).map((d) => d.name).join(', '),
      ziel: neuZiel,
      kanal: 'unterlagen',
    );
    return const {_sammel};
  }
  final gezeigt = <String>{};
  for (final d in dateien) {
    final schluessel = 'datei-${d.id ?? d.pfad}';
    await _merken(speicher, _Offen(schluessel, [if (d.id != null) d.id!], d.pfad));
    await Benachrichtigung.zeigen(
      id: Benachrichtigung.idFuer(schluessel),
      titel: 'Neu in ${_ordnerName(d.ordner, ordner)}',
      text: d.name,
      ziel: dateiZiel(id: d.id, pfad: d.pfad),
      kanal: 'unterlagen',
    );
    gezeigt.add(schluessel);
  }
  return gezeigt;
}

/// Gezeigte Meldung: [ids] = Kennungen ihrer Dateien (leer = nicht pruefbar).
class _Offen {
  const _Offen(this.schluessel, this.ids, this.pfad);
  final String schluessel;
  final List<String> ids;
  final String pfad;
}

Future<List<_Offen>> _offeneLesen(AppSpeicher speicher) async {
  final v = await speicher.lesen(_schluesselOffen);
  return [
    for (final e in v is List ? v : const [])
      if (e is Map) _Offen('${e['schluessel']}', [for (final i in (e['ids'] as List? ?? const [])) '$i'], '${e['pfad'] ?? ''}'),
  ];
}

Future<void> _offeneSchreiben(AppSpeicher speicher, List<_Offen> liste) => speicher.schreiben(
      _schluesselOffen,
      liste.isEmpty
          ? null
          : [
              for (final m in liste.skip(liste.length > _offenHoechstens ? liste.length - _offenHoechstens : 0))
                {'schluessel': m.schluessel, 'ids': m.ids, 'pfad': m.pfad},
            ],
    );

Future<void> _merken(AppSpeicher speicher, _Offen neu) async =>
    _offeneSchreiben(speicher, [...(await _offeneLesen(speicher)).where((m) => m.schluessel != neu.schluessel), neu]);

/// Entfernt Gezeigtes, dessen Dateien alle weg sind. Nur ein klares „gibt es
/// nicht“ der API zaehlt; bei jedem Fehler bleibt alles Uebrige stehen.
Future<void> _abraeumen(AppSpeicher speicher, UnterlagenApi api, List<String> ordner, Set<String> neu) async {
  bool gewaehlt(String pfad) => ordner.any((o) => o.isEmpty || pfad.startsWith('$o/'));
  final geprueft = <_Offen>[];
  final rest = await _offeneLesen(speicher);
  var fragen = 0;
  try {
    while (rest.isNotEmpty && fragen < pruefungenJeLauf) {
      final m = rest.first;
      var gilt = true;
      var ids = m.ids;
      if (neu.contains(m.schluessel)) {
        // eben erst gezeigt
      } else if (ids.isEmpty) {
        gilt = m.pfad.isEmpty || gewaehlt(m.pfad);
      } else {
        // Bis zur ersten Datei, die noch gilt; die Weggefallenen davor vergessen
        while (ids.isNotEmpty && fragen < pruefungenJeLauf) {
          fragen++;
          final d = await api.kennung(ids.first);
          if (d != null && gewaehlt(d.pfad)) break;
          ids = ids.sublist(1);
        }
        gilt = ids.isNotEmpty;
      }
      if (!gilt) await Benachrichtigung.entfernen(Benachrichtigung.idFuer(m.schluessel));
      rest.removeAt(0);
      if (gilt) geprueft.add(_Offen(m.schluessel, ids, m.pfad));
    }
  } on Exception {
    // Netz oder Server: beim naechsten Mal wieder
  }
  // Noch nicht Gepruefte zuerst, damit jede an die Reihe kommt
  await _offeneSchreiben(speicher, [...rest, ...geprueft]);
}

/// Kurzer Ordnername fuer die Meldung: der gewaehlte Ordner, in dem die Datei liegt.
String _ordnerName(String ordner, List<String> gewaehlt) {
  final g = gewaehlt.where((o) => ordner == o || ordner.startsWith('$o/')).fold<String>('', (a, b) => b.length > a.length ? b : a);
  final p = g.isEmpty ? ordner : g;
  return p.isEmpty ? 'Unterlagen' : p.split('/').last;
}

/// Nur fuer Hinweise in der Oberflaeche.
String ordnerAnzeige(String pfad) => pfad.isEmpty ? 'Unterlagen' : pfad.split('/').last;
