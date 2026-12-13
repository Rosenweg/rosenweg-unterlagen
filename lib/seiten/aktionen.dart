// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:url_launcher/url_launcher.dart';

import '../modelle.dart';
import '../pdf_aus_fotos.dart';
import '../stand.dart';
import '../unterlagen_api.dart';

/// Link im Browser bzw. in der zustaendigen App oeffnen (Nextcloud, Projekte).
Future<void> linkOeffnen(BuildContext context, Uri ziel) async {
  var ok = false;
  try {
    ok = await launchUrl(ziel, mode: LaunchMode.externalApplication);
  } catch (e) {
    Protokoll.schreiben('Link öffnen $ziel', e);
  }
  if (!ok && context.mounted) zeigeMeldung(context, 'Der Link lässt sich nicht öffnen.', fehler: true);
}

/// Projektordner: Hochladen und Verknuepfen nur in Rosenweg Projekte (E8).
/// Bis die App da ist, oeffnet der Link die Projekt-Seite im Portal.
Uri projektLink(RosenwegSitzung s, String slug) => Uri.parse('${s.app.konfig.api}/projekte.html?slug=${Uri.encodeQueryComponent(slug)}');

/// Einzeiliges Eingabefeld im Dialog. null = abgebrochen.
Future<String?> textFragen(
  BuildContext context, {
  required String titel,
  String anfang = '',
  String? hinweis,
  String knopf = 'OK',
  List<VorlageOrdner> vorschlaege = const [],
  Set<String> belegt = const {},
}) {
  final feld = TextEditingController(text: anfang);
  // Endung nicht vorauswaehlen: der Name ist das, was man aendert
  final punkt = anfang.lastIndexOf('.');
  feld.selection = TextSelection(baseOffset: 0, extentOffset: punkt > 0 ? punkt : anfang.length);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: feld,
              autofocus: true,
              decoration: InputDecoration(helperText: hinweis, helperMaxLines: 3),
              onSubmitted: (t) => Navigator.pop(c, t.trim()),
            ),
            if (vorschlaege.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Vorlage dieser STWEG', style: Theme.of(c).textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in vorschlaege)
                    if (!belegt.contains(v.name))
                      Tooltip(
                        message: v.text,
                        child: ActionChip(label: Text(v.name), onPressed: () => Navigator.pop(c, v.name)),
                      ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(c, feld.text.trim()), child: Text(knopf)),
      ],
    ),
  );
}

String _endung(String name) => name.contains('.') ? name.split('.').last.toLowerCase() : '';

