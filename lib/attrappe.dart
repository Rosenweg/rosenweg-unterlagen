// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:typed_data';

import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'unterlagen_api.dart';

/// Antwortet wie die Haupt-API (`/api/documents…`, Website
/// api/lib/unterlagen.js), mit erfundenen Dateien – keine echten Personen
/// oder Unterlagen. Fuer Tests, Bildschirmfotos und Entwicklung ohne Server
/// (--dart-define=RW_ATTRAPPE=1).
///
/// Vorgabe: Erika Muster, Eigentuemerin in STWEG 3 (Haus 9) und dort im
/// Ausschuss (legt in „Allgemein“ und STWEG 3 ab). [gruppen] aendert das.
/// Die Rechte sind vereinfacht wie auf dem Server: Mieter sehen in ihrer
/// STWEG nur `bewohner/`, Projektordner nur lesend, Technik alles.
class Attrappe implements Transport, DateiTransfer {
  Attrappe({this.gruppen = const ['r9-eigentuemer', 'stweg3-ausschuss'], this.projekte = 'none', DateTime? jetzt})
      : _jetzt = jetzt ?? DateTime.utc(2026, 11, 28, 9) {
    _anlegen();
  }

  final List<String> gruppen;

  /// Seitenrecht „projekte“ (none/read/write) – fuer die Verwaltung.
  final String projekte;
  final DateTime _jetzt;

  final anfragen = <({String methode, String pfad, Object? koerper})>[];
  final erzwungen = <String, ApiAntwort>{};

  /// Hochgeladene Dateien (Tests): Pfad -> Kopfzeilen.
  final hochgeladen = <String, Map<String, String>>{};

  final _dateien = <String, ({Uint8List bytes, DateTime geaendert, String id})>{};
  final _leer = <String>{};
  final _korb = <({int id, String pfad, String grund, Uint8List bytes, DateTime wann})>[];
  var _naechsteId = 1;

  bool get _tp => gruppen.any((g) => g == 'technik' || g == 'präsident');
  bool get _ausschuss3 => gruppen.contains('stweg3-ausschuss');
  bool get _eigentuemer3 => gruppen.contains('r9-eigentuemer') || _ausschuss3 || gruppen.contains('stweg3-verwaltung');
  bool get _bewohner3 => gruppen.contains('r9-bewohner') || _eigentuemer3;
  bool get _verwaltung => gruppen.any((g) => g.endsWith('-verwaltung'));
  bool get _eigentuemer => gruppen.any((g) => g.contains('eigentuemer'));

  bool lesen(String p) {
    if (_tp) return true;
    final t = p.split('/');
    if (t.length == 1 || t[0] == 'allgemein' || t[0] == 'Scans') return true;
    if (t[0] == 'stweg3') return _eigentuemer3 || (_bewohner3 && t.length >= 3 && t[1] == 'bewohner');
    if (t[0] == 'projekte') return _eigentuemer || (_verwaltung && projekte != 'none');
    return false;
  }

  bool schreiben(String p) {
    if (_tp) return true;
    final t = p.split('/');
    if (t.length < 2) return false;
    if (t[0] == 'projekte') return t.length >= 3 && (_ausschuss3 || (_verwaltung && projekte == 'write'));
    if (!_ausschuss3) return false;
    return t[0] == 'allgemein' || t[0] == 'stweg3';
  }

  bool get _schreibtIrgendwo => _tp || _ausschuss3 || (_verwaltung && projekte == 'write');

  static bool _ausgeblendet(String p) {
    final n = p.split('/').last.toLowerCase();
    final k = p.toLowerCase();
    return n == '.ds_store' || n == 'desktop.ini' || k == 'allgemein/drivers' || k.startsWith('allgemein/drivers/');
  }

