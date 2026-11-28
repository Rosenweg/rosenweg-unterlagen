// SPDX-License-Identifier: GPL-3.0-or-later
/// Verweise auf Unterlagen (Entscheid E9 28.11.2026): Dateien ueber die
/// stabile Kennung, Ordner ueber den Pfad. Gleiche Form wie Rosenweg
/// Projekte sie setzt:
///
/// * `rosenweg://unterlagen/datei/<kennung>` (12 Zeichen, `/api/documents-kennung/:id`)
/// * `rosenweg://unterlagen/ordner/<pfad>` (Pfad je Teil kodiert)
///
/// Ziele von Benachrichtigungen haben dieselbe Form ohne Schema:
/// `datei/<kennung>`, `datei-pfad/<pfad>`, `ordner/<pfad>`, `neu`.
library;

sealed class Verweis {
  const Verweis();
}

class DateiVerweis extends Verweis {
  const DateiVerweis({this.id, this.pfad});
  final String? id;

  /// Rueckfall, wenn es (noch) keine Kennung gibt.
  final String? pfad;
}

class OrdnerVerweis extends Verweis {
  const OrdnerVerweis(this.pfad);
  final String pfad;
}

class NeuVerweis extends Verweis {
  const NeuVerweis();
}

final _kennung = RegExp(r'^[A-Za-z0-9_-]{12}$');

String _pfadKodiert(String p) => p.split('/').map(Uri.encodeComponent).join('/');

/// Link fuer eine Datei (mit Kennung) oder null.
Uri? dateiLink(String? id) => id == null ? null : Uri.parse('rosenweg://unterlagen/datei/$id');

Uri ordnerLink(String pfad) => Uri.parse('rosenweg://unterlagen/ordner/${_pfadKodiert(pfad)}');

/// Ziel einer Benachrichtigung (ohne Schema).
String dateiZiel({String? id, required String pfad}) => id != null ? 'datei/$id' : 'datei-pfad/${_pfadKodiert(pfad)}';
String ordnerZiel(String pfad) => 'ordner/${_pfadKodiert(pfad)}';
const neuZiel = 'neu';

/// Link (rosenweg://unterlagen/…) oder Ziel (datei/…) lesen; null = unbekannt.
Verweis? verweisLesen(Object roh) {
  final String rest;
  if (roh is Uri) {
    if (roh.scheme != 'rosenweg' || roh.host != 'unterlagen') return null;
    rest = roh.path.replaceFirst(RegExp(r'^/+'), '');
  } else {
    rest = '$roh'.replaceFirst(RegExp(r'^/+'), '');
  }
  String decodiert(String s) {
    try {
      return s.split('/').map(Uri.decodeComponent).where((t) => t.isNotEmpty && t != '.' && t != '..').join('/');
    } catch (_) {
      return '';
    }
  }

  if (rest == neuZiel) return const NeuVerweis();
  if (rest.startsWith('datei/')) {
    final id = rest.substring(6);
    return _kennung.hasMatch(id) ? DateiVerweis(id: id) : null;
  }
  if (rest.startsWith('datei-pfad/')) {
    final p = decodiert(rest.substring(11));
    return p.isEmpty ? null : DateiVerweis(pfad: p);
  }
  if (rest == 'ordner' || rest == 'ordner/') return const OrdnerVerweis('');
  if (rest.startsWith('ordner/')) return OrdnerVerweis(decodiert(rest.substring(7)));
  return null;
}
