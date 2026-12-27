// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../abfrage.dart';
import '../app.dart';
import '../modelle.dart';
import '../stand.dart';
import '../unterlagen_api.dart';
import '../verweis.dart';
import 'einstellungen.dart';
import 'listen.dart';
import 'ordner.dart';

/// Die App nach der Anmeldung. Bereiche – auf dem Handy unten, am Computer
/// links:
///
///  * Ablage: die Ordner, die die Person sehen darf (Allgemein, Scans, ihre
///    STWEG, Projekte lesend), mit Datum, „Neu“ und Vorschau
///  * Neu: was seit dem letzten Oeffnen dazukam oder sich aenderte
///  * Suche: nach Name und Ordner
///  * Gemerkt: Dateien fuer ohne Netz (eigene Geraete und geteilte Telefone)
///  * Papierkorb: wer irgendwo ablegen darf
///
/// Farbe (basis#36): rot alle, blau wer irgendwo schreiben darf (Recht
/// „dokumente“ = write aus /api/auth/me), gruen Technik/Praesident.
class Haupt extends StatefulWidget {
  const Haupt({super.key, required this.sitzung, this.hintergrund, this.transfer, this.station, this.speicher});
  final RosenwegSitzung sitzung;

  /// Abfrage im Hintergrund beim System anmelden (main.dart); null = nicht.
  final Future<void> Function()? hintergrund;

  /// Dateien (Attrappe, Tests); null = ueber die API.
  final DateiTransfer? transfer;

  /// Tests: Station vortaeuschen; null = erkennen.
  final bool? station;

  /// Tests: Speicher im Speicher.
  final AppSpeicher? speicher;

  @override
  State<Haupt> createState() => _HauptState();
}

class _HauptState extends State<Haupt> {
  late final stand = UnterlagenStand(widget.sitzung, transfer: widget.transfer, station: widget.station, speicher: widget.speicher);
  final _abos = <StreamSubscription<Object>>[];
  int _bereich = 0;
  int _sprung = 0;
  bool _gestartet = false;

  void Function()? _abmeldenAbmelden;

