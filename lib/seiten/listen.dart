// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart' hide zeitpunktText;

import '../modelle.dart';
import '../stand.dart';
import 'ordner.dart';

/// Suche nach Name und Ordner (E11; nicht im Inhalt).
class SucheSeite extends StatefulWidget {
  const SucheSeite({super.key, required this.stand});
  final UnterlagenStand stand;

  @override
  State<SucheSeite> createState() => _SucheSeiteState();
}

class _SucheSeiteState extends State<SucheSeite> {
  final _feld = TextEditingController();
  Timer? _warten;
  String _q = '';
  ({List<Ordner> ordner, List<Datei> dateien, bool mehr})? _treffer;
  Object? _fehler;
  bool _laeuft = false;

  @override
  void dispose() {
    _warten?.cancel();
    _feld.dispose();
    super.dispose();
  }

  void _getippt(String t) {
    _warten?.cancel();
    _warten = Timer(const Duration(milliseconds: 350), () => _suchen(t.trim()));
  }

  Future<void> _suchen(String q) async {
    if (q == _q) return;
    _q = q;
    if (q.length < 2) {
      setState(() {
        _treffer = null;
        _fehler = null;
      });
      return;
    }
    setState(() => _laeuft = true);
    try {
      final r = await widget.stand.api.suchen(q, alles: widget.stand.allesZeigen);
      if (mounted && q == _q) setState(() => _treffer = r);
      if (mounted) setState(() => _fehler = null);
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    } finally {
      if (mounted) setState(() => _laeuft = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _treffer;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _feld,
            autofocus: RosenwegPlattform.istDesktop,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Name oder Ordner, z. B. Protokoll 2026',
              helperText: 'Sucht in Dateinamen und Ordnern, nicht im Inhalt der Dateien.',
              border: const OutlineInputBorder(),
              suffixIcon: _feld.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Leeren',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _feld.clear();
                        _suchen('');
                      },
                    ),
            ),
            onChanged: _getippt,
            onSubmitted: (s) => _suchen(s.trim()),
          ),
        ),
        if (_laeuft) const LinearProgressIndicator(),
        Expanded(
          child: _fehler != null
              ? FehlerAnzeige(text: fehlerText(_fehler!), nochmals: () {
                  _q = '';
                  _suchen(_feld.text.trim());
                })
              : t == null
                  ? const SizedBox()
                  : t.ordner.isEmpty && t.dateien.isEmpty
                      ? Center(child: Text('Nichts gefunden für „$_q“.'))
                      : ListView(
                          children: [
                            for (final o in t.ordner)
                              ListTile(
                                leading: const Icon(Icons.folder_outlined),
                                title: Text(o.name),
                                subtitle: Text(elternVon(o.pfad).isEmpty ? 'Unterlagen' : elternVon(o.pfad)),
                                onTap: () => ordnerZeigen(context, widget.stand, o.pfad, titel: o.name),
                              ),
                            for (final d in t.dateien) DateiZeile(stand: widget.stand, datei: d, mitOrdner: true),
                            if (t.mehr)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text('Es gibt mehr Treffer. Mit einem weiteren Wort genauer suchen.'),
                              ),
                          ],
                        ),
        ),
      ],
    );
  }
}

/// Neue und geaenderte Dateien seit dem letzten Oeffnen (E3).
class NeuSeite extends StatelessWidget {
  const NeuSeite({super.key, required this.stand});
  final UnterlagenStand stand;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: stand,
        builder: (context, _) {
          final s = stand.schwelle;
          return RefreshIndicator(
            onRefresh: stand.neuLaden,
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    s == null
                        ? 'Ab dem nächsten Öffnen stehen hier die Dateien, die seither neu sind oder sich geändert haben.'
                        : stand.geteilt
                            ? 'Neu oder geändert in den letzten ${neuOhneMerken.inDays} Tagen.'
                            : 'Neu oder geändert seit ${zeitpunktText(s)}.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                if (s != null && stand.neu.isEmpty)
                  const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Nichts Neues.'))),
                for (final d in stand.neu) DateiZeile(stand: stand, datei: d, mitOrdner: true),
                if (stand.neuMehr) const Padding(padding: EdgeInsets.all(16), child: Text('Es gibt noch mehr Neues; hier stehen die neuesten 200.')),
                if (stand.eigenesGeraet)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Hinweis(stand.benachrichtigen.isEmpty
                        ? 'Benachrichtigungen: in einem Ordner oben rechts „Bei neuen Dateien benachrichtigen“ wählen, z. B. bei den Protokollen deiner STWEG.'
                        : 'Benachrichtigungen für: ${(stand.benachrichtigen.toList()..sort()).join(', ')}.'),
                  ),
              ],
            ),
          );
        },
      );
}

