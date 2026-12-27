// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:typed_data';

import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'modelle.dart';

/// Dateien hoch- und herunterladen. Normal ueber [RosenwegDateien] der Basis
/// (Token, Fortschritt); in der Attrappe erfunden.
abstract class DateiTransfer {
  Future<DateiDaten> laden(String pfad, {String? name, Fortschritt? fortschritt});
  Future<Object?> hochladen(String pfad, DateiDaten datei, {Map<String, String> kopf = const {}, Fortschritt? fortschritt});
}

class _BasisTransfer implements DateiTransfer {
  _BasisTransfer(this.dateien);
  final RosenwegDateien dateien;

  @override
  Future<DateiDaten> laden(String pfad, {String? name, Fortschritt? fortschritt}) =>
      dateien.herunterladen(pfad, name: name, fortschritt: fortschritt);

  // Die API nimmt beim Hochladen nur application/octet-stream (express.raw).
  @override
  Future<Object?> hochladen(String pfad, DateiDaten datei, {Map<String, String> kopf = const {}, Fortschritt? fortschritt}) =>
      dateien.hochladen(pfad, datei, methode: 'PUT', inhaltstyp: 'application/octet-stream', kopf: kopf, fortschritt: fortschritt);
}

/// Datei ist inzwischen anders (If-Match) oder gibt es schon (If-None-Match).
class DateiKonflikt implements Exception {
  DateiKonflikt(this.text, {this.vorhanden = false});
  final String text;
  final bool vorhanden;
  @override
  String toString() => text;
}

/// Die Ablage ueber die Haupt-API (Website api/lib/unterlagen.js).
class UnterlagenApi {
  UnterlagenApi(this.sitzung, {DateiTransfer? transfer}) : _transfer = transfer; // ignore: prefer_initializing_formals

  final RosenwegSitzung sitzung;
  final DateiTransfer? _transfer;
  DateiTransfer get transfer => _transfer ?? _BasisTransfer(sitzung.dateien);
  RosenwegApi get api => sitzung.api;

  /// Auf geteilten Telefonen geht der Weg ueber Rosenweg Geraet und die
  /// Telefonanlage: nur JSON, Dateien in Stuecken (portal_bereich).
  static const stueckGroesse = 320 * 1024;
  static const geteiltHoechstens = 20 * 1024 * 1024;

  /// Pfad fuer die URL: jeder Teil kodiert (Umlaute, Leerzeichen).
  static String kodiert(String pfad) => pfad.split('/').map(Uri.encodeComponent).join('/');
  static String _q(String w) => Uri.encodeQueryComponent(w);

  Future<OrdnerInhalt> ordner(String pfad, {bool alles = false}) async =>
      OrdnerInhalt.aus(await api.objekt('/api/documents-ordner?path=${_q(pfad)}${alles ? '&alles=1' : ''}'));

  /// Suche nach Name und Pfad (nicht im Inhalt).
  Future<({List<Ordner> ordner, List<Datei> dateien, bool mehr})> suchen(String q, {String pfad = '', bool alles = false}) async {
    final j = await api.objekt('/api/documents-suche?q=${_q(q)}${pfad.isEmpty ? '' : '&path=${_q(pfad)}'}${alles ? '&alles=1' : ''}');
    final ordner = <Ordner>[];
    final dateien = <Datei>[];
    for (final t in (j['treffer'] as List? ?? const [])) {
      if (t is! Map<String, dynamic>) continue;
      if (t['art'] == 'ordner') {
        ordner.add(Ordner.aus(t));
      } else {
        dateien.add(Datei.aus(t));
      }
    }
    return (ordner: ordner, dateien: dateien, mehr: j['mehr'] == true);
  }

  /// Neue und geaenderte Dateien seit [seit] (optional nur in [ordner]).
  /// stand = Zeit des Servers fuer die naechste Frage.
  Future<({List<Datei> dateien, bool mehr, DateTime? stand})> neu({DateTime? seit, List<String> ordner = const []}) async {
    final teile = [
      if (seit != null) 'seit=${seit.toUtc().millisecondsSinceEpoch}',
      if (ordner.isNotEmpty) 'ordner=${ordner.map(_q).join(',')}',
    ];
    final j = await api.objekt('/api/documents-neu${teile.isEmpty ? '' : '?${teile.join('&')}'}');
    return (
      dateien: [for (final d in (j['dateien'] as List? ?? const [])) if (d is Map<String, dynamic>) Datei.aus(d)],
      mehr: j['mehr'] == true,
      stand: j['stand'] is String ? DateTime.tryParse(j['stand'] as String) : null,
    );
  }

  Future<Schreibrechte> rechte() async => Schreibrechte.aus(await api.objekt('/api/documents-rechte'));

  /// Stabile Kennung → Datei; null = gibt es nicht (mehr) oder nicht lesbar.
  Future<Datei?> kennung(String id) async {
    try {
      return Datei.aus(await api.objekt('/api/documents-kennung/${Uri.encodeComponent(id)}'));
    } on ApiFehler catch (e) {
      // Nur die Antwort der API zaehlt, nicht das 404 eines Proxys (z. B. beim Neustart)
      final j = e.json;
      if (e.status == 404 && j is Map && j['error'] != null) return null;
      rethrow;
    }
  }

