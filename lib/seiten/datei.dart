// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart' hide zeitpunktText;

import '../modelle.dart';
import '../stand.dart';
import '../verweis.dart';
import 'aktionen.dart';
import 'ordner.dart';

/// Eine Datei: Vorschau (PDF, Bild, Text; Office als PDF vom Server), dazu
/// Angaben und was man damit tun kann.
///
/// * alle: ansehen, Link kopieren, im Ordner zeigen, fruehere Fassungen
/// * eigene Geraete: Teilen bzw. Speichern (E5), Merken fuer ohne Netz (E4)
/// * wer schreiben darf (nicht auf geteilten Telefonen, nicht in
///   Projektordnern): neue Fassung, umbenennen, verschieben, loeschen,
///   „In Nextcloud bearbeiten“ (E7)
class DateiSeite extends StatefulWidget {
  const DateiSeite({super.key, required this.stand, required this.datei});
  final UnterlagenStand stand;
  final Datei datei;

  @override
  State<DateiSeite> createState() => _DateiSeiteState();
}

class _DateiSeiteState extends State<DateiSeite> {
  late Datei _d = widget.datei;
  DateiDaten? _inhalt;
  Object? _fehler;
  bool _offline = false;
  final _fortschritt = TransferStand();

  UnterlagenStand get stand => widget.stand;

  bool get _schreiben => _d.schreiben && !stand.geteilt && _d.projekt == null;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  @override
  void dispose() {
    _fortschritt.dispose();
    super.dispose();
  }

  Future<void> _laden() async {
    setState(() {
      _fehler = null;
      _inhalt = null;
      _offline = false;
    });
    try {
      final d = _d.typ == 'office' ? await stand.api.vorschau(_d, fortschritt: _fortschritt.call) : await stand.api.laden(_d, fortschritt: _fortschritt.call);
      if (mounted) setState(() => _inhalt = d);
      // Gemerkte Datei still auffrischen, wenn sie sich geaendert hat
      final m = stand.merkliste;
      final g = m?.fuer(_d);
      if (m != null && g != null && g.datei.etag != _d.etag && _d.typ != 'office') await m.merken(_d, d);
    } catch (e) {
      final gemerkt = await stand.merkliste?.inhalt(_d);
      if (!mounted) return;
      if (gemerkt != null && (e is ServerNichtErreichbar)) {
        setState(() {
          _inhalt = gemerkt;
          _offline = true;
        });
      } else {
        setState(() => _fehler = e);
      }
    }
  }

  /// Die Datei selbst (bei Office nicht die PDF-Vorschau) fuer Teilen/Merken.
  Future<DateiDaten> _original() async {
    final i = _inhalt;
    if (i != null && _d.typ != 'office') return i;
    return mitFortschritt(context, '„${_d.name}“ wird geladen', (f) => stand.api.laden(_d, fortschritt: f));
  }

