// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../modelle.dart';
import '../stand.dart';
import 'aktionen.dart';
import 'datei.dart';

/// Symbol je Dateityp.
IconData dateiSymbol(String typ) => switch (typ) {
      'pdf' => Icons.picture_as_pdf_outlined,
      'bild' => Icons.image_outlined,
      'office' => Icons.description_outlined,
      'text' => Icons.article_outlined,
      'mail' => Icons.mail_outline,
      'archiv' => Icons.folder_zip_outlined,
      _ => Icons.insert_drive_file_outlined,
    };

/// Eine Zeile fuer eine Datei: Name, Datum, Groesse, „Neu“, gemerkt.
class DateiZeile extends StatelessWidget {
  const DateiZeile({super.key, required this.stand, required this.datei, this.mitOrdner = false, this.onTap});
  final UnterlagenStand stand;
  final Datei datei;

  /// Ordner unter dem Namen zeigen (Suche, Neu).
  final bool mitOrdner;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final neu = stand.istNeu(datei);
    final gemerkt = stand.merkliste?.gemerkt(datei) ?? false;
    final s = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(dateiSymbol(datei.typ)),
      title: Text(datei.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text([
        if (mitOrdner) datei.ordner.isEmpty ? 'Unterlagen' : datei.ordner,
        tagText(datei.geaendert),
        if (datei.groesse > 0) groesseText(datei.groesse),
      ].where((t) => t.isNotEmpty).join(' · ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (gemerkt) Tooltip(message: 'Gemerkt (auch ohne Netz)', child: Icon(Icons.offline_pin_outlined, color: s.primary)),
          if (neu)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Chip(
                label: const Text('Neu'),
                visualDensity: VisualDensity.compact,
                backgroundColor: s.primaryContainer,
                labelStyle: TextStyle(color: s.onPrimaryContainer, fontWeight: FontWeight.w600),
                side: BorderSide.none,
              ),
            ),
        ],
      ),
      onTap: onTap ?? () => dateiZeigen(context, stand, datei),
    );
  }
}

Future<void> dateiZeigen(BuildContext context, UnterlagenStand stand, Datei d) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => DateiSeite(stand: stand, datei: d)));

Future<void> ordnerZeigen(BuildContext context, UnterlagenStand stand, String pfad, {String? titel}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrdnerSeite(stand: stand, pfad: pfad, titel: titel)));

/// Ein Ordner: Unterordner, Dateien, Aktionen. Die oberste Ebene ist der
/// Bereich „Ablage“; tiefer geht es mit eigenen Seiten (Zurueck = eine Ebene hoeher).
class OrdnerSeite extends StatefulWidget {
  const OrdnerSeite({super.key, required this.stand, this.pfad = '', this.titel, this.eingebettet = false});
  final UnterlagenStand stand;
  final String pfad;
  final String? titel;

  /// Im Geruest (oberste Ebene, ohne eigene AppBar).
  final bool eingebettet;

  @override
  State<OrdnerSeite> createState() => _OrdnerSeiteState();
}

class _OrdnerSeiteState extends State<OrdnerSeite> {
  OrdnerInhalt? _inhalt;
  Object? _fehler;

  UnterlagenStand get stand => widget.stand;

  @override
  void initState() {
    super.initState();
    stand.geaendert.addListener(_laden);
    _laden();
  }

  @override
  void dispose() {
    stand.geaendert.removeListener(_laden);
    super.dispose();
  }

  Future<void> _laden() async {
    setState(() => _fehler = null);
    try {
      final i = await stand.api.ordner(widget.pfad, alles: stand.allesZeigen);
      if (mounted) setState(() => _inhalt = i);
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    }
  }

  /// Schreiben hier anbieten? Nicht auf geteilten Telefonen (E10), nicht in
  /// Projektordnern (E8: dort Rosenweg Projekte).
  bool get _schreiben {
    final i = _inhalt;
    return i != null && i.schreiben && !stand.geteilt && i.projekt == null;
  }