  void _datei(String pfad, int tageAlt, {String? text}) {
    final id = 'K${(_naechsteId++).toString().padLeft(11, '0')}';
    final name = pfad.split('/').last;
    final Uint8List bytes;
    if (name.endsWith('.pdf') || name.endsWith('.docx') || name.endsWith('.xlsx')) {
      bytes = musterPdf(text ?? name);
    } else if (name.endsWith('.png')) {
      bytes = _musterPng;
    } else {
      bytes = Uint8List.fromList(utf8.encode(text ?? 'Mustertext $name'));
    }
    _dateien[pfad] = (bytes: bytes, geaendert: _jetzt.subtract(Duration(days: tageAlt, hours: 1 + tageAlt)), id: id);
  }

  void _anlegen() {
    _datei('reglement-siedlung.pdf', 400);
    _datei('allgemein/hausordnung-siedlung.pdf', 200);
    _datei('allgemein/merkblatt-entsorgung-2026.pdf', 1);
    _datei('allgemein/protokolle-von-ausschusssitzungen/2026-10-14-protokoll-ausschuss.pdf', 40);
    _datei('allgemein/drivers/hp/treiber.inf', 300);
    _datei('allgemein/desktop.ini', 300);
    _datei('Scans/scan-2026-11-20.pdf', 8);
    _datei('stweg3/bewohner/Hausordnung STWEG 3.pdf', 90);
    _datei('stweg3/bewohner/schilder/waschküche-regeln.pdf', 3);
    _datei('stweg3/01-stammdaten/begruendung-stweg3.pdf', 900);
    _datei('stweg3/05-abrechnungen/jahresrechnung-2025.xlsx', 60);
    _datei('stweg3/06-protokolle/2026-05-12-protokoll-versammlung.pdf', 180);
    _datei('stweg3/06-protokolle/2026-11-25-protokoll-ausschuss.pdf', 2, text: 'Protokoll Ausschuss 25.11.2026 (Muster)');
    _datei('stweg3/06-protokolle/Einladung Versammlung März 2027.docx', 0);
    _datei('stweg3/99-kontaktdaten/kontaktliste-muster.xlsx', 30);
    _datei('stweg3/notizen.txt', 12, text: 'Muster-Notiz\nZweite Zeile');
    _datei('stweg5/06-protokolle/2026-04-02-protokoll.pdf', 200);
    _datei('projekte/dachsanierung/offerte-muster-ag.pdf', 20);
    _datei('archiv/mail-2025.eml', 365);
    _leer.add('stweg3/02-servicevertraege');
    _korb.add((
      id: 901,
      pfad: 'stweg3/06-protokolle/2026-11-25-protokoll-ausschuss.pdf',
      grund: 'ersetzt',
      bytes: musterPdf('Entwurf (Muster)'),
      wann: _jetzt.subtract(const Duration(days: 2, hours: 3)),
    ));
    _korb.add((id: 902, pfad: 'allgemein/alter-aushang.pdf', grund: 'geloescht', bytes: musterPdf('Alter Aushang'), wann: _jetzt.subtract(const Duration(days: 5))));
  }

  /// Tests: eine Datei kommt neu dazu (z. B. ueber Samba).
  void neueDatei(String pfad, {String? text}) {
    final id = 'N${(_naechsteId++).toString().padLeft(11, '0')}';
    _dateien[pfad] = (bytes: musterPdf(text ?? pfad.split('/').last), geaendert: _jetzt.add(Duration(minutes: 5 + _naechsteId)), id: id);
  }

  static String _typ(String name) {
    final e = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    return switch (e) {
      'pdf' => 'pdf',
      'png' || 'jpg' || 'jpeg' => 'bild',
      'docx' || 'xlsx' || 'pptx' || 'doc' || 'xls' || 'odt' => 'office',
      'txt' || 'csv' => 'text',
      'eml' => 'mail',
      'zip' => 'archiv',
      _ => 'andere',
    };
  }

  String _etag(({Uint8List bytes, DateTime geaendert, String id}) d) => '"${d.bytes.length}-${d.geaendert.millisecondsSinceEpoch}"';

