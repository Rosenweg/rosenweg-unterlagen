// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:rosenweg_unterlagen/abfrage.dart';
import 'package:rosenweg_unterlagen/app.dart';
import 'package:rosenweg_unterlagen/attrappe.dart';
import 'package:rosenweg_unterlagen/modelle.dart';
import 'package:rosenweg_unterlagen/pdf_aus_fotos.dart';
import 'package:rosenweg_unterlagen/seiten/haupt.dart';
import 'package:rosenweg_unterlagen/stand.dart';
import 'package:rosenweg_unterlagen/unterlagen_api.dart';
import 'package:rosenweg_unterlagen/verweis.dart';

const mieter = ['r9-bewohner'];
const verwaltung = ['stweg3-verwaltung'];

Future<void> sichtbar(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).last);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() {
    Protokoll.nurKonsole = true;
    AppVerweise.attrappe = const Stream.empty(); // kein Plugin in Tests
  });
  setUp(() => Benachrichtigung.attrappe = []);

  Future<(Attrappe, RosenwegSitzung, AppSpeicher)> zeigen(
    WidgetTester t, {
    Size groesse = const Size(412, 860),
    Attrappe? attrappe,
    bool geteilt = false,
    bool station = false,
    AppSpeicher? speicher,
  }) async {
    t.view.physicalSize = groesse;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final a = attrappe ?? Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: a);
    s.farbe; // wie rosenwegStarten: Gruppenfarbe vor der Anmeldung, dann folgt sie der Person
    await s.starten();
    s.geteiltesTelefon = geteilt;
    final sp = speicher ?? AppSpeicher.imSpeicher();
    await t.pumpWidget(const SizedBox()); // frischer Baum (keine offene Seite vom letzten Mal)
    await t.pumpWidget(RosenwegRahmen(sitzung: s, inhalt: (_) => Haupt(sitzung: s, transfer: a, station: station, speicher: sp)));
    await t.pumpAndSettle();
    return (a, s, sp);
  }

  Future<void> oeffnen(WidgetTester t, String text) async {
    await sichtbar(t, find.text(text));
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  testWidgets('Ausschuss: Ablage mit Bereichen, STWEG 3 mit Datum, Hinzufügen und Nummern-Vorlage', (t) async {
    final (a, _, _) = await zeigen(t);
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final b in ['Allgemein', 'Scans', 'STWEG 3 – Rosenweg 9', 'Projekte', 'reglement-siedlung.pdf']) {
      expect(find.text(b), findsOneWidget, reason: b);
    }
    expect(find.text('STWEG 5 – Rosenweg 5/6/8'), findsNothing, reason: 'fremde STWEG');
    expect(find.text('archiv'), findsNothing);
    expect(find.text('Papierkorb'), findsOneWidget);
    expect(find.text('Gemerkt'), findsOneWidget);
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    expect(find.text('06-protokolle'), findsOneWidget);
    expect(find.text('02-servicevertraege'), findsOneWidget);
    expect(find.textContaining('leer'), findsOneWidget);
    expect(find.text('notizen.txt'), findsOneWidget);
    expect(find.textContaining('15.11.2026'), findsOneWidget, reason: 'Datum der Datei');
    await t.tap(find.text('Hinzufügen'));
    await t.pumpAndSettle();
    expect(find.text('Datei hochladen'), findsOneWidget);
    expect(find.text('Mit der Kamera als PDF'), findsOneWidget);
    await t.tap(find.text('Neuer Ordner'));
    await t.pumpAndSettle();
    expect(find.text('Vorlage dieser STWEG'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, '06-protokolle'), findsNothing, reason: 'gibt es schon');
    await t.tap(find.widgetWithText(ActionChip, '04-versicherungen'));
    await t.pumpAndSettle();
    expect(a.anfragen.where((r) => r.pfad == '/api/documents/folder').single.koerper, {'parent': 'stweg3', 'name': '04-versicherungen'});
    expect(find.text('04-versicherungen'), findsOneWidget, reason: 'neu geladen');
  });

  testWidgets('Mieter (rot): in STWEG 3 nur bewohner/, nichts zum Ablegen, kein Papierkorb', (t) async {
    final (_, s, _) = await zeigen(t, attrappe: Attrappe(gruppen: mieter));
    expect(s.farbe.value, RosenwegGruppe.bewohner);
    expect(find.text('Papierkorb'), findsNothing);
    expect(find.text('Projekte'), findsNothing);
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    expect(find.text('bewohner'), findsOneWidget);
    expect(find.text('06-protokolle'), findsNothing);
    expect(find.text('notizen.txt'), findsNothing);
    expect(find.text('Hinzufügen'), findsNothing);
  });

  testWidgets('Farben: Ausschuss blau, Verwaltung nur mit „projekte“ = schreiben blau, Technik blau', (t) async {
    var (_, s, _) = await zeigen(t);
    expect(s.farbe.value, RosenwegGruppe.verwaltung);
    (_, s, _) = await zeigen(t, attrappe: Attrappe(gruppen: verwaltung, projekte: 'read'));
    expect(s.farbe.value, RosenwegGruppe.bewohner);
    (_, s, _) = await zeigen(t, attrappe: Attrappe(gruppen: verwaltung, projekte: 'write'));
    expect(s.farbe.value, RosenwegGruppe.verwaltung);
    (_, s, _) = await zeigen(t, attrappe: Attrappe(gruppen: const ['technik']));
    expect(s.farbe.value, RosenwegGruppe.verwaltung);
  });

  testWidgets('Projektordner nur lesend, mit Sprung in Rosenweg Projekte (E8)', (t) async {
    await zeigen(t);
    await oeffnen(t, 'Projekte');
    await oeffnen(t, 'dachsanierung');
    expect(find.textContaining('Projektordner: hier nur lesen'), findsOneWidget);
    expect(find.text('In Rosenweg Projekte öffnen'), findsOneWidget);
    expect(find.text('Hinzufügen'), findsNothing, reason: 'API erlaubt es, die App nicht');
  });

  testWidgets('Technik: Treiber und Systemdateien ausgeblendet, auf Wunsch alles', (t) async {
    final (a, _, _) = await zeigen(t, attrappe: Attrappe(gruppen: const ['technik']));
    expect(find.text('archiv'), findsOneWidget);
    await oeffnen(t, 'Allgemein');
    expect(find.text('drivers'), findsNothing);
    expect(find.textContaining('2 Einträge ausgeblendet'), findsOneWidget);
    // „Alles zeigen“ steht in den Einstellungen (Konto-Menue auf der Startseite)
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await einstellungenOeffnen(t);
    await zeile(t, find.textContaining('Alles zeigen'));
    await t.tap(find.textContaining('Alles zeigen'));
    await t.pumpAndSettle();
    Navigator.of(t.element(find.byType(RosenwegEinstellungenSeite))).pop();
    await t.pumpAndSettle();
    await oeffnen(t, 'Allgemein');
    expect(find.text('drivers'), findsOneWidget);
    expect(find.text('desktop.ini'), findsOneWidget);
    expect(a.anfragen.any((r) => r.pfad.contains('documents-ordner?path=allgemein&alles=1')), isTrue);
  });

  testWidgets('Einstellungen: Ordner mit Benachrichtigung sehen und ausschalten', (t) async {
    await zeigen(t);
    await oeffnen(t, 'Allgemein');
    await t.tap(find.byTooltip('Ordner'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bei neuen Dateien benachrichtigen'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 5)); // Meldung unten verschwinden lassen
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await einstellungenOeffnen(t);
    await zeile(t, find.text('allgemein'));
    await t.tap(find.text('allgemein'));
    await t.pumpAndSettle();
    expect(find.text('Noch für keinen Ordner eingeschaltet.'), findsOneWidget);
  });

  testWidgets('Neu seit dem letzten Öffnen: Zähler, Markierung', (t) async {
    final sp = AppSpeicher.imSpeicher();
    await sp.schreiben('zuletzt_geoeffnet:' /* Attrappe: ohne E-Mail der Anmeldung */, DateTime.utc(2026, 11, 24).millisecondsSinceEpoch);
    await zeigen(t, speicher: sp);
    expect(find.text('Neu (4)'), findsOneWidget);
    await t.tap(find.text('Neu (4)'));
    await t.pumpAndSettle();
    expect(find.text('Einladung Versammlung März 2027.docx'), findsOneWidget);
    expect(find.text('merkblatt-entsorgung-2026.pdf'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'Neu'), findsNWidgets(4));
    expect(find.text('jahresrechnung-2025.xlsx'), findsNothing);
  });

  testWidgets('Erstes Öffnen: nichts ist neu', (t) async {
    await zeigen(t);
    expect(find.text('Neu'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'Neu'), findsNothing);
  });

  testWidgets('Suche nach Name: Umlaute egal, Mieter findet keine Protokolle', (t) async {
    await zeigen(t);
    await t.tap(find.text('Suche'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'protokoll');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('2026-11-25-protokoll-ausschuss.pdf'), findsOneWidget);
    expect(find.textContaining('nicht im Inhalt'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'waschkueche');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('waschküche-regeln.pdf'), findsOneWidget);

    await zeigen(t, attrappe: Attrappe(gruppen: mieter));
    await t.tap(find.text('Suche'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '2026-11-25');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.textContaining('Nichts gefunden'), findsOneWidget);
  });

  testWidgets('Datei: PDF-Vorschau, Merken, frühere Fassungen; Office über die PDF-Vorschau', (t) async {
    final (a, _, _) = await zeigen(t);
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    await oeffnen(t, '06-protokolle');
    await oeffnen(t, '2026-11-25-protokoll-ausschuss.pdf');
    expect(find.byType(PdfAnsicht), findsOneWidget);
    await t.tap(find.byTooltip('Merken (auch ohne Netz)'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Nicht mehr merken'), findsOneWidget);
    await t.tap(find.byTooltip('Mehr'));
    await t.pumpAndSettle();
    await t.tap(find.text('Angaben und frühere Fassungen'));
    await t.pumpAndSettle();
    expect(find.text('Frühere Fassungen'), findsOneWidget);
    expect(find.textContaining('ersetzt von Erika Muster'), findsOneWidget);
    expect(find.byTooltip('Zurückholen (als eigene Datei)'), findsOneWidget);
    expect(find.textContaining('Gemerkt, Stand'), findsOneWidget);
    await t.tapAt(const Offset(200, 40));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await oeffnen(t, 'Einladung Versammlung März 2027.docx');
    expect(a.anfragen.any((r) => r.pfad.startsWith('/api/documents-preview?path=stweg3%2F06-protokolle%2FEinladung')), isTrue);
    expect(find.byType(PdfAnsicht), findsOneWidget);
  });

  testWidgets('Bedienung: Menü der Datei für Ausschuss und für Mieter', (t) async {
    await zeigen(t);
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    await oeffnen(t, 'notizen.txt');
    expect(find.text('Muster-Notiz\nZweite Zeile'), findsOneWidget);
    await t.tap(find.byTooltip('Mehr'));
    await t.pumpAndSettle();
    for (final p in ['In Nextcloud bearbeiten', 'Neue Fassung hochladen', 'Umbenennen', 'Verschieben', 'In den Papierkorb', 'Link kopieren']) {
      expect(find.text(p), findsOneWidget, reason: p);
    }
    await t.tap(find.text('Umbenennen'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Notizen Ausschuss.txt');
    await t.tap(find.widgetWithText(FilledButton, 'Umbenennen'));
    await t.pumpAndSettle();
    expect(find.text('Notizen Ausschuss.txt'), findsOneWidget, reason: 'Titel nachgeführt, Umlaute und Leerzeichen erlaubt');

    await zeigen(t, attrappe: Attrappe(gruppen: mieter));
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    await oeffnen(t, 'bewohner');
    await oeffnen(t, 'Hausordnung STWEG 3.pdf');
    await t.tap(find.byTooltip('Mehr'));
    await t.pumpAndSettle();
    expect(find.text('Umbenennen'), findsNothing);
    expect(find.text('In Nextcloud bearbeiten'), findsNothing);
    expect(find.text('Link kopieren'), findsOneWidget);
  });

  testWidgets('Löschen in den Papierkorb und zurückholen', (t) async {
    final (a, _, _) = await zeigen(t);
    await oeffnen(t, 'Allgemein');
    await oeffnen(t, 'merkblatt-entsorgung-2026.pdf');
    await t.tap(find.byTooltip('Mehr'));
    await t.pumpAndSettle();
    await t.tap(find.text('In den Papierkorb'));
    await t.pumpAndSettle();
    expect(find.textContaining('30 Tage lang zurückholen'), findsOneWidget);
    await t.tap(find.text('Löschen'));
    await t.pumpAndSettle();
    expect(a.anfragen.any((r) => r.methode == 'DELETE' && r.pfad == '/api/documents/allgemein/merkblatt-entsorgung-2026.pdf'), isTrue);
    expect(find.text('merkblatt-entsorgung-2026.pdf'), findsNothing);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Papierkorb'));
    await t.pumpAndSettle();
    expect(find.text('merkblatt-entsorgung-2026.pdf'), findsOneWidget);
    await t.tap(find.text('Zurückholen').first);
    await t.pumpAndSettle();
    expect(find.text('merkblatt-entsorgung-2026.pdf'), findsNothing);
  });

  testWidgets('Geteiltes Telefon: dieselben Rechte wie am eigenen Geraet, nur keine Benachrichtigungen', (t) async {
    await zeigen(t, geteilt: true);
    expect(find.text('Gemerkt'), findsOneWidget);
    expect(find.text('Papierkorb'), findsOneWidget);
    expect(find.textContaining('Geteiltes Telefon'), findsNothing);
    expect(find.textContaining('Benachrichtigungen für'), findsNothing);
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    expect(find.text('Hinzufügen'), findsOneWidget);
    await oeffnen(t, 'notizen.txt');
    expect(find.byTooltip('Teilen'), findsOneWidget);
    expect(find.byTooltip('Merken (auch ohne Netz)'), findsOneWidget);
  });

  testWidgets('Station: Ablegen ja, Merken und Teilen nein', (t) async {
    await zeigen(t, groesse: const Size(1280, 800), station: true);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Gemerkt'), findsNothing);
    expect(find.text('Papierkorb'), findsOneWidget);
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    expect(find.text('Hinzufügen'), findsOneWidget);
    await oeffnen(t, 'notizen.txt');
    expect(find.byTooltip('Teilen'), findsNothing);
  });

  testWidgets('Verweis rosenweg://unterlagen/datei/<id> öffnet die Datei, unbekannt meldet es', (t) async {
    final strom = StreamController<Uri>();
    AppVerweise.attrappe = strom.stream;
    addTearDown(() => AppVerweise.attrappe = const Stream.empty());
    await zeigen(t);
    strom.add(Uri.parse('rosenweg://unterlagen/datei/K00000000013'));
    await t.pumpAndSettle();
    expect(find.text('2026-11-25-protokoll-ausschuss.pdf'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    strom.add(Uri.parse('rosenweg://unterlagen/datei/XXXXXXXXXXXX'));
    await t.pumpAndSettle();
    expect(find.textContaining('gibt es nicht mehr'), findsOneWidget);
    await strom.close();
  });

  test('Hochladen: nie still überschreiben, Ersetzen mit If-Match', () async {
    final a = Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: a);
    await s.starten();
    final api = UnterlagenApi(s, transfer: a);
    final d = DateiDaten(name: 'notizen.txt', bytes: Uint8List.fromList(utf8.encode('neu')));
    await expectLater(api.hochladen('stweg3', d), throwsA(isA<DateiKonflikt>().having((k) => k.vorhanden, 'vorhanden', true)));
    expect(await api.hochladen('stweg3', DateiDaten(name: 'Ölheizung Wartung.pdf', bytes: Uint8List(3))), 'stweg3/Ölheizung Wartung.pdf');
    expect(a.hochgeladen['stweg3/Ölheizung Wartung.pdf'], {'If-None-Match': '*'});
    expect(a.anfragen.last.pfad, '/api/documents/stweg3/%C3%96lheizung%20Wartung.pdf');
    final alt = (await api.ordner('stweg3')).dateien.firstWhere((x) => x.name == 'notizen.txt');
    await expectLater(api.hochladen('stweg3', d, ersetzen: true, etag: '"falsch"'), throwsA(isA<DateiKonflikt>()));
    await api.hochladen('stweg3', d, ersetzen: true, etag: alt.etag);
    expect(a.hochgeladen['stweg3/notizen.txt'], {'If-Match': alt.etag});
    expect((await api.fassungen('stweg3/notizen.txt')).fassungen, hasLength(1));
  });

  test('Geteiltes Telefon: Dateien stückweise über den JSON-Weg (portal_bereich)', () async {
    final inhalt = Uint8List.fromList(List.generate(UnterlagenApi.stueckGroesse + 1000, (i) => i % 251));
    final fragen = <String>[];
    final api = RosenwegApi(_StueckTransport(inhalt, fragen));
    final d = await UnterlagenApi.stueckweise(api, '/api/documents/stweg3/a.pdf', 'a.pdf');
    expect(d.bytes, inhalt);
    expect(d.typ, 'application/pdf');
    expect(fragen, ['/api/documents/stweg3/a.pdf?portal_bereich=0-327679', '/api/documents/stweg3/a.pdf?portal_bereich=327680-655359']);
    final v = await UnterlagenApi.stueckweise(api, '/api/documents-preview?path=x.docx', 'x.pdf');
    expect(v.bytes.length, inhalt.length);
    expect(fragen.last, startsWith('/api/documents-preview?path=x.docx&portal_bereich='));
  });

  test('Hintergrund: nur gewählte Ordner, erstes Mal still, nichts doppelt', () async {
    final a = Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: a);
    await s.starten();
    final ui = AppSpeicher.imSpeicher();
    final k = HintergrundKontext(sitzung: s, speicher: AppSpeicher.imSpeicher(), imHintergrund: true);
    await unterlagenAbfrage(k, oberflaeche: ui);
    expect(a.anfragen.where((r) => r.pfad.startsWith('/api/documents-neu')), isEmpty, reason: 'ohne Ordner fragt sie nicht');
    await ui.schreiben(schluesselBenachrichtigen, ['stweg3/06-protokolle']);
    await unterlagenAbfrage(k, oberflaeche: ui);
    expect(Benachrichtigung.attrappe, isEmpty, reason: 'erstes Mal nur merken');
    a.neueDatei('stweg3/06-protokolle/2026-12-01-protokoll.pdf');
    a.neueDatei('stweg3/05-abrechnungen/nicht-gewaehlt.pdf');
    await unterlagenAbfrage(k, oberflaeche: ui);
    final b = Benachrichtigung.attrappe!;
    expect(b.map((x) => x.titel), ['Neu in 06-protokolle']);
    expect(b.single.text, '2026-12-01-protokoll.pdf');
    expect(verweisLesen(b.single.ziel!), isA<DateiVerweis>());
    Benachrichtigung.attrappe = [];
    await unterlagenAbfrage(k, oberflaeche: ui);
    expect(Benachrichtigung.attrappe, isEmpty, reason: 'nichts doppelt');
  });

  group('Hintergrund: Meldungen verschwinden still', () {
    const ordner = 'stweg3/06-protokolle';
    Future<({Attrappe a, AppSpeicher ui, HintergrundKontext k, _Stoerbar t})> start() async {
      final a = Attrappe();
      final t = _Stoerbar(a);
      final s = RosenwegSitzung(appAngaben, transport: t);
      await s.starten();
      final ui = AppSpeicher.imSpeicher();
      await ui.schreiben(schluesselBenachrichtigen, [ordner]);
      final k = HintergrundKontext(sitzung: s, speicher: AppSpeicher.imSpeicher(), imHintergrund: true);
      await unterlagenAbfrage(k, oberflaeche: ui);
      Benachrichtigung.attrappe = [];
      return (a: a, ui: ui, k: k, t: t);
    }

    List<String> texte() => [for (final b in Benachrichtigung.attrappe!) b.text];

    test('gelöscht oder aus dem Ordner verschoben: weg, der Rest bleibt', () async {
      final x = await start();
      for (final n in ['a', 'b', 'c']) {
        x.a.neueDatei('$ordner/$n.pdf');
      }
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(texte(), unorderedEquals(['a.pdf', 'b.pdf', 'c.pdf']));
      await x.a.senden('DELETE', '/api/documents/$ordner/a.pdf');
      await x.a.senden('POST', '/api/documents/move', koerper: {'from': '$ordner/b.pdf', 'to': 'stweg3/05-abrechnungen/b.pdf'});
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(texte(), ['c.pdf']);
    });

    test('Serverfehler und fremdes 404: nichts verschwindet, danach schon', () async {
      final x = await start();
      x.a.neueDatei('$ordner/a.pdf');
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      await x.a.senden('DELETE', '/api/documents/$ordner/a.pdf');
      for (final fehler in [500, 404]) {
        x.t.kennungFehler = fehler;
        await unterlagenAbfrage(x.k, oberflaeche: x.ui);
        expect(texte(), ['a.pdf'], reason: 'Fehler $fehler');
      }
      x.t.kennungFehler = null;
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(texte(), isEmpty);
    });

    test('Sammelmeldung: erst weg, wenn keine der Dateien mehr da ist', () async {
      final x = await start();
      for (var i = 0; i < 5; i++) {
        x.a.neueDatei('$ordner/n$i.pdf');
      }
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(Benachrichtigung.attrappe!.single.titel, '5 neue Unterlagen');
      for (var i = 0; i < 4; i++) {
        await x.a.senden('DELETE', '/api/documents/$ordner/n$i.pdf');
      }
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(Benachrichtigung.attrappe, hasLength(1));
      await x.a.senden('DELETE', '/api/documents/$ordner/n4.pdf');
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(Benachrichtigung.attrappe, isEmpty);
    });

    test('Ordner abgewählt: weg, auch wenn gar keiner mehr gewählt ist', () async {
      for (final wahl in [
        <String>[],
        ['stweg3/05-abrechnungen'],
      ]) {
        final x = await start();
        x.a.neueDatei('$ordner/a.pdf');
        await unterlagenAbfrage(x.k, oberflaeche: x.ui);
        expect(texte(), ['a.pdf']);
        await x.ui.schreiben(schluesselBenachrichtigen, wahl);
        await unterlagenAbfrage(x.k, oberflaeche: x.ui);
        expect(texte(), isEmpty, reason: '$wahl');
      }
    });

    test('Viele offene Meldungen: je Abfrage begrenzt, alle kommen an die Reihe', () async {
      final x = await start();
      for (var i = 0; i < 27; i++) {
        x.a.neueDatei('$ordner/v$i.pdf');
        if (i % 3 == 2) await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      }
      expect(Benachrichtigung.attrappe, hasLength(27));
      for (var i = 0; i < 27; i++) {
        await x.a.senden('DELETE', '/api/documents/$ordner/v$i.pdf');
      }
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(Benachrichtigung.attrappe, hasLength(27 - pruefungenJeLauf));
      await unterlagenAbfrage(x.k, oberflaeche: x.ui);
      expect(Benachrichtigung.attrappe, isEmpty);
    });
  });

  test('Verweise: Datei per Kennung, Ordner per Pfad mit Umlauten, Ziele', () {
    expect((verweisLesen(Uri.parse('rosenweg://unterlagen/datei/AbCdEf123_-x')) as DateiVerweis).id, 'AbCdEf123_-x');
    expect(verweisLesen(Uri.parse('rosenweg://unterlagen/datei/zu-kurz')), isNull);
    expect(verweisLesen(Uri.parse('rosenweg://andere/datei/AbCdEf123_-x')), isNull);
    expect((verweisLesen(ordnerLink('stweg3/06 Protokolle/März')) as OrdnerVerweis).pfad, 'stweg3/06 Protokolle/März');
    expect((verweisLesen(ordnerZiel('stweg3/../geheim')) as OrdnerVerweis).pfad, 'stweg3/geheim');
    expect((verweisLesen(dateiZiel(pfad: 'a/b c.pdf')) as DateiVerweis).pfad, 'a/b c.pdf');
    expect(verweisLesen(neuZiel), isA<NeuVerweis>());
    expect(dateiLink('AbCdEf123_-x').toString(), 'rosenweg://unterlagen/datei/AbCdEf123_-x');
  });

  test('Kamera-Scan: PDF aus JPEG mit richtiger Grösse', () {
    // kleinstes JPEG-Geruest: SOI, SOF0 (Hoehe 30, Breite 40, 3 Komponenten), EOI
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x1E, 0x00, 0x28, 0x03, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1, 0xFF, 0xD9]);
    expect(jpegGroesse(jpeg), (40, 30, 3));
    final pdf = latin1.decode(pdfAusJpegs([jpeg, jpeg]));
    expect(pdf, startsWith('%PDF-1.4'));
    expect(pdf, contains('/Count 2'));
    expect(pdf, contains('/MediaBox [0 0 842 595]'), reason: 'quer');
    expect(pdf, contains('/Filter /DCTDecode'));
    expect(pdf.trimRight(), endsWith('%%EOF'));
    expect(() => jpegGroesse(Uint8List.fromList([1, 2, 3, 4])), throwsFormatException);
  });

  test('Bilder als PDF am Computer: PNG wird JPEG, Drehung und Grösse stimmen', () {
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 300, height: 100)));
    final jpeg = bildAlsJpeg(png, maxKante: 150);
    expect(jpeg[0], 0xFF);
    expect(jpeg[1], 0xD8);
    expect(jpegGroesse(jpeg), (150, 50, 3), reason: 'lange Kante auf 150 verkleinert');
    expect(() => bildAlsJpeg(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    expect(latin1.decode(pdfAusJpegs([jpeg])), contains('/Count 1'));
  });

  testWidgets('Desktop: „Bilder als PDF“ statt Kamera im Hinzufügen-Menü', (t) async {
    RosenwegPlattform.plattformFuerTests = TargetPlatform.linux;
    addTearDown(() => RosenwegPlattform.plattformFuerTests = null);
    await zeigen(t);
    await oeffnen(t, 'STWEG 3 – Rosenweg 9');
    await t.tap(find.text('Hinzufügen'));
    await t.pumpAndSettle();
    expect(find.text('Datei hochladen'), findsOneWidget);
    expect(find.text('Bilder als PDF'), findsOneWidget);
    expect(find.text('Mit der Kamera als PDF'), findsNothing);
  });

  test('Modelle: Projekt, Ordner, Schreibrechte', () {
    expect(projektVon('projekte/dach/x.pdf'), 'dach');
    expect(projektVon('stweg3/x.pdf'), isNull);
    expect(const Schreibrechte(ziele: ['projekte/dach']).ablegen, isFalse);
    expect(const Schreibrechte(ziele: ['allgemein']).ablegen, isTrue);
    expect(tagText(DateTime(2026, 11, 28)), '28.11.2026');
  });

  test('Kennung, Ordner und Logo passen zusammen', () {
    expect(appAngaben.kennung, 'ch.rosenweg4303.unterlagen');
    expect(appAngaben.farbRechte, {'dokumente'});
    for (final f in ['', '-verwaltung']) {
      expect(File('assets/logo/${appAngaben.ordner}$f-512.png').existsSync(), isTrue);
      expect(File('assets/logo/${appAngaben.ordner}$f-klein.png').existsSync(), isTrue);
    }
  });
}

/// Antwortet wie die Telefonanlage mit Stuecken ({binaer: …}).
/// Leitet an die Attrappe weiter; Kennungs-Fragen scheitern auf Wunsch.
class _Stoerbar implements Transport {
  _Stoerbar(this.a);
  final Attrappe a;

  /// 500 = Fehler der API, 404 = fremde Seite (Proxy beim Neustart)
  int? kennungFehler;

  @override
  Future<ApiAntwort> senden(String methode, String pfad, {Object? koerper}) async {
    final f = kennungFehler;
    if (f != null && pfad.startsWith('/api/documents-kennung/')) return (status: f, json: f == 404 ? null : {'error': 'Fehler'});
    return a.senden(methode, pfad, koerper: koerper);
  }
}

class _StueckTransport implements Transport {
  _StueckTransport(this.inhalt, this.fragen);
  final Uint8List inhalt;
  final List<String> fragen;

  @override
  Future<ApiAntwort> senden(String methode, String pfad, {Object? koerper}) async {
    fragen.add(pfad);
    final m = RegExp(r'portal_bereich=(\d+)-(\d+)').firstMatch(pfad)!;
    final von = int.parse(m.group(1)!);
    final bis = [int.parse(m.group(2)!), inhalt.length - 1].reduce((a, b) => a < b ? a : b);
    return (
      status: 206,
      json: {
        'binaer': {
          'typ': 'application/pdf',
          'daten': base64Encode(inhalt.sublist(von, bis + 1)),
          'von': von,
          'bis': bis,
          'gesamt': inhalt.length,
          'name': 'inline; filename="a.pdf"',
        },
      },
    );
  }
}

/// Konto-Menue → „Einstellungen“ (Seite der Basis mit den Abschnitten der App).
Future<void> einstellungenOeffnen(WidgetTester t) async {
  await t.tap(find.byTooltip('Konto'));
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('konto-einstellungen')));
  await t.pumpAndSettle();
}

/// Auf der Einstellungsseite bis zur Zeile scrollen (die Abschnitte der App
/// stehen unter dem Rosenweg-Teil).
Future<void> zeile(WidgetTester t, Finder f) async {
  final liste = find.descendant(of: find.byType(RosenwegEinstellungenSeite), matching: find.byType(Scrollable));
  await t.scrollUntilVisible(f, 200, scrollable: liste.first);
  await t.pumpAndSettle();
}