String _heute() {
  final d = DateTime.now();
  String z(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${z(d.month)}-${z(d.day)}';
}

/// Eine Datei hochladen: Name pruefen (lesbar, Umlaute erlaubt), nie still
/// ueberschreiben; gibt es den Namen, fragt die App nach.
Future<bool> _einHochladen(BuildContext context, UnterlagenStand stand, String ordner, DateiDaten d) async {
  final erlaubt = stand.rechte.endungen;
  if (erlaubt.isNotEmpty && !erlaubt.contains(_endung(d.name))) {
    zeigeMeldung(context, '„${d.name}“: Dateityp .${_endung(d.name)} ist in den Unterlagen nicht erlaubt.', fehler: true);
    return false;
  }
  try {
    await mitFortschritt(context, '„${d.name}“ wird hochgeladen', (f) => stand.api.hochladen(ordner, d, fortschritt: f));
    return true;
  } on DateiKonflikt catch (k) {
    if (!context.mounted || !k.vorhanden) rethrow;
    final ja = await frage(context, 'Gibt es schon', '„${d.name}“ gibt es in diesem Ordner schon. Ersetzen? '
        'Die bisherige Fassung bleibt ${stand.rechte.papierkorbTage} Tage als frühere Fassung erhalten.', ja: 'Ersetzen');
    if (!ja || !context.mounted) return false;
    await mitFortschritt(context, '„${d.name}“ wird hochgeladen', (f) => stand.api.hochladen(ordner, d, ersetzen: true, fortschritt: f));
    return true;
  }
}

/// Dateien waehlen und in [ordner] hochladen.
Future<void> dateienHochladen(BuildContext context, UnterlagenStand stand, String ordner) async {
  final gewaehlt = await dateienWaehlen(context, mehrere: true, hoechstens: 500 * 1024 * 1024, titel: 'Dateien für die Unterlagen');
  if (gewaehlt.isEmpty || !context.mounted) return;
  var n = 0;
  try {
    for (var d in gewaehlt) {
      if (!context.mounted) return;
      if (gewaehlt.length == 1) {
        final name = await textFragen(context,
            titel: 'Datei hochladen', anfang: d.name, knopf: 'Hochladen', hinweis: 'Umlaute und Leerzeichen sind erlaubt. Vorschlag: ${stand.rechte.namensschema}');
        if (name == null || name.isEmpty || !context.mounted) return;
        d = DateiDaten(name: name, bytes: d.bytes, typ: d.typ);
      }
      if (!context.mounted) return;
      if (await _einHochladen(context, stand, ordner, d)) n++;
    }
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
  } finally {
    if (n > 0) {
      stand.hatGeaendert();
      if (context.mounted) zeigeMeldung(context, n == 1 ? 'Hochgeladen.' : '$n Dateien hochgeladen.');
    }
  }
}

/// Seiten zu einem PDF machen und hochladen. Auf Telefonen fotografiert man
/// sie mit der Kamera; am Computer waehlt man Bilddateien (Scan, Foto), die
/// in der Reihenfolge der Namen zu den Seiten werden.
Future<void> kameraPdf(BuildContext context, UnterlagenStand stand, String ordner) async {
  final seiten = <Uint8List>[];
  if (kameraFuerFotos) {
    while (true) {
      final foto = await fotoAufnehmen(context, maxKante: 2400, qualitaet: 80);
      if (!context.mounted) return;
      if (foto != null) seiten.add(foto.bytes);
      if (seiten.isEmpty) return;
      final weiter = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(seiten.length == 1 ? '1 Seite' : '${seiten.length} Seiten'),
          content: const Text('Noch eine Seite fotografieren oder das PDF hochladen?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Weitere Seite')),
            FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Fertig')),
          ],
        ),
      );
      if (!context.mounted || weiter == null) return;
      if (!weiter) break;
    }
  } else {
    final dateien = await dateienWaehlen(context, arten: const [DateiArt.bilder], mehrere: true, hoechstens: 50 * 1024 * 1024);
    if (dateien.isEmpty || !context.mounted) return;
    dateien.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    try {
      for (final d in dateien) {
        seiten.add(await compute(bildAlsJpeg, d.bytes));
      }
    } catch (e) {
      Protokoll.schreiben('Bilder als PDF', e);
      if (context.mounted) zeigeMeldung(context, 'Ein Bild lässt sich nicht lesen. Bitte JPEG oder PNG wählen.', fehler: true);
      return;
    }
  }
  if (!context.mounted) return;
  final Uint8List pdf;
  try {
    pdf = pdfAusJpegs(seiten);
  } catch (e) {
    zeigeMeldung(context, 'Aus den Fotos liess sich kein PDF machen.', fehler: true);
    return;
  }
  final name = await textFragen(context,
      titel: 'PDF hochladen', anfang: '${_heute()}-scan.pdf', knopf: 'Hochladen', hinweis: 'Vorschlag: ${stand.rechte.namensschema}');
  if (name == null || name.isEmpty || !context.mounted) return;
  final datei = DateiDaten(name: name.toLowerCase().endsWith('.pdf') ? name : '$name.pdf', bytes: pdf, typ: 'application/pdf');
  try {
    if (await _einHochladen(context, stand, ordner, datei)) {
      stand.hatGeaendert();
      if (context.mounted) zeigeMeldung(context, 'PDF hochgeladen.');
    }
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
  }
}

/// Neuer Ordner; direkt in einer STWEG mit der Nummern-Vorlage (E16).
Future<void> ordnerAnlegen(BuildContext context, UnterlagenStand stand, OrdnerInhalt inhalt) async {
  final name = await textFragen(context,
      titel: 'Neuer Ordner',
      knopf: 'Anlegen',
      hinweis: inhalt.vorlage.isEmpty ? null : 'Am besten nach der Nummern-Vorlage (antippen) oder mit eigener Nummer 07 … 98.',
      vorschlaege: inhalt.vorlage,
      belegt: {for (final o in inhalt.ordner) o.name});
  if (name == null || name.isEmpty || !context.mounted) return;
  try {
    await stand.api.ordnerAnlegen(inhalt.pfad, name);
    stand.hatGeaendert();
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
  }
}

/// Umbenennen (im selben Ordner). -> neuer Pfad oder null
Future<String?> umbenennen(BuildContext context, UnterlagenStand stand, Datei d) async {
  final name = await textFragen(context, titel: 'Umbenennen', anfang: d.name, knopf: 'Umbenennen', hinweis: 'Umlaute und Leerzeichen sind erlaubt.');
  if (name == null || name.isEmpty || name == d.name || !context.mounted) return null;
  final ziel = d.ordner.isEmpty ? name : '${d.ordner}/$name';
  try {
    await stand.api.verschieben(d.pfad, ziel);
    stand.hatGeaendert();
    return ziel;
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
    return null;
  }
}