  Map<String, dynamic> _eintrag(String p) {
    final d = _dateien[p]!;
    final name = p.split('/').last;
    final i = p.lastIndexOf('/');
    final top = p.split('/').first;
    final schreibt = schreiben(p);
    return {
      'name': name,
      'pfad': p,
      'ordner': i < 0 ? '' : p.substring(0, i),
      'groesse': d.bytes.length,
      'geaendert': d.geaendert.toIso8601String(),
      'typ': _typ(name),
      'etag': _etag(d),
      'id': d.id,
      'schreiben': schreibt,
      if (schreibt && (top == 'stweg3' || top == 'stweg5'))
        'nextcloud': 'https://nextcloud.example.org/apps/files/files?dir=${Uri.encodeQueryComponent('/${p.substring(0, i)}')}',
    };
  }

  static const _titel = {
    'allgemein': 'Allgemein',
    'Scans': 'Scans',
    'stweg3': 'STWEG 3 – Rosenweg 9',
    'stweg5': 'STWEG 5 – Rosenweg 5/6/8',
    'projekte': 'Projekte',
  };

  static const _vorlage = [
    {'name': '01-stammdaten', 'text': 'Stammdaten'},
    {'name': '02-servicevertraege', 'text': 'Serviceverträge'},
    {'name': '04-versicherungen', 'text': 'Versicherungen'},
    {'name': '05-abrechnungen', 'text': 'Abrechnungen'},
    {'name': '06-protokolle', 'text': 'Protokolle'},
    {'name': '99-kontaktdaten', 'text': 'Kontaktdaten'},
    {'name': 'bewohner', 'text': 'Für Bewohner und Mieter'},
  ];