/// Gemerkte Dateien (nur eigene Geraete, E4).
class GemerktSeite extends StatelessWidget {
  const GemerktSeite({super.key, required this.stand});
  final UnterlagenStand stand;

  @override
  Widget build(BuildContext context) {
    final m = stand.merkliste;
    if (m == null) return const SizedBox();
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) => ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('Gemerkte Dateien liegen auf diesem Gerät und lassen sich auch ohne Netz lesen. Beim Abmelden werden sie gelöscht.'),
          ),
          if (m.liste.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Noch nichts gemerkt. In einer Datei oben das Symbol mit dem Häkchen antippen.')),
            ),
          for (final g in m.liste)
            DateiZeile(
              stand: stand,
              datei: g.datei,
              mitOrdner: true,
            ),
        ],
      ),
    );
  }
}

/// Papierkorb (wer irgendwo schreiben darf; nicht auf geteilten Telefonen).
class PapierkorbSeite extends StatefulWidget {
  const PapierkorbSeite({super.key, required this.stand});
  final UnterlagenStand stand;

  @override
  State<PapierkorbSeite> createState() => _PapierkorbSeiteState();
}

class _PapierkorbSeiteState extends State<PapierkorbSeite> {
  List<PapierkorbEintrag>? _liste;
  Object? _fehler;

  @override
  void initState() {
    super.initState();
    widget.stand.geaendert.addListener(_laden);
    _laden();
  }

  @override
  void dispose() {
    widget.stand.geaendert.removeListener(_laden);
    super.dispose();
  }

  Future<void> _laden() async {
    setState(() => _fehler = null);
    try {
      final l = await widget.stand.api.papierkorb();
      if (mounted) setState(() => _liste = l);
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_fehler != null) return FehlerAnzeige(text: fehlerText(_fehler!), nochmals: _laden);
    final l = _liste;
    if (l == null) return const LadeAnzeige();
    return RefreshIndicator(
      onRefresh: _laden,
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('Gelöschte und ersetzte Dateien bleiben ${widget.stand.rechte.papierkorbTage} Tage hier. '
                'Zu sehen ist, was du am ursprünglichen Ort schreiben darfst.'),
          ),
          if (l.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Der Papierkorb ist leer.'))),
          for (final e in l)
            ListTile(
              leading: Icon(e.grund == 'ersetzt' ? Icons.history : Icons.delete_outline),
              title: Text(e.name),
              subtitle: Text([
                elternVon(e.pfad).isEmpty ? 'Unterlagen' : elternVon(e.pfad),
                '${e.grund == 'ersetzt' ? 'ersetzt' : 'gelöscht'} ${tagText(e.wann)}${e.wer != null ? ' von ${e.wer}' : ''}',
                if (e.endgueltigAm != null) 'endgültig weg am ${tagText(e.endgueltigAm)}',
              ].join(' · ')),
              trailing: TextButton(
                onPressed: () async {
                  try {
                    final p = await widget.stand.api.wiederherstellen(e.id);
                    widget.stand.hatGeaendert();
                    if (context.mounted) zeigeMeldung(context, p.split('/').last == e.name ? 'Zurückgeholt.' : 'Zurückgeholt als „${p.split('/').last}“.');
                  } catch (x) {
                    if (context.mounted) zeigeMeldung(context, fehlerText(x), fehler: true);
                  }
                },
                child: const Text('Zurückholen'),
              ),
            ),
        ],
      ),
    );
  }
}