  @override
  void initState() {
    super.initState();
    // Abmelden (Konto-Menue oder Einstellungen): gemerkte Dateien und
    // Benachrichtigungen auf diesem Geraet loeschen, Abfrage im Hintergrund abmelden
    // (nicht in der Vorfuehrung: die echten Dateien und die Anmeldung beim System bleiben)
    if (!vorfuehrungLaeuft) {
      _abmeldenAbmelden = widget.sitzung.vorAbmelden(() async {
        await stand.abmelden();
        await HintergrundAbfrage.abmelden(widget.sitzung.app);
      });
    }
    // Meldung (Push) bei offener App: neu laden
    neueDaten.addListener(_neueDaten);
    stand.starten().whenComplete(() {
      if (mounted) setState(() => _gestartet = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _verweiseUndMeldungen());
  }

  Future<void> _verweiseUndMeldungen() async {
    try {
      _abos.add(AppVerweise.strom.listen((u) => _ziel(u), onError: (Object e) => Protokoll.schreiben('App-Links', e)));
    } catch (e) {
      Protokoll.schreiben('App-Links', e);
    }
    try {
      await Benachrichtigung.einrichten(widget.sitzung.app);
      _abos.add(Benachrichtigung.angetippt.listen((z) => _ziel(z)));
      final z = await Benachrichtigung.startZiel();
      if (z != null) await _ziel(z);
      if (stand.geteilt || vorfuehrungLaeuft) return;
      await widget.hintergrund?.call();
    } catch (e) {
      Protokoll.schreiben('Benachrichtigungen', e);
    }
  }

  void _zeigeBereich(int i) => setState(() {
        _bereich = i;
        _sprung++;
      });

  /// Link (rosenweg://unterlagen/…) oder Ziel einer Benachrichtigung.
  Future<void> _ziel(Object roh) async {
    final v = verweisLesen(roh);
    if (v == null || !mounted) return;
    switch (v) {
      case NeuVerweis():
        await stand.neuLaden();
        _zeigeBereich(1);
      case OrdnerVerweis(:final pfad):
        _zeigeBereich(0);
        if (pfad.isNotEmpty) await ordnerZeigen(context, stand, pfad);
      case DateiVerweis(:final id, :final pfad):
        Datei? d;
        try {
          d = id != null ? await stand.api.kennung(id) : (pfad != null ? await _dateiAusPfad(pfad) : null);
        } catch (e) {
          Protokoll.schreiben('Verweis $roh', e);
        }
        if (!mounted) return;
        if (d == null) {
          zeigeMeldung(context, 'Diese Unterlage gibt es nicht mehr, oder Sie dürfen sie nicht sehen.', fehler: true);
          return;
        }
        await dateiZeigen(context, stand, d);
    }
  }

  Future<Datei?> _dateiAusPfad(String pfad) async {
    final i = await stand.api.ordner(elternVon(pfad));
    return i.dateien.where((d) => d.pfad == pfad).firstOrNull;
  }

  void _neueDaten() {
    if (!mounted || !_gestartet || vorfuehrungLaeuft) return;
    stand.laden().whenComplete(() => stand.geaendert.value++); // offene Ordner laden neu
  }

  Future<void> _nachfragen() async {
    if (!_gestartet) return;
    await stand.laden();
    // Am Computer fragt kein System im Hintergrund: solange die App laeuft
    if (!HintergrundAbfrage.vomSystem && !vorfuehrungLaeuft && stand.benachrichtigenMoeglich && stand.benachrichtigen.isNotEmpty) {
      await HintergrundAbfrage.einmal(widget.sitzung.app, unterlagenAbfrage, sitzung: widget.sitzung);
    }
  }

  @override
  void dispose() {
    neueDaten.removeListener(_neueDaten);
    _abmeldenAbmelden?.call();
    for (final a in _abos) {
      a.cancel();
    }
    stand.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sitzung;
    return BeimOeffnen(
      pruefen: _nachfragen,
      alle: const Duration(minutes: 15),
      child: ListenableBuilder(
        listenable: stand,
        builder: (context, _) {
          final neu = stand.neu.length;
          return RosenwegGeruest(
            key: ValueKey(_sprung),
            anfangsZiel: _bereich,
            titel: Text(s.app.name),
            logo: Padding(padding: const EdgeInsets.all(10), child: FarbLogo(sitzung: s, klein: true)),
            // Konto-Menue der Basis: Einstellungen (Benachrichtigungen je Ordner,
            // „Alles zeigen“ fuer Technik), Über, Abmelden
            sitzung: s,
            einstellungen: (_) => unterlagenEinstellungen(stand),
            ziele: [
              GeruestZiel(
                titel: 'Ablage',
                symbol: Icons.folder_outlined,
                gewaehltSymbol: Icons.folder,
                seite: (_) => OrdnerSeite(stand: stand, eingebettet: true),
              ),
              GeruestZiel(
                titel: neu > 0 ? 'Neu ($neu${stand.neuMehr ? '+' : ''})' : 'Neu',
                symbol: Icons.fiber_new_outlined,
                gewaehltSymbol: Icons.fiber_new,
                seite: (_) => NeuSeite(stand: stand),
              ),
              GeruestZiel(
                titel: 'Suche',
                symbol: Icons.search,
                gewaehltSymbol: Icons.search,
                seite: (_) => SucheSeite(stand: stand),
              ),
              if (stand.merkliste != null)
                GeruestZiel(
                  titel: 'Gemerkt',
                  symbol: Icons.offline_pin_outlined,
                  gewaehltSymbol: Icons.offline_pin,
                  seite: (_) => GemerktSeite(stand: stand),
                ),
              if (stand.schreibenMoeglich && stand.rechte.ablegen)
                GeruestZiel(
                  titel: 'Papierkorb',
                  symbol: Icons.delete_outline,
                  gewaehltSymbol: Icons.delete,
                  seite: (_) => PapierkorbSeite(stand: stand),
                ),
            ],
          );
        },
      ),
    );
  }
}