  Map<String, dynamic> _ordner(String pfad, bool alles) {
    final vorne = pfad.isEmpty ? '' : '$pfad/';
    final unter = <String, ({int anzahl, DateTime geaendert})>{};
    final dateien = <Map<String, dynamic>>[];
    var aus = 0;
    for (final p in _dateien.keys) {
      if (!p.startsWith(vorne) || !lesen(p)) continue;
      final rest = p.substring(vorne.length);
      final i = rest.indexOf('/');
      if (!alles && _ausgeblendet(p)) {
        if (i < 0) aus++;
        continue;
      }
      if (i < 0) {
        dateien.add(_eintrag(p));
        continue;
      }
      final n = rest.substring(0, i);
      final u = unter[n];
      final g = _dateien[p]!.geaendert;
      unter[n] = (anzahl: (u?.anzahl ?? 0) + 1, geaendert: u == null || g.isAfter(u.geaendert) ? g : u.geaendert);
    }
    for (final o in _leer) {
      if (o.startsWith(vorne) && !o.substring(vorne.length).contains('/') && lesen('$o/x')) {
        unter.putIfAbsent(o.substring(vorne.length), () => (anzahl: 0, geaendert: _jetzt.subtract(const Duration(days: 50))));
      }
    }
    if (!alles && pfad == 'allgemein' && _dateien.keys.any((p) => p.startsWith('allgemein/drivers/'))) aus++;
    final schreibt = schreiben(pfad.isEmpty ? 'x' : '$pfad/x');
    final namen = unter.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    dateien.sort((a, b) => '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()));
    return {
      'pfad': pfad,
      'darf': {'lesen': true, 'schreiben': schreibt},
      'ordner': [
        for (final n in namen)
          {
            'name': n,
            'pfad': '$vorne$n',
            if (pfad.isEmpty && _titel[n] != null) 'titel': _titel[n],
            'anzahl': unter[n]!.anzahl,
            'geaendert': unter[n]!.geaendert.toIso8601String(),
            'schreiben': schreiben('$vorne$n/x'),
          },
      ],
      'dateien': dateien,
      'ausgeblendet': aus,
      if (schreibt && pfad == 'stweg3') 'nextcloud': 'https://nextcloud.example.org/apps/files/files?dir=%2Fstweg3',
      if (schreibt && pfad == 'stweg3') 'vorlage': _vorlage,
    };
  }

  static String _form(String s) =>
      s.toLowerCase().replaceAll('ä', 'ae').replaceAll('ö', 'oe').replaceAll('ü', 'ue').replaceAll(RegExp(r'[_\-./]+'), ' ');

  @override
  Future<ApiAntwort> senden(String methode, String pfad, {Object? koerper}) async {
    anfragen.add((methode: methode, pfad: pfad, koerper: koerper));
    final z = erzwungen.remove('$methode $pfad');
    if (z != null) return z;
    final u = Uri.parse('http://attrappe$pfad');
    final q = u.queryParameters;
    final weg = Uri.decodeComponent(u.path);
    final k = koerper is Map ? koerper : const <String, Object?>{};
    switch ((methode, u.path)) {
      case ('GET', '/api/auth/me'):
        return (
          status: 200,
          json: {
            'user': {
              'id': 7,
              'username': 'erika.muster',
              'name': 'Erika Muster',
              'email': 'erika.muster@example.org',
              'groups': gruppen,
              'permissions': {if (projekte != 'none') 'projekte': projekte, if (_schreibtIrgendwo) 'dokumente': 'write'},
            },
          },
        );
      case ('GET', '/api/documents-rechte'):
        return (
          status: 200,
          json: {
            'schreiben': _schreibtIrgendwo,
            'ziele': _tp
                ? ['']
                : [
                    if (_ausschuss3) ...['allgemein', 'stweg3'],
                    if (_ausschuss3 || (_verwaltung && projekte == 'write')) 'projekte/dachsanierung',
                  ],
            'technik': _tp,
            'papierkorb_tage': 30,
            'namensschema': 'JJJJ-MM-TT-typ-beschreibung (z. B. 2026-11-28-protokoll-versammlung.pdf)',
            'endungen': ['pdf', 'png', 'jpg', 'jpeg', 'txt', 'csv', 'docx', 'xlsx', 'pptx', 'odt', 'ods', 'zip'],
          },
        );
      case ('GET', '/api/documents-ordner'):
        final p = q['path'] ?? '';
        if (p.isNotEmpty && !lesen('$p/x') && !_dateien.keys.any((d) => d.startsWith('$p/') && lesen(d))) {
          return (status: 403, json: {'error': 'Kein Zugriff auf diesen Ordner'});
        }
        return (status: 200, json: _ordner(p, _tp && q['alles'] == '1'));
      case ('GET', '/api/documents-suche'):
        final w = _form(q['q'] ?? '').split(' ').where((x) => x.isNotEmpty).toList();
        final alles = _tp && q['alles'] == '1';
        final treffer = [
          for (final p in _dateien.keys)
            if (w.isNotEmpty && w.every(_form(p).contains) && lesen(p) && (alles || !_ausgeblendet(p))) {'art': 'datei', ..._eintrag(p)},
        ];
        return (status: 200, json: {'q': q['q'], 'treffer': treffer, 'mehr': false, 'art': 'name'});
      case ('GET', '/api/documents-neu'):
        final seit = int.tryParse(q['seit'] ?? '');
        final ordner = (q['ordner'] ?? '').split(',').where((o) => o.isNotEmpty).toList();
        final liste = <String>[
          if (seit != null)
            for (final e in _dateien.entries)
              if (e.value.geaendert.millisecondsSinceEpoch > seit &&
                  lesen(e.key) &&
                  !_ausgeblendet(e.key) &&
                  (ordner.isEmpty || ordner.any((o) => e.key.startsWith('$o/'))))
                e.key,
        ]..sort((a, b) => _dateien[b]!.geaendert.compareTo(_dateien[a]!.geaendert));
        // Stand wie der Server: Zeit des Verzeichnisses (nach allen Aenderungen)
        final stand = _dateien.values.map((d) => d.geaendert).fold(_jetzt, (a, b) => b.isAfter(a) ? b : a);
        return (status: 200, json: {'dateien': [for (final p in liste) _eintrag(p)], 'mehr': false, 'stand': stand.toIso8601String()});
      case ('GET', '/api/documents-fassungen'):
        final p = q['path'] ?? '';
        if (!lesen(p)) return (status: 403, json: {'error': 'Kein Zugriff auf dieses Dokument'});
        return (
          status: 200,
          json: {
            'fassungen': [
              for (final x in _korb)
                if (x.pfad == p && x.grund == 'ersetzt')
                  {
                    'id': x.id,
                    'groesse': x.bytes.length,
                    'ersetzt_am': x.wann.toIso8601String(),
                    'ersetzt_von': 'Erika Muster',
                    'endgueltig_am': x.wann.add(const Duration(days: 30)).toIso8601String(),
                  },
            ],
            'wiederherstellen': schreiben(p),
            'tage': 30,
          },
        );
      case ('GET', '/api/documents-papierkorb'):
        if (!_schreibtIrgendwo) return (status: 403, json: {'error': 'Nur Technik, Präsident, Ausschuss und Verwaltung dürfen Dokumente verwalten'});
        return (
          status: 200,
          json: {
            'eintraege': [
              for (final x in _korb)
                if (schreiben(x.pfad))
                  {
                    'id': x.id,
                    'pfad': x.pfad,
                    'grund': x.grund,
                    'groesse': x.bytes.length,
                    'geloescht_name': 'Erika Muster',
                    'geloescht_am': x.wann.toIso8601String(),
                    'endgueltig_am': x.wann.add(const Duration(days: 30)).toIso8601String(),
                  },
            ],
            'tage': 30,
          },
        );
      case ('POST', '/api/documents/folder'):
        final p = '${k['parent']}/${k['name']}';
        if (!schreiben('$p/x')) return (status: 403, json: {'error': 'Kein Schreibzugriff'});
        _leer.add(p);
        return (status: 200, json: {'success': true, 'path': p});
      case ('POST', '/api/documents/move'):
        final von = '${k['from']}', nach = '${k['to']}';
        if (!schreiben(von) || !schreiben(nach)) return (status: 403, json: {'error': 'Kein Schreibzugriff'});
        if (_dateien.containsKey(nach)) return (status: 409, json: {'error': 'Zieldatei existiert bereits'});
        final d = _dateien.remove(von);
        if (d == null) return (status: 404, json: {'error': 'Quelldatei nicht gefunden'});
        _dateien[nach] = d;
        return (status: 200, json: {'success': true, 'from': von, 'to': nach});
    }
    if (methode == 'GET' && weg.startsWith('/api/documents-kennung/')) {
      final id = weg.substring('/api/documents-kennung/'.length);
      final p = _dateien.entries.where((e) => e.value.id == id).map((e) => e.key).firstOrNull;
      if (p == null || !lesen(p)) return (status: 404, json: {'error': 'Dokument nicht gefunden'});
      return (status: 200, json: _eintrag(p));
    }
    if (methode == 'POST' && weg.startsWith('/api/documents-papierkorb/') && weg.endsWith('/wiederherstellen')) {
      final id = int.tryParse(weg.split('/')[3]);
      final x = _korb.where((e) => e.id == id).firstOrNull;
      if (x == null || !schreiben(x.pfad)) return (status: 404, json: {'error': 'Nicht im Papierkorb'});
      _korb.remove(x);
      var ziel = x.pfad;
      if (_dateien.containsKey(ziel)) {
        final i = ziel.lastIndexOf('.');
        ziel = '${ziel.substring(0, i)}-wiederhergestellt${ziel.substring(i)}';
      }
      _dateien[ziel] = (bytes: x.bytes, geaendert: _jetzt, id: 'W${(_naechsteId++).toString().padLeft(11, '0')}');
      return (status: 200, json: {'success': true, 'path': ziel, 'umbenannt': ziel != x.pfad});
    }
    if (methode == 'DELETE' && weg.startsWith('/api/documents/')) {
      final p = weg.substring('/api/documents/'.length);
      if (!schreiben(p)) return (status: 403, json: {'error': 'Kein Schreibzugriff auf diesen Ordner'});
      final d = _dateien.remove(p);
      if (d == null) return (status: 404, json: {'error': 'Dokument nicht gefunden'});
      _korb.insert(0, (id: 950 + _korb.length, pfad: p, grund: 'geloescht', bytes: d.bytes, wann: _jetzt));
      return (status: 200, json: {'success': true, 'papierkorb': true, 'id': 950, 'tage': 30});
    }
    return (status: 404, json: {'error': 'Nicht gefunden: $methode $pfad'});
  }

  // ─── DateiTransfer ─────────────────────────────────────────────────
  @override
  Future<DateiDaten> laden(String pfad, {String? name, Fortschritt? fortschritt}) async {
    anfragen.add((methode: 'GET', pfad: pfad, koerper: null));
    final u = Uri.parse('http://attrappe$pfad');
    final weg = Uri.decodeComponent(u.path);
    if (u.path == '/api/documents-preview') {
      final p = u.queryParameters['path'] ?? '';
      if (!lesen(p) || !_dateien.containsKey(p)) throw ApiFehler(404, 'Dokument nicht gefunden');
      return DateiDaten(name: 'preview.pdf', bytes: musterPdf('Vorschau: ${p.split('/').last}'), typ: 'application/pdf');
    }
    if (weg.startsWith('/api/documents-fassungen/')) {
      final id = int.tryParse(weg.split('/')[3]);
      final x = _korb.where((e) => e.id == id).firstOrNull;
      if (x == null || !lesen(x.pfad)) throw ApiFehler(404, 'Fassung nicht gefunden');
      return DateiDaten(name: x.pfad.split('/').last, bytes: x.bytes);
    }
    final p = weg.substring('/api/documents/'.length);
    final d = _dateien[p];
    if (d == null || !lesen(p)) throw ApiFehler(404, 'Dokument nicht gefunden');
    fortschritt?.call(d.bytes.length, d.bytes.length);
    return DateiDaten(name: name ?? p.split('/').last, bytes: d.bytes);
  }

  @override
  Future<Object?> hochladen(String pfad, DateiDaten datei, {Map<String, String> kopf = const {}, Fortschritt? fortschritt}) async {
    anfragen.add((methode: 'PUT', pfad: pfad, koerper: kopf));
    final p = Uri.decodeComponent(Uri.parse('http://attrappe$pfad').path).substring('/api/documents/'.length);
    if (!schreiben(p)) throw KeineBerechtigung('Kein Schreibzugriff auf diesen Ordner');
    final alt = _dateien[p];
    if (kopf['If-None-Match'] == '*' && alt != null) {
      throw ApiFehler(412, 'Datei mit diesem Namen gibt es schon', {'error': 'Datei mit diesem Namen gibt es schon', 'path': p, 'vorhanden': true});
    }
    final wenn = kopf['If-Match'];
    if (wenn != null && alt != null && wenn != _etag(alt)) {
      throw ApiFehler(412, 'Die Datei wurde inzwischen geändert.', {'error': 'Die Datei wurde inzwischen geändert.', 'geaendert': true});
    }
    if (alt != null) _korb.insert(0, (id: 960 + _korb.length, pfad: p, grund: 'ersetzt', bytes: alt.bytes, wann: _jetzt));
    hochgeladen[p] = kopf;
    final id = alt?.id ?? 'H${(_naechsteId++).toString().padLeft(11, '0')}';
    _dateien[p] = (bytes: datei.bytes, geaendert: _jetzt.add(const Duration(minutes: 1)), id: id);
    fortschritt?.call(datei.groesse, datei.groesse);
    return {'success': true, 'path': p, 'ersetzt': alt != null, 'id': id, 'name': p.split('/').last};
  }
}

/// Kleinstes gueltiges PDF mit einer Zeile Text.
Uint8List musterPdf(String text) {
  final t = text.replaceAll(RegExp(r'[()\\]'), '').replaceAll(RegExp(r'[^\x20-\x7e]'), '?');
  final inhalt = 'BT /F1 20 Tf 60 760 Td ($t) Tj ET';
  final objekte = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${inhalt.length} >>\nstream\n$inhalt\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  final s = StringBuffer('%PDF-1.4\n');
  final stellen = <int>[];
  for (var i = 0; i < objekte.length; i++) {
    stellen.add(s.length);
    s.write('${i + 1} 0 obj\n${objekte[i]}\nendobj\n');
  }
  final xref = s.length;
  s.write('xref\n0 ${objekte.length + 1}\n0000000000 65535 f \n');
  for (final o in stellen) {
    s.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  s.write('trailer\n<< /Size ${objekte.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(s.toString()));
}

/// 1×1-PNG (grau).
final _musterPng = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==');