  Future<void> _teilen() async {
    try {
      final d = await _original();
      if (!mounted) return;
      await dateiTeilen(context, d);
    } catch (e) {
      if (mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
    }
  }

  Future<void> _speichern() async {
    try {
      final d = await _original();
      if (!mounted) return;
      if (await dateiSpeichern(context, d) && mounted) zeigeMeldung(context, 'Gespeichert.');
    } catch (e) {
      if (mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
    }
  }

  Future<void> _merken() async {
    final m = stand.merkliste;
    if (m == null) return;
    try {
      if (m.gemerkt(_d)) {
        await m.vergessen(_d);
        if (mounted) zeigeMeldung(context, 'Nicht mehr gemerkt.');
      } else {
        final d = await _original();
        await m.merken(_d, d);
        if (mounted) zeigeMeldung(context, 'Gemerkt: auf diesem Gerät auch ohne Netz lesbar.');
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
    }
  }

  Future<void> _linkKopieren() async {
    final l = dateiLink(_d.id);
    if (l == null) return;
    await Clipboard.setData(ClipboardData(text: '$l'));
    if (mounted) zeigeMeldung(context, 'Link kopiert. Er gilt auch nach Umbenennen oder Verschieben.');
  }

  Future<void> _nachAenderung(String? neuerPfad) async {
    if (neuerPfad == null) return;
    final id = _d.id;
    final neu = id != null ? await stand.api.kennung(id) : null;
    if (!mounted) return;
    setState(() => _d = neu ?? Datei(name: neuerPfad.split('/').last, pfad: neuerPfad, typ: _d.typ, id: _d.id, schreiben: _d.schreiben));
  }

  Widget _vorschau() {
    if (_fehler != null) return FehlerAnzeige(text: fehlerText(_fehler!), nochmals: _laden);
    final i = _inhalt;
    if (i == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_d.typ == 'office' ? 'Vorschau wird erstellt …' : 'Wird geladen …'),
              const SizedBox(height: 12),
              TransferAnzeige(stand: _fortschritt),
            ],
          ),
        ),
      );
    }
    switch (_d.typ) {
      case 'pdf' || 'office':
        return PdfAnsicht(daten: i.bytes, name: i.name);
      case 'bild':
        return InteractiveViewer(
          maxScale: 8,
          child: Center(child: Image.memory(i.bytes, errorBuilder: (_, _, _) => const Text('Das Bild lässt sich nicht anzeigen.'))),
        );
      case 'text':
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SelectableText(utf8.decode(i.bytes, allowMalformed: true), style: const TextStyle(fontFamily: 'monospace')),
        );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(dateiSymbol(_d.typ), size: 64),
            const SizedBox(height: 12),
            Text(_d.name, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              stand.eigenesGeraet ? 'Keine Vorschau für diesen Dateityp. Über „Teilen“ mit einer passenden App öffnen.' : 'Keine Vorschau für diesen Dateityp.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  void _angaben() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (c, scroll) => _Angaben(stand: stand, datei: _d, scroll: scroll, nachWiederherstellen: () => Navigator.pop(c)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = stand.merkliste;
    final gemerkt = m?.gemerkt(_d) ?? false;
    final punkte = <PopupMenuEntry<String>>[
      const PopupMenuItem(value: 'angaben', child: ListTile(leading: Icon(Icons.info_outline), title: Text('Angaben und frühere Fassungen'))),
      if (_d.ordner.isNotEmpty || _d.pfad.contains('/'))
        const PopupMenuItem(value: 'ordner', child: ListTile(leading: Icon(Icons.folder_open_outlined), title: Text('Im Ordner zeigen'))),
      if (_d.id != null) const PopupMenuItem(value: 'link', child: ListTile(leading: Icon(Icons.link), title: Text('Link kopieren'))),
      if (stand.eigenesGeraet) const PopupMenuItem(value: 'speichern', child: ListTile(leading: Icon(Icons.download_outlined), title: Text('Speichern unter …'))),
      if (_d.projekt != null && !stand.geteilt)
        const PopupMenuItem(value: 'projekt', child: ListTile(leading: Icon(Icons.open_in_new), title: Text('In Rosenweg Projekte öffnen'))),
      if (_schreiben) ...[
        const PopupMenuDivider(),
        if (_d.nextcloud != null)
          const PopupMenuItem(value: 'nextcloud', child: ListTile(leading: Icon(Icons.edit_document), title: Text('In Nextcloud bearbeiten'))),
        const PopupMenuItem(value: 'ersetzen', child: ListTile(leading: Icon(Icons.published_with_changes), title: Text('Neue Fassung hochladen'))),
        const PopupMenuItem(value: 'umbenennen', child: ListTile(leading: Icon(Icons.drive_file_rename_outline), title: Text('Umbenennen'))),
        const PopupMenuItem(value: 'verschieben', child: ListTile(leading: Icon(Icons.drive_file_move_outlined), title: Text('Verschieben'))),
        const PopupMenuItem(value: 'loeschen', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('In den Papierkorb'))),
      ],
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (stand.eigenesGeraet) IconButton(tooltip: 'Teilen', onPressed: _teilen, icon: const Icon(Icons.share_outlined)),
          if (m != null)
            IconButton(
              tooltip: gemerkt ? 'Nicht mehr merken' : 'Merken (auch ohne Netz)',
              onPressed: _merken,
              icon: Icon(gemerkt ? Icons.offline_pin : Icons.offline_pin_outlined),
            ),
          PopupMenuButton<String>(
            tooltip: 'Mehr',
            itemBuilder: (_) => punkte,
            onSelected: (w) async {
              switch (w) {
                case 'angaben':
                  _angaben();
                case 'ordner':
                  await ordnerZeigen(context, stand, _d.ordner);
                case 'link':
                  await _linkKopieren();
                case 'speichern':
                  await _speichern();
                case 'projekt':
                  await linkOeffnen(context, projektLink(stand.sitzung, _d.projekt!));
                case 'nextcloud':
                  await linkOeffnen(context, Uri.parse(_d.nextcloud!));
                case 'ersetzen':
                  if (await ersetzen(context, stand, _d)) {
                    await _nachAenderung(_d.pfad);
                    await _laden();
                  }
                case 'umbenennen':
                  await _nachAenderung(await umbenennen(context, stand, _d));
                case 'verschieben':
                  await _nachAenderung(await verschieben(context, stand, _d));
                case 'loeschen':
                  if (await loeschen(context, stand, _d) && context.mounted) {
                    zeigeMeldung(context, '„${_d.name}“ ist im Papierkorb.');
                    Navigator.pop(context);
                  }
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (_offline)
            MaterialBanner(
              content: Text('Ohne Netz: gemerkte Fassung vom ${zeitpunktText(m?.fuer(_d)?.gespeichertAm)}.'),
              actions: [TextButton(onPressed: _laden, child: const Text('Nochmals'))],
            ),
          Expanded(child: _vorschau()),
        ],
      ),
    );
  }
}