/// In einen anderen Ordner, in dem man schreiben darf. -> neuer Pfad oder null
Future<String?> verschieben(BuildContext context, UnterlagenStand stand, Datei d) async {
  final ziel = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => OrdnerWahl(stand: stand, ausser: d.ordner)));
  if (ziel == null || !context.mounted) return null;
  final nach = ziel.isEmpty ? d.name : '$ziel/${d.name}';
  try {
    await stand.api.verschieben(d.pfad, nach);
    stand.hatGeaendert();
    if (context.mounted) zeigeMeldung(context, 'Verschoben nach ${ziel.isEmpty ? 'oben' : ziel}.');
    return nach;
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
    return null;
  }
}

/// Neue Fassung hochladen; die bisherige wird zur frueheren Fassung. Mit
/// If-Match: hat inzwischen jemand anders geaendert, bricht es ab.
Future<bool> ersetzen(BuildContext context, UnterlagenStand stand, Datei d) async {
  final gewaehlt = await dateienWaehlen(context, hoechstens: 500 * 1024 * 1024, titel: 'Neue Fassung von ${d.name}');
  if (gewaehlt.isEmpty || !context.mounted) return false;
  final neu = gewaehlt.first;
  if (_endung(neu.name) != d.endung &&
      !await frage(context, 'Anderer Dateityp', '„${neu.name}“ ist kein .${d.endung}. Trotzdem als neue Fassung von „${d.name}“ ablegen?', ja: 'Ersetzen')) {
    return false;
  }
  if (!context.mounted) return false;
  try {
    await mitFortschritt(context, 'Neue Fassung wird hochgeladen',
        (f) => stand.api.hochladen(d.ordner, DateiDaten(name: d.name, bytes: neu.bytes, typ: neu.typ), ersetzen: true, etag: d.etag, fortschritt: f));
    stand.hatGeaendert();
    if (context.mounted) zeigeMeldung(context, 'Neue Fassung abgelegt. Die bisherige steht unter „Frühere Fassungen“.');
    return true;
  } on DateiKonflikt catch (k) {
    if (context.mounted) zeigeMeldung(context, k.text, fehler: true);
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
  }
  return false;
}

Future<bool> loeschen(BuildContext context, UnterlagenStand stand, Datei d) async {
  if (!await frage(context, 'In den Papierkorb?', '„${d.name}“ kommt in den Papierkorb und lässt sich ${stand.rechte.papierkorbTage} Tage lang zurückholen.',
      ja: 'Löschen', gefaehrlich: true)) {
    return false;
  }
  try {
    await stand.api.loeschen(d.pfad);
    stand.hatGeaendert();
    return true;
  } catch (e) {
    if (context.mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
    return false;
  }
}

/// Zielordner waehlen: nur Ordner, in denen man schreiben darf (ohne
/// Projektordner – die pflegt Rosenweg Projekte).
class OrdnerWahl extends StatefulWidget {
  const OrdnerWahl({super.key, required this.stand, this.pfad = '', this.ausser});
  final UnterlagenStand stand;
  final String pfad;

  /// Ordner, in dem die Datei schon liegt.
  final String? ausser;

  @override
  State<OrdnerWahl> createState() => _OrdnerWahlState();
}

class _OrdnerWahlState extends State<OrdnerWahl> {
  OrdnerInhalt? _inhalt;
  Object? _fehler;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden() async {
    setState(() => _fehler = null);
    try {
      final i = await widget.stand.api.ordner(widget.pfad);
      if (mounted) setState(() => _inhalt = i);
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = _inhalt;
    final hier = i != null && i.schreiben && i.projekt == null && widget.pfad != widget.ausser;
    return Scaffold(
      appBar: AppBar(title: Text(widget.pfad.isEmpty ? 'Ziel wählen' : widget.pfad.split('/').last)),
      body: _fehler != null
          ? FehlerAnzeige(text: fehlerText(_fehler!), nochmals: _laden)
          : i == null
              ? const LadeAnzeige()
              : ListView(
                  children: [
                    for (final o in i.ordner)
                      if (o.projekt == null && (o.schreiben || o.anzahl > 0 || i.pfad.isEmpty))
                        ListTile(
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(o.anzeige),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            final z = await Navigator.of(context)
                                .push<String>(MaterialPageRoute(builder: (_) => OrdnerWahl(stand: widget.stand, pfad: o.pfad, ausser: widget.ausser)));
                            if (z != null && context.mounted) Navigator.pop(context, z);
                          },
                        ),
                  ],
                ),
      bottomNavigationBar: widget.pfad.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: hier ? () => Navigator.pop(context, widget.pfad) : null,
                  icon: const Icon(Icons.drive_file_move_outlined),
                  label: Text(hier ? 'Hierher verschieben' : 'Hier nicht möglich'),
                ),
              ),
            ),
    );
  }
}
