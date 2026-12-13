// SPDX-License-Identifier: GPL-3.0-or-later
//
// Bildschirmfotos mit den Vorfuehrdaten (Attrappe), nur auf Wunsch:
//   RW_FOTO=$HOME/Downloads flutter test test/bildschirmfoto_test.dart
// Laedt Roboto und die Material-Symbole aus dem Flutter-SDK, sonst zeigen
// Widget-Tests nur Kaesten. Muster: rosenweg-profil.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:rosenweg_unterlagen/app.dart';
import 'package:rosenweg_unterlagen/attrappe.dart';
import 'package:rosenweg_unterlagen/seiten/haupt.dart';

final ziel = Platform.environment['RW_FOTO'];

Future<void> schriften() async {
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final ordner = ['$sdk/artifacts/material_fonts', '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts']
      .map(Directory.new)
      .firstWhere((d) => d.existsSync(), orElse: () => Directory('/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts'));
  Future<void> laden(String familie, List<String> dateien) async {
    final l = FontLoader(familie);
    for (final d in dateien) {
      l.addFont(Future.value(ByteData.sublistView(File('${ordner.path}/$d').readAsBytesSync())));
    }
    await l.load();
  }

  await laden('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']);
  await laden('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

Future<void> foto(WidgetTester t, String datei) async {
  final rb = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  final bild = await t.runAsync(() => rb.toImage(pixelRatio: 2));
  final png = await t.runAsync(() => bild!.toByteData(format: ui.ImageByteFormat.png));
  File('$ziel/$datei').writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  setUpAll(() async {
    Protokoll.nurKonsole = true;
    AppVerweise.attrappe = const Stream.empty(); // kein Plugin in Tests
    if (ziel != null) await schriften();
  });

  Future<void> zeigen(WidgetTester t, Size groesse, {Phase? phase, Attrappe? attrappe, bool station = false, AppSpeicher? speicher}) async {
    t.view.physicalSize = groesse * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const SizedBox()); // frischer Baum
    final a = attrappe ?? Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: a);
    // Gruppenfarbe vor der Anmeldung anlegen (wie rosenwegStarten); abgemeldet bleibt sie in der Standardfarbe
    if (phase == null) s.farbe;
    await s.starten();
    if (phase != null) s.phase = phase;
    await t.pumpWidget(RepaintBoundary(
        child: RosenwegRahmen(
            sitzung: s, inhalt: (_) => Haupt(sitzung: s, transfer: a, station: station, speicher: speicher ?? AppSpeicher.imSpeicher()))));
    await t.runAsync(() => precacheImage(appAngaben.logo!, t.element(find.byType(MaterialApp))));
    for (final l in ['rosenweg-unterlagen-klein', 'rosenweg-unterlagen-verwaltung-klein', 'rosenweg-unterlagen-technik-klein']) {
      await t.runAsync(() => precacheImage(AssetImage('assets/logo/$l.png'), t.element(find.byType(MaterialApp))));
    }
    await t.pumpAndSettle();
  }

  Future<void> tippen(WidgetTester t, String text) async {
    await t.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  testWidgets('Fotos', (t) async {
    // Ausschuss STWEG 3 (blau), seit dem letzten Oeffnen ist einiges neu
    Future<AppSpeicher> mitNeu() async {
      final sp = AppSpeicher.imSpeicher();
      await sp.schreiben('zuletzt_geoeffnet:', DateTime.utc(2026, 11, 24).millisecondsSinceEpoch);
      return sp;
    }

    await zeigen(t, const Size(412, 860), speicher: await mitNeu());
    await foto(t, 'rosenweg-unterlagen-handy.png');
    await tippen(t, 'STWEG 3 – Rosenweg 9');
    await tippen(t, '06-protokolle');
    await foto(t, 'rosenweg-unterlagen-ordner.png');
    await t.tap(find.text('Hinzufügen'));
    await t.pumpAndSettle();
    await foto(t, 'rosenweg-unterlagen-hinzufuegen.png');
    await zeigen(t, const Size(412, 860), speicher: await mitNeu());
    await tippen(t, 'Neu (4)');
    await foto(t, 'rosenweg-unterlagen-neu.png');
    // Mieterin (rot): in STWEG 3 nur bewohner/
    await zeigen(t, const Size(412, 860), attrappe: Attrappe(gruppen: const ['r9-bewohner']));
    await tippen(t, 'STWEG 3 – Rosenweg 9');
    await foto(t, 'rosenweg-unterlagen-mieter.png');
    // Station, Technik (gruen)
    await zeigen(t, const Size(1200, 800), attrappe: Attrappe(gruppen: const ['technik']), station: true);
    await tippen(t, 'Suche');
    await t.enterText(find.byType(TextField), 'protokoll');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await foto(t, 'rosenweg-unterlagen-station.png');
    await zeigen(t, const Size(412, 860), phase: Phase.abgemeldet);
    await foto(t, 'rosenweg-unterlagen-anmelden.png');
  }, skip: ziel == null);
}
