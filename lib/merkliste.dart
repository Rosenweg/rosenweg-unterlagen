// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'modelle.dart';

/// Gemerkte Dateien zum Lesen ohne Netz (Entscheid E4 28.11.2026): nur
/// einzelne Dateien, nur auf eigenen Geraeten – nie auf geteilten Telefonen
/// oder Stationen. Mit Stand-Datum. Beim Abmelden wird alles geloescht.
///
/// Inhalt im Ordner fuer App-Daten (`gemerkt/`), Liste in [AppSpeicher].
class Merkliste extends ChangeNotifier {
  Merkliste({required this.speicher, Directory? ordner, this.nurImSpeicher = false}) : _ordner = ordner; // ignore: prefer_initializing_formals

  final AppSpeicher speicher;
  Directory? _ordner;

  /// Tests und Attrappe: Inhalt nur im Speicher.
  final bool nurImSpeicher;
  final _imSpeicher = <String, Uint8List>{};

  static const _schluessel = 'gemerkt';
  List<GemerkteDatei> _liste = [];
  bool _geladen = false;

  List<GemerkteDatei> get liste => List.unmodifiable(_liste);

  Future<void> laden() async {
    if (_geladen) return;
    final roh = await speicher.lesen(_schluessel);
    _liste = [for (final e in (roh is List ? roh : const [])) if (e is Map) GemerkteDatei.aus(Map<String, dynamic>.from(e))];
    _geladen = true;
    notifyListeners();
  }

  GemerkteDatei? fuer(Datei d) => _liste.where((g) => g.schluessel == _schluesselVon(d)).firstOrNull;
  bool gemerkt(Datei d) => fuer(d) != null;

  static String _schluesselVon(Datei d) => d.id ?? d.pfad;

  Future<Directory> _verzeichnis() async {
    final o = _ordner ??= Directory('${(await getApplicationSupportDirectory()).path}/gemerkt');
    if (!o.existsSync()) await o.create(recursive: true);
    return o;
  }

  static String _dateiname(String schluessel) => schluessel.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  /// Merken (oder auffrischen) mit dem geladenen Inhalt.
  Future<void> merken(Datei d, DateiDaten inhalt) async {
    await laden();
    final k = _schluesselVon(d);
    if (nurImSpeicher) {
      _imSpeicher[k] = inhalt.bytes;
    } else {
      await File('${(await _verzeichnis()).path}/${_dateiname(k)}').writeAsBytes(inhalt.bytes, flush: true);
    }
    _liste
      ..removeWhere((g) => g.schluessel == k)
      ..add(GemerkteDatei(datei: d, gespeichertAm: DateTime.now(), typ: inhalt.typ));
    _liste.sort((a, b) => a.datei.name.toLowerCase().compareTo(b.datei.name.toLowerCase()));
    await _sichern();
  }

  Future<void> vergessen(Datei d) async {
    await laden();
    final k = _schluesselVon(d);
    _imSpeicher.remove(k);
    if (!nurImSpeicher) {
      final f = File('${(await _verzeichnis()).path}/${_dateiname(k)}');
      if (f.existsSync()) await f.delete();
    }
    _liste.removeWhere((g) => g.schluessel == k);
    await _sichern();
  }

  /// Gemerkter Inhalt (ohne Netz) oder null.
  Future<DateiDaten?> inhalt(Datei d) async {
    final g = fuer(d);
    if (g == null) return null;
    final Uint8List? b;
    if (nurImSpeicher) {
      b = _imSpeicher[g.schluessel];
    } else {
      final f = File('${(await _verzeichnis()).path}/${_dateiname(g.schluessel)}');
      b = f.existsSync() ? await f.readAsBytes() : null;
    }
    return b == null ? null : DateiDaten(name: g.datei.name, bytes: b, typ: g.typ);
  }

  /// Alles weg (Abmelden).
  Future<void> leeren() async {
    _imSpeicher.clear();
    if (!nurImSpeicher) {
      try {
        final o = await _verzeichnis();
        if (o.existsSync()) await o.delete(recursive: true);
      } catch (e) {
        Protokoll.schreiben('Gemerkte Dateien löschen', e);
      }
    }
    _liste = [];
    await _sichern();
  }

  Future<void> _sichern() async {
    await speicher.schreiben(_schluessel, [for (final g in _liste) g.alsJson()]);
    notifyListeners();
  }
}

class GemerkteDatei {
  const GemerkteDatei({required this.datei, required this.gespeichertAm, this.typ});

  factory GemerkteDatei.aus(Map<String, dynamic> j) => GemerkteDatei(
        datei: Datei.aus(Map<String, dynamic>.from(j['datei'] as Map? ?? const {})),
        gespeichertAm: DateTime.tryParse('${j['gespeichert_am']}')?.toLocal() ?? DateTime.now(),
        typ: j['typ'] as String?,
      );

  final Datei datei;
  final DateTime gespeichertAm;
  final String? typ;

  String get schluessel => datei.id ?? datei.pfad;

  Map<String, dynamic> alsJson() => {
        'datei': datei.alsJson(),
        'gespeichert_am': gespeichertAm.toUtc().toIso8601String(),
        'typ': typ,
      };
}
