// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'merkliste.dart';
import 'modelle.dart';
import 'unterlagen_api.dart';

/// Schluessel im Speicher der Oberflaeche (die Abfrage im Hintergrund liest
/// [schluesselBenachrichtigen] mit, schreibt aber nie hinein).
const schluesselBenachrichtigen = 'benachrichtigen';
const _schluesselGeoeffnet = 'zuletzt_geoeffnet';

/// Wie lange „Neu“ auf geteilten Telefonen zurueckschaut (dort merkt sich
/// die App nichts, also auch nicht das letzte Oeffnen).
const neuOhneMerken = Duration(days: 30);

/// Gemeinsamer Stand der App.
class UnterlagenStand extends ChangeNotifier {
  UnterlagenStand(this.sitzung, {DateiTransfer? transfer, AppSpeicher? speicher, bool? station, Merkliste? merkliste})
      : api = UnterlagenApi(sitzung, transfer: transfer),
        _speicher = speicher, // ignore: prefer_initializing_formals
        _nurImSpeicher = speicher != null,
        _station = station, // ignore: prefer_initializing_formals
        _merkliste = merkliste; // ignore: prefer_initializing_formals

  final RosenwegSitzung sitzung;
  final UnterlagenApi api;
  AppSpeicher? _speicher;

  /// Speicher von aussen (Tests, Attrappe): gemerkte Dateien nur im Speicher.
  final bool _nurImSpeicher;
  final bool? _station;
  Merkliste? _merkliste;

  Schreibrechte rechte = const Schreibrechte();
  Object? fehler;

  /// Ab wann gilt eine Datei als neu (letztes Oeffnen der App).
  DateTime? schwelle;
  List<Datei> neu = const [];
  bool neuMehr = false;

  /// Ordner, fuer die es eine Benachrichtigung gibt (eigene Geraete).
  Set<String> benachrichtigen = {};

  /// Technik/Praesident: auch Druckertreiber, .DS_Store, desktop.ini zeigen.
  bool allesZeigen = false;

  /// Zaehlt Aenderungen in der Ablage (Hochladen, Loeschen …): offene
  /// Ordnerseiten laden dann neu.
  final geaendert = ValueNotifier<int>(0);

  /// Geteiltes Telefon (dieselben Rechte wie am eigenen Geraet; beim Abmelden
  /// raeumt Rosenweg Geraet die App-Daten weg).
  bool get geteilt => sitzung.geteiltesTelefon;
  bool get station => _station ?? RosenwegStation.erkannt;

  /// Telefon oder eigenes Geraet (keine Station): Merken (offline), Teilen (E4).
  bool get eigenesGeraet => !station;

  /// Benachrichtigungen: nicht auf geteilten Telefonen und Stationen (E5);
  /// dort wechselt die Person, das bleibt eine offene Frage.
  bool get benachrichtigenMoeglich => !geteilt && !station;

  /// Schreiben ueberhaupt anbieten? Die API entscheidet je Ordner.
  bool get schreibenMoeglich => rechte.schreiben;

  Merkliste? get merkliste => eigenesGeraet ? _merkliste : null;

  Future<AppSpeicher> _sp() async => _speicher ??= await AppSpeicher.app();

  /// Beim Start: Rechte, Merkliste, Schwelle fuer „Neu“, gewaehlte Ordner.
  Future<void> starten() async {
    if (!geteilt) {
      final sp = await _sp();
      final email = sitzung.stand.email ?? '';
      final vorher = await sp.lesen('$_schluesselGeoeffnet:$email');
      schwelle = vorher is int ? DateTime.fromMillisecondsSinceEpoch(vorher) : null;
      await sp.schreiben('$_schluesselGeoeffnet:$email', DateTime.now().millisecondsSinceEpoch);
      final b = await sp.lesen(schluesselBenachrichtigen);
      benachrichtigen = {for (final o in (b is List ? b : const [])) '$o'};
    } else {
      schwelle = DateTime.now().subtract(neuOhneMerken);
    }
    if (eigenesGeraet) {
      final sp = await _sp();
      _merkliste ??= Merkliste(speicher: sp, nurImSpeicher: _nurImSpeicher);
      await _merkliste!.laden();
    }
    await laden();
  }

  Future<void> laden() async {
    fehler = null;
    try {
      rechte = await api.rechte();
      await neuLaden();
    } catch (e) {
      fehler = e;
      Protokoll.schreiben('Unterlagen laden', e);
    }
    notifyListeners();
  }

  /// Neue Dateien seit dem letzten Oeffnen (beim allerersten Mal: keine).
  Future<void> neuLaden() async {
    final s = schwelle;
    if (s == null) {
      neu = const [];
      neuMehr = false;
    } else {
      final r = await api.neu(seit: s);
      neu = r.dateien;
      neuMehr = r.mehr;
    }
    notifyListeners();
  }

  bool istNeu(Datei d) {
    final s = schwelle;
    return s != null && d.geaendert != null && d.geaendert!.isAfter(s);
  }

  Future<void> benachrichtigenSetzen(String ordner, bool an) async {
    if (!benachrichtigenMoeglich) return;
    final neuSet = {...benachrichtigen};
    an ? neuSet.add(ordner) : neuSet.remove(ordner);
    benachrichtigen = neuSet;
    await (await _sp()).schreiben(schluesselBenachrichtigen, (neuSet.toList()..sort()));
    notifyListeners();
  }

  void allesZeigenSetzen(bool an) {
    allesZeigen = an;
    notifyListeners();
    geaendert.value++;
  }

  /// Nach Hochladen, Loeschen, Verschieben …
  void hatGeaendert() {
    geaendert.value++;
    neuLaden().catchError((Object e) => Protokoll.schreiben('Neu laden', e));
  }

  /// Abmelden: gemerkte Dateien und Einstellungen weg.
  Future<void> abmelden() async {
    try {
      await _merkliste?.leeren();
      final sp = await _sp();
      await sp.schreiben(schluesselBenachrichtigen, null);
    } catch (e) {
      Protokoll.schreiben('Abmelden aufräumen', e);
    }
  }

  @override
  void dispose() {
    geaendert.dispose();
    super.dispose();
  }
}
