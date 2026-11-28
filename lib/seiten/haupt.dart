// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../abfrage.dart';
import '../modelle.dart';
import '../stand.dart';
import '../unterlagen_api.dart';
import '../verweis.dart';
import 'listen.dart';
import 'ordner.dart';

/// Die App nach der Anmeldung. Bereiche – auf dem Handy unten, am Computer
/// links:
///
///  * Ablage: die Ordner, die die Person sehen darf (Allgemein, Scans, ihre
///    STWEG, Projekte lesend), mit Datum, „Neu“ und Vorschau
///  * Neu: was seit dem letzten Oeffnen dazukam oder sich aenderte
///  * Suche: nach Name und Ordner
///  * Gemerkt: Dateien fuer ohne Netz (nur eigene Geraete)
///  * Papierkorb: wer irgendwo ablegen darf (nicht auf geteilten Telefonen)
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

  @override
  void initState() {
    super.initState();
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
      if (stand.geteilt) return;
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
          zeigeMeldung(context, 'Diese Unterlage gibt es nicht mehr, oder du darfst sie nicht sehen.', fehler: true);
          return;
        }
        await dateiZeigen(context, stand, d);
    }
  }

  Future<Datei?> _dateiAusPfad(String pfad) async {
    final i = await stand.api.ordner(elternVon(pfad));
    return i.dateien.where((d) => d.pfad == pfad).firstOrNull;
  }

  Future<void> _nachfragen() async {
    if (!_gestartet) return;
    await stand.laden();
    // Am Computer fragt kein System im Hintergrund: solange die App laeuft
    if (!HintergrundAbfrage.vomSystem && stand.eigenesGeraet && stand.benachrichtigen.isNotEmpty) {
      await HintergrundAbfrage.einmal(widget.sitzung.app, unterlagenAbfrage, sitzung: widget.sitzung);
    }
  }

  @override
  void dispose() {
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
            aktionen: [_Menue(sitzung: s, stand: stand)],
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

/// Menue oben rechts: Anmeldung, Ueber, Abmelden (nicht auf geteilten
/// Telefonen – dort meldet Rosenweg Geraet ab). Abmelden loescht gemerkte
/// Dateien und meldet die Abfrage im Hintergrund ab.
class _Menue extends StatelessWidget {
  const _Menue({required this.sitzung, required this.stand});
  final RosenwegSitzung sitzung;
  final UnterlagenStand stand;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'Mehr',
        onSelected: (w) async {
          switch (w) {
            case 'anmeldung':
              await zeigeAnmeldung(context, sitzung);
            case 'ueber':
              await zeigeUeber(context, sitzung.app);
            case 'abmelden':
              if (await frage(context, 'Abmelden?',
                  'Danach musst du dich neu anmelden. Gemerkte Dateien und Benachrichtigungen auf diesem Gerät werden gelöscht.',
                  ja: 'Abmelden')) {
                await stand.abmelden();
                await HintergrundAbfrage.abmelden(sitzung.app);
                await sitzung.abmelden();
              }
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'anmeldung', child: Text('Anmeldung: ${sitzung.name ?? 'angemeldet'}')),
          PopupMenuItem(value: 'ueber', child: Text('Über ${sitzung.app.name}')),
          if (!sitzung.geteiltesTelefon) const PopupMenuItem(value: 'abmelden', child: Text('Abmelden')),
        ],
      );
}