  Future<void> _hochladenMenue() async {
    final i = _inhalt!;
    final wahl = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.upload_file), title: const Text('Datei hochladen'), onTap: () => Navigator.pop(c, 'datei')),
            if (kameraFuerFotos)
              ListTile(
                leading: const Icon(Icons.document_scanner_outlined),
                title: const Text('Mit der Kamera als PDF'),
                subtitle: const Text('Seiten fotografieren, ein PDF hochladen'),
                onTap: () => Navigator.pop(c, 'kamera'),
              ),
            ListTile(leading: const Icon(Icons.create_new_folder_outlined), title: const Text('Neuer Ordner'), onTap: () => Navigator.pop(c, 'ordner')),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (wahl) {
      case 'datei':
        await dateienHochladen(context, stand, i.pfad);
      case 'kamera':
        await kameraPdf(context, stand, i.pfad);
      case 'ordner':
        await ordnerAnlegen(context, stand, i);
    }
  }

  List<Widget> _menue() {
    final i = _inhalt;
    if (i == null) return const [];
    final glocke = stand.benachrichtigen.contains(i.pfad);
    final punkte = <PopupMenuEntry<String>>[
      if (stand.eigenesGeraet && i.pfad.isNotEmpty)
        CheckedPopupMenuItem(value: 'glocke', checked: glocke, child: const Text('Bei neuen Dateien benachrichtigen')),
      if (i.nextcloud != null && !stand.geteilt) const PopupMenuItem(value: 'nextcloud', child: Text('In Nextcloud öffnen')),
      if (i.projekt != null && !stand.geteilt) const PopupMenuItem(value: 'projekt', child: Text('In Rosenweg Projekte öffnen')),
      if (stand.rechte.technik) CheckedPopupMenuItem(value: 'alles', checked: stand.allesZeigen, child: const Text('Alles zeigen (auch Treiber, Systemdateien)')),
    ];
    return [
      IconButton(tooltip: 'Neu laden', onPressed: _laden, icon: const Icon(Icons.refresh)),
      if (punkte.isNotEmpty)
        PopupMenuButton<String>(
          tooltip: 'Ordner',
          itemBuilder: (_) => punkte,
          onSelected: (w) async {
            switch (w) {
              case 'glocke':
                await stand.benachrichtigenSetzen(i.pfad, !glocke);
                if (!mounted) return;
                setState(() {});
                if (!glocke) {
                  await Benachrichtigung.erlaubnisFragen();
                  if (mounted) zeigeMeldung(context, 'Neue Dateien in „${widget.titel ?? i.pfad.split('/').last}“ melden sich auf diesem Gerät.');
                }
              case 'nextcloud':
                await linkOeffnen(context, Uri.parse(i.nextcloud!));
              case 'projekt':
                await linkOeffnen(context, projektLink(stand.sitzung, i.projekt!));
              case 'alles':
                stand.allesZeigenSetzen(!stand.allesZeigen);
            }
          },
        ),
    ];
  }

  Widget _inhaltAnsicht() {
    if (_fehler != null) return FehlerAnzeige(text: fehlerText(_fehler!), nochmals: _laden);
    final i = _inhalt;
    if (i == null) return const LadeAnzeige();
    final leer = i.ordner.isEmpty && i.dateien.isEmpty;
    return RefreshIndicator(
      onRefresh: _laden,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          if (i.projekt != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Hinweis('Projektordner: hier nur lesen. Hochladen und Verknüpfen geht in Rosenweg Projekte.'),
            ),
          if (i.projekt != null && !stand.geteilt)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => linkOeffnen(context, projektLink(stand.sitzung, i.projekt!)),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('In Rosenweg Projekte öffnen'),
                ),
              ),
            ),
          if (stand.geteilt && i.pfad.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Hinweis('Geteiltes Telefon: Unterlagen lesen und ansehen. Hochladen, Merken und Teilen gehen an einem eigenen Gerät oder an einer Station.'),
            ),
          if (leer)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('Dieser Ordner ist leer.')),
            ),
          for (final o in i.ordner)
            ListTile(
              leading: Icon(o.projekt != null && i.pfad == 'projekte' ? Icons.architecture : Icons.folder_outlined),
              title: Text(o.anzeige),
              subtitle: Text([
                if (o.anzahl > 0) o.anzahl == 1 ? '1 Datei' : '${o.anzahl} Dateien' else 'leer',
                if (o.geaendert != null) 'zuletzt ${tagText(o.geaendert)}',
              ].join(' · ')),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (stand.benachrichtigen.contains(o.pfad)) const Tooltip(message: 'Benachrichtigung an', child: Icon(Icons.notifications_active_outlined, size: 20)),
                  if (o.geaendert != null && stand.schwelle != null && o.geaendert!.isAfter(stand.schwelle!))
                    const Padding(padding: EdgeInsets.only(left: 6), child: Tooltip(message: 'Enthält Neues', child: Icon(Icons.fiber_new_outlined))),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: () async {
                await ordnerZeigen(context, stand, o.pfad, titel: o.anzeige);
                if (mounted) setState(() {});
              },
            ),
          for (final d in i.dateien) DateiZeile(stand: stand, datei: d),
          if (i.ausgeblendet > 0 && !stand.allesZeigen)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                i.ausgeblendet == 1 ? '1 Eintrag ausgeblendet (Druckertreiber, Systemdateien).' : '${i.ausgeblendet} Einträge ausgeblendet (Druckertreiber, Systemdateien).',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final knopf = _schreiben
        ? FloatingActionButton.extended(onPressed: _hochladenMenue, icon: const Icon(Icons.add), label: const Text('Hinzufügen'))
        : null;
    if (widget.eingebettet) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            Align(alignment: Alignment.centerRight, child: Row(mainAxisSize: MainAxisSize.min, children: _menue())),
            Expanded(child: _inhaltAnsicht()),
          ],
        ),
        floatingActionButton: knopf,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.titel ?? widget.pfad.split('/').last),
            if (widget.pfad.contains('/'))
              Text(widget.pfad, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: _menue(),
      ),
      body: _inhaltAnsicht(),
      floatingActionButton: knopf,
    );
  }
}
