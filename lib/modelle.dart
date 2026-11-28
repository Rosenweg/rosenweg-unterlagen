// SPDX-License-Identifier: GPL-3.0-or-later
/// Was die API (`/api/documents-…`, Website api/lib/unterlagen.js) liefert.
library;

DateTime? _zeit(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
String? _text(Object? v) => v is String && v.isNotEmpty ? v : null;
int _zahl(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Ordnerpfad ohne den letzten Teil ('' = oberste Ebene).
String elternVon(String pfad) {
  final i = pfad.lastIndexOf('/');
  return i < 0 ? '' : pfad.substring(0, i);
}

/// Projekt-Kuerzel, wenn der Pfad in `projekte/<slug>/…` liegt.
String? projektVon(String pfad) {
  final t = pfad.split('/');
  return t.length >= 2 && t[0] == 'projekte' && t[1].isNotEmpty ? t[1] : null;
}

/// Eine Datei der Ablage.
class Datei {
  const Datei({
    required this.name,
    required this.pfad,
    this.groesse = 0,
    this.geaendert,
    this.typ = 'andere',
    this.etag,
    this.id,
    this.schreiben = false,
    this.nextcloud,
  });

  factory Datei.aus(Map<String, dynamic> j) {
    final pfad = '${j['pfad'] ?? ''}';
    return Datei(
      name: _text(j['name']) ?? pfad.split('/').last,
      pfad: pfad,
      groesse: _zahl(j['groesse']),
      geaendert: _zeit(j['geaendert']),
      typ: _text(j['typ']) ?? 'andere',
      etag: _text(j['etag']),
      id: _text(j['id']),
      schreiben: j['schreiben'] == true,
      nextcloud: _text(j['nextcloud']),
    );
  }

  final String name;
  final String pfad;
  final int groesse;
  final DateTime? geaendert;

  /// pdf | bild | office | text | mail | archiv | andere
  final String typ;
  final String? etag;

  /// Stabile Kennung (bleibt beim Umbenennen und Verschieben).
  final String? id;
  final bool schreiben;

  /// „In Nextcloud bearbeiten“ (nur wo die Nextcloud den Ordner einbindet und man schreiben darf).
  final String? nextcloud;

  String get ordner => elternVon(pfad);
  String? get projekt => projektVon(pfad);
  String get endung => name.contains('.') ? name.split('.').last.toLowerCase() : '';

  /// Zeigt die App die Datei selbst an (sonst nur Teilen/Herunterladen)?
  bool get ansehbar => typ == 'pdf' || typ == 'bild' || typ == 'office' || typ == 'text';

  Map<String, dynamic> alsJson() => {
        'name': name,
        'pfad': pfad,
        'groesse': groesse,
        'geaendert': geaendert?.toUtc().toIso8601String(),
        'typ': typ,
        'etag': etag,
        'id': id,
      };
}

/// Ein Unterordner (eine Ebene).
class Ordner {
  const Ordner({required this.name, required this.pfad, this.titel, this.anzahl = 0, this.geaendert, this.schreiben = false, this.nextcloud});

  factory Ordner.aus(Map<String, dynamic> j) => Ordner(
        name: '${j['name'] ?? ''}',
        pfad: '${j['pfad'] ?? ''}',
        titel: _text(j['titel']),
        anzahl: _zahl(j['anzahl']),
        geaendert: _zeit(j['geaendert']),
        schreiben: j['schreiben'] == true,
        nextcloud: _text(j['nextcloud']),
      );

  final String name;
  final String pfad;

  /// Bezeichnung der obersten Ordner („STWEG 3 – Rosenweg 9“).
  final String? titel;
  final int anzahl;
  final DateTime? geaendert;
  final bool schreiben;
  final String? nextcloud;

  String get anzeige => titel ?? name;
  String? get projekt => projektVon('$pfad/x');
}

/// Vorschlag aus der Nummern-Vorlage je STWEG.
class VorlageOrdner {
  const VorlageOrdner(this.name, this.text);
  final String name;
  final String text;
}

/// Inhalt eines Ordners.
class OrdnerInhalt {
  const OrdnerInhalt({
    required this.pfad,
    this.schreiben = false,
    this.ordner = const [],
    this.dateien = const [],
    this.ausgeblendet = 0,
    this.nextcloud,
    this.vorlage = const [],
  });

  factory OrdnerInhalt.aus(Map<String, dynamic> j) => OrdnerInhalt(
        pfad: '${j['pfad'] ?? ''}',
        schreiben: (j['darf'] is Map) && (j['darf'] as Map)['schreiben'] == true,
        ordner: [for (final o in (j['ordner'] as List? ?? const [])) if (o is Map<String, dynamic>) Ordner.aus(o)],
        dateien: [for (final d in (j['dateien'] as List? ?? const [])) if (d is Map<String, dynamic>) Datei.aus(d)],
        ausgeblendet: _zahl(j['ausgeblendet']),
        nextcloud: _text(j['nextcloud']),
        vorlage: [
          for (final v in (j['vorlage'] as List? ?? const []))
            if (v is Map) VorlageOrdner('${v['name']}', '${v['text'] ?? ''}'),
        ],
      );

  final String pfad;
  final bool schreiben;
  final List<Ordner> ordner;
  final List<Datei> dateien;
  final int ausgeblendet;
  final String? nextcloud;
  final List<VorlageOrdner> vorlage;

  String? get projekt => projektVon('$pfad/x');
}

/// Wo darf ich schreiben (`/api/documents-rechte`)?
class Schreibrechte {
  const Schreibrechte({
    this.schreiben = false,
    this.ziele = const [],
    this.technik = false,
    this.papierkorbTage = 30,
    this.namensschema = '',
    this.endungen = const {},
  });

  factory Schreibrechte.aus(Map<String, dynamic> j) => Schreibrechte(
        schreiben: j['schreiben'] == true,
        ziele: [for (final z in (j['ziele'] as List? ?? const [])) '$z'],
        technik: j['technik'] == true,
        papierkorbTage: j['papierkorb_tage'] is num ? (j['papierkorb_tage'] as num).toInt() : 30,
        namensschema: '${j['namensschema'] ?? ''}',
        endungen: {for (final e in (j['endungen'] as List? ?? const [])) '$e'.toLowerCase()},
      );

  final bool schreiben;

  /// Oberste beschreibbare Ordner ('' = ueberall: Technik/Praesident).
  final List<String> ziele;
  final bool technik;
  final int papierkorbTage;
  final String namensschema;
  final Set<String> endungen;

  /// Schreibt die Person irgendwo ausserhalb der Projektordner? (In
  /// Projektordnern schreibt man in Rosenweg Projekte, Entscheid E8.)
  bool get ablegen => ziele.any((z) => !z.startsWith('projekte/'));
}

/// Frühere Fassung einer Datei (beim Ersetzen in den Papierkorb gelegt).
class Fassung {
  const Fassung({required this.id, this.groesse = 0, this.ersetztAm, this.ersetztVon, this.endgueltigAm});

  factory Fassung.aus(Map<String, dynamic> j) => Fassung(
        id: _zahl(j['id']),
        groesse: _zahl(j['groesse']),
        ersetztAm: _zeit(j['ersetzt_am']),
        ersetztVon: _text(j['ersetzt_von']),
        endgueltigAm: _zeit(j['endgueltig_am']),
      );

  final int id;
  final int groesse;
  final DateTime? ersetztAm;
  final String? ersetztVon;
  final DateTime? endgueltigAm;
}

/// Eintrag im Papierkorb.
class PapierkorbEintrag {
  const PapierkorbEintrag({required this.id, required this.pfad, this.grund = 'geloescht', this.groesse = 0, this.wann, this.wer, this.endgueltigAm});

  factory PapierkorbEintrag.aus(Map<String, dynamic> j) => PapierkorbEintrag(
        id: _zahl(j['id']),
        pfad: '${j['pfad'] ?? ''}',
        grund: '${j['grund'] ?? 'geloescht'}',
        groesse: _zahl(j['groesse']),
        wann: _zeit(j['geloescht_am']),
        wer: _text(j['geloescht_name']) ?? _text(j['geloescht_von']),
        endgueltigAm: _zeit(j['endgueltig_am']),
      );

  final int id;
  final String pfad;

  /// geloescht | ersetzt
  final String grund;
  final int groesse;
  final DateTime? wann;
  final String? wer;
  final DateTime? endgueltigAm;

  String get name => pfad.split('/').last;
}

/// `28.11.2026`
String tagText(DateTime? d) {
  if (d == null) return '';
  String z(int n) => n.toString().padLeft(2, '0');
  return '${z(d.day)}.${z(d.month)}.${d.year}';
}

/// `28.11.2026, 14:05`
String zeitpunktText(DateTime? d) {
  if (d == null) return '';
  String z(int n) => n.toString().padLeft(2, '0');
  return '${tagText(d)}, ${z(d.hour)}:${z(d.minute)}';
}