/// Angaben zur Datei und fruehere Fassungen (E14: beim Ersetzen in den
/// Papierkorb, 30 Tage).
class _Angaben extends StatefulWidget {
  const _Angaben({required this.stand, required this.datei, required this.scroll, required this.nachWiederherstellen});
  final UnterlagenStand stand;
  final Datei datei;
  final ScrollController scroll;
  final VoidCallback nachWiederherstellen;

  @override
  State<_Angaben> createState() => _AngabenState();
}

class _AngabenState extends State<_Angaben> {
  List<Fassung>? _fassungen;
  bool _zurueck = false;
  Object? _fehler;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden() async {
    try {
      final r = await widget.stand.api.fassungen(widget.datei.pfad);
      if (mounted) {
        setState(() {
          _fassungen = r.fassungen;
          _zurueck = r.wiederherstellen && !widget.stand.geteilt && widget.datei.projekt == null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.datei;
    final f = _fassungen;
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(d.name, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.folder_outlined), title: Text(d.ordner.isEmpty ? 'Unterlagen' : d.ordner)),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.schedule), title: Text('Geändert ${zeitpunktText(d.geaendert)}')),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.data_usage), title: Text(groesseText(d.groesse))),
        if (widget.stand.merkliste?.fuer(d) case final g?)
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.offline_pin_outlined), title: Text('Gemerkt, Stand ${zeitpunktText(g.gespeichertAm)}')),
        const Divider(),
        Text('Frühere Fassungen', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        if (_fehler != null) Text(fehlerText(_fehler!)),
        if (f == null && _fehler == null) const LinearProgressIndicator(),
        if (f != null && f.isEmpty)
          Text('Keine. Wird die Datei ersetzt, bleibt die bisherige Fassung ${widget.stand.rechte.papierkorbTage} Tage hier.',
              style: Theme.of(context).textTheme.bodySmall),
        for (final x in f ?? const <Fassung>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.history),
            title: Text('Bis ${zeitpunktText(x.ersetztAm)}'),
            subtitle: Text([
              groesseText(x.groesse),
              if (x.ersetztVon != null) 'ersetzt von ${x.ersetztVon}',
              if (x.endgueltigAm != null) 'bleibt bis ${tagText(x.endgueltigAm)}',
            ].join(' · ')),
            onTap: () => pdfOderTeilen(context, widget.stand, d, () => widget.stand.api.fassungLaden(x, d)),
            trailing: _zurueck
                ? IconButton(
                    tooltip: 'Zurückholen (als eigene Datei)',
                    icon: const Icon(Icons.restore),
                    onPressed: () async {
                      try {
                        final p = await widget.stand.api.wiederherstellen(x.id);
                        widget.stand.hatGeaendert();
                        if (context.mounted) zeigeMeldung(context, 'Zurückgeholt als „${p.split('/').last}“.');
                        widget.nachWiederherstellen();
                      } catch (e) {
                        if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
                      }
                    },
                  )
                : null,
          ),
      ],
    );
  }
}

/// Eine fruehere Fassung ansehen: PDF in der App, sonst Teilen (eigene Geraete).
Future<void> pdfOderTeilen(BuildContext context, UnterlagenStand stand, Datei d, Future<DateiDaten> Function() laden) async {
  if (d.typ == 'pdf') return pdfOeffnen(context, titel: 'Frühere Fassung', laden: laden);
  if (!stand.eigenesGeraet) {
    zeigeMeldung(context, 'Frühere Fassungen dieses Typs lassen sich nur an einem eigenen Gerät öffnen.');
    return;
  }
  try {
    final x = await mitFortschritt(context, 'Frühere Fassung wird geladen', (_) => laden());
    if (context.mounted) await dateiTeilen(context, x);
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
  }
}
