// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// PDF aus JPEG-Fotos (Kamera-Scan, Entscheid 28.11.2026: Blau laedt mit der
/// Kamera direkt ein PDF hoch). Jede Seite ein Foto in voller Seite, A4
/// hoch oder quer je nach Foto. Ohne weiteres Paket: JPEG geht unveraendert
/// als DCTDecode ins PDF.
Uint8List pdfAusJpegs(List<Uint8List> jpegs) {
  if (jpegs.isEmpty) throw ArgumentError('keine Seiten');
  final teile = <List<int>>[];
  var laenge = 0;
  final stellen = <int>[];
  void schreib(List<int> b) {
    teile.add(b);
    laenge += b.length;
  }

  void text(String s) => schreib(latin1.encode(s));
  final n = jpegs.length;
  // Objekte: 1 Katalog, 2 Seiten, je Seite: Seite, Inhalt, Bild
  final objekte = 2 + 3 * n;
  text('%PDF-1.4\n%\xe2\xe3\xcf\xd3\n');
  stellen.add(laenge);
  text('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
  stellen.add(laenge);
  final kinder = [for (var i = 0; i < n; i++) '${3 + 3 * i} 0 R'].join(' ');
  text('2 0 obj\n<< /Type /Pages /Kids [$kinder] /Count $n >>\nendobj\n');
  for (var i = 0; i < n; i++) {
    final (b, h, k) = jpegGroesse(jpegs[i]);
    final farbraum = k == 1 ? '/DeviceGray' : k == 4 ? '/DeviceCMYK' : '/DeviceRGB';
    final quer = b > h;
    final sb = quer ? 842.0 : 595.0, sh = quer ? 595.0 : 842.0;
    final f = [sb / b, sh / h].reduce((x, y) => x < y ? x : y);
    final w = b * f, hh = h * f;
    final x = (sb - w) / 2, y = (sh - hh) / 2;
    final seite = 3 + 3 * i, inhalt = seite + 1, bild = seite + 2;
    stellen.add(laenge);
    text('$seite 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${sb.toStringAsFixed(0)} ${sh.toStringAsFixed(0)}] '
        '/Contents $inhalt 0 R /Resources << /XObject << /Bild $bild 0 R >> >> >>\nendobj\n');
    final zeichnen = 'q ${w.toStringAsFixed(2)} 0 0 ${hh.toStringAsFixed(2)} ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} cm /Bild Do Q';
    stellen.add(laenge);
    text('$inhalt 0 obj\n<< /Length ${zeichnen.length} >>\nstream\n$zeichnen\nendstream\nendobj\n');
    stellen.add(laenge);
    text('$bild 0 obj\n<< /Type /XObject /Subtype /Image /Width $b /Height $h /ColorSpace $farbraum '
        '/BitsPerComponent 8 /Filter /DCTDecode /Length ${jpegs[i].length} >>\nstream\n');
    schreib(jpegs[i]);
    text('\nendstream\nendobj\n');
  }
  final xref = laenge;
  final s = StringBuffer('xref\n0 ${objekte + 1}\n0000000000 65535 f \n');
  for (final o in stellen) {
    s.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  s.write('trailer\n<< /Size ${objekte + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  text(s.toString());
  final out = BytesBuilder(copy: false);
  for (final t in teile) {
    out.add(t);
  }
  return out.takeBytes();
}

/// Breite, Hoehe und Farbkomponenten eines JPEG (SOF-Marker). Kein JPEG: [FormatException].
(int, int, int) jpegGroesse(Uint8List j) {
  if (j.length < 4 || j[0] != 0xFF || j[1] != 0xD8) throw const FormatException('kein JPEG');
  var i = 2;
  while (i + 9 < j.length) {
    if (j[i] != 0xFF) {
      i++;
      continue;
    }
    final m = j[i + 1];
    if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
      i += 2;
      continue;
    }
    final len = (j[i + 2] << 8) | j[i + 3];
    final sof = m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC;
    if (sof) {
      final h = (j[i + 5] << 8) | j[i + 6];
      final b = (j[i + 7] << 8) | j[i + 8];
      return (b, h, j[i + 9]);
    }
    i += 2 + len;
  }
  throw const FormatException('JPEG ohne Grössenangabe');
}

/// Beliebige Bilddatei (JPEG, PNG, WebP ...) als JPEG fuer [pdfAusJpegs]:
/// EXIF-Drehung uebernehmen, auf hoechstens [maxKante] Pixel verkleinern.
/// Am Computer gibt es keine Kamera, die schon ein passendes JPEG liefert.
/// Kein lesbares Bild: [FormatException].
Uint8List bildAlsJpeg(Uint8List bytes, {int maxKante = 2400, int qualitaet = 80}) {
  final b = img.decodeImage(bytes);
  if (b == null) throw const FormatException('kein lesbares Bild');
  var o = img.bakeOrientation(b);
  final lang = o.width > o.height ? o.width : o.height;
  if (lang > maxKante) o = o.width >= o.height ? img.copyResize(o, width: maxKante) : img.copyResize(o, height: maxKante);
  return img.encodeJpg(o, quality: qualitaet);
}