  Future<({List<Fassung> fassungen, bool wiederherstellen})> fassungen(String pfad) async {
    final j = await api.objekt('/api/documents-fassungen?path=${_q(pfad)}');
    return (
      fassungen: [for (final f in (j['fassungen'] as List? ?? const [])) if (f is Map<String, dynamic>) Fassung.aus(f)],
      wiederherstellen: j['wiederherstellen'] == true,
    );
  }

  Future<List<PapierkorbEintrag>> papierkorb() async {
    final j = await api.objekt('/api/documents-papierkorb');
    return [for (final e in (j['eintraege'] as List? ?? const [])) if (e is Map<String, dynamic>) PapierkorbEintrag.aus(e)];
  }

  /// Zurueck an den alten Ort. -> neuer Pfad
  Future<String> wiederherstellen(int id) async {
    final j = await api.post('/api/documents-papierkorb/$id/wiederherstellen');
    return j is Map && j['path'] is String ? j['path'] as String : '';
  }

  /// Neuer Ordner. -> Pfad (Name von der API bereinigt)
  Future<String> ordnerAnlegen(String eltern, String name) async {
    final j = await api.post('/api/documents/folder', {'parent': eltern, 'name': name});
    return j is Map && j['path'] is String ? j['path'] as String : '$eltern/$name';
  }

  Future<void> verschieben(String von, String nach) => api.post('/api/documents/move', {'from': von, 'to': nach});

  /// In den Papierkorb (30 Tage zurueckholbar).
  Future<void> loeschen(String pfad) => api.delete('/api/documents/${kodiert(pfad)}');

  /// Hochladen nach [ordner]. Ohne [ersetzen] nie ueberschreiben (gibt es
  /// den Namen, [DateiKonflikt] mit vorhanden). Mit [etag]: nur, wenn die
  /// Datei noch so ist (sonst [DateiKonflikt]). -> endgueltiger Pfad
  Future<String> hochladen(String ordner, DateiDaten datei, {bool ersetzen = false, String? etag, Fortschritt? fortschritt}) async {
    final pfad = ordner.isEmpty ? datei.name : '$ordner/${datei.name}';
    try {
      final j = await transfer.hochladen('/api/documents/${kodiert(pfad)}', datei,
          kopf: {if (!ersetzen) 'If-None-Match': '*', if (ersetzen && etag != null) 'If-Match': etag}, fortschritt: fortschritt);
      return j is Map && j['path'] is String ? j['path'] as String : pfad;
    } on ApiFehler catch (e) {
      if (e.status == 412) {
        final j = e.json;
        throw DateiKonflikt(e.text, vorhanden: j is Map && j['vorhanden'] == true);
      }
      rethrow;
    }
  }

  /// Datei holen. Auf geteilten Telefonen stueckweise ueber die Anlage.
  Future<DateiDaten> laden(Datei d, {Fortschritt? fortschritt}) => _holen('/api/documents/${kodiert(d.pfad)}', d.name, fortschritt);

  /// Word, Excel, PowerPoint … als PDF (Gotenberg auf dem Server).
  Future<DateiDaten> vorschau(Datei d, {Fortschritt? fortschritt}) async {
    final p = await _holen('/api/documents-preview?path=${_q(d.pfad)}', '${d.name}.pdf', fortschritt);
    return DateiDaten(name: '${d.name}.pdf', bytes: p.bytes, typ: 'application/pdf');
  }

  /// Fruehere Fassung holen.
  Future<DateiDaten> fassungLaden(Fassung f, Datei d) => _holen('/api/documents-fassungen/${f.id}/datei', d.name, null);

  Future<DateiDaten> _holen(String pfad, String name, Fortschritt? fortschritt) async {
    if (!sitzung.geteiltesTelefon || _transfer != null) return transfer.laden(pfad, name: name, fortschritt: fortschritt);
    return stueckweise(api, pfad, name, fortschritt: fortschritt);
  }

  /// Datei in Stuecken ueber den JSON-Weg (Telefonanlage, `portal_bereich`):
  /// je Stueck `{binaer: {daten (base64), von, bis, gesamt, typ}}`.
  static Future<DateiDaten> stueckweise(RosenwegApi api, String pfad, String name, {Fortschritt? fortschritt}) async {
    final teile = BytesBuilder(copy: false);
    final trenner = pfad.contains('?') ? '&' : '?';
    var von = 0;
    int? gesamt;
    String? typ;
    String? kopfName;
    do {
      final j = await api.objekt('$pfad${trenner}portal_bereich=$von-${von + stueckGroesse - 1}');
      final b = j['binaer'];
      if (b is! Map) throw ApiFehler(200, 'Unerwartete Antwort vom Server.', j);
      final daten = base64Decode('${b['daten'] ?? ''}');
      gesamt = (b['gesamt'] as num?)?.toInt() ?? daten.length;
      if (gesamt > geteiltHoechstens) {
        throw GeraetFehler('Die Datei ist zu gross für ein geteiltes Telefon (höchstens 20 MB). Bitte an einem eigenen Gerät oder an einer Station öffnen.');
      }
      typ ??= b['typ'] as String?;
      kopfName ??= dateinameAusKopf('${b['name'] ?? ''}');
      if (daten.isEmpty) break;
      teile.add(daten);
      von += daten.length;
      fortschritt?.call(von, gesamt);
    } while (von < gesamt);
    final t = typ == null || typ.isEmpty || typ == 'application/octet-stream' ? null : typ;
    return DateiDaten(name: kopfName ?? name, bytes: teile.takeBytes(), typ: t);
  }
}
