/// The whole book this device holds: the hash-chained register and the
/// settings beside it.
///
/// A book is **immutable**. Every change returns a new book with one more row
/// appended; there is no method here that edits or removes a row, and adding
/// one would break the chain that makes the register worth keeping.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'catalog.dart';
import 'register.dart';
import 'settlement.dart';

/// Version of the stored document, so a later format change can migrate
/// instead of guessing.
const int bookFormatVersion = 1;

class Book {
  const Book({required this.register, required this.settings});

  /// A device with nothing on it yet.
  static const Book empty = Book(
    register: <RegisterEntry>[],
    settings: BookSettings(),
  );

  /// Every row ever written on this device, in book order, corrections
  /// included.
  final List<RegisterEntry> register;

  /// The price list and the depot's name. The only changeable part.
  final BookSettings settings;

  /// The rows that still stand, with corrected rows replaced.
  List<RegisterEntry> get standing => standingEntries(register);

  RegisterEntry? entryById(String id) {
    for (final e in register) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// The runs in this book, newest first.
  List<VanRun> get runs => runsIn(register);

  VanRun? runById(String id) {
    for (final r in runs) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// The rows of one run, in book order, corrections included.
  List<RegisterEntry> rowsOfRun(String runId) =>
      register.where((e) => e.runId == runId).toList();

  /// Both reconciliations for one run, replayed from the register.
  RunSettlement settle(String runId) =>
      settleRun(register, runId, currency: settings.currency);

  /// Every outlet's credit balance, over the whole book.
  List<OutletCredit> get outletCredit => outletCreditIn(register);

  /// Re-walks the hash chain over the whole register.
  ChainCheck get chain => verifyChain(register);

  /// The seal: the last row's hash, which stands for everything before it.
  String get seal => register.isEmpty ? genesisHash : register.last.hash;

  Book withEntry(RegisterEntry entry) =>
      Book(register: <RegisterEntry>[...register, entry], settings: settings);

  Book copyWith({BookSettings? settings}) =>
      Book(register: register, settings: settings ?? this.settings);

  Map<String, Object?> toJson() => <String, Object?>{
    'format': bookFormatVersion,
    'settings': settings.toJson(),
    'register': register.map((e) => e.toJson()).toList(),
  };

  /// Reads a stored book. Throws [FormatException] for anything it cannot
  /// read: a register that is half-understood is worse than one the app admits
  /// it cannot open.
  factory Book.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('the book is not an object');
    final format = raw['format'];
    if (format is! int) {
      throw const FormatException('the book does not say what format it is in');
    }
    if (format > bookFormatVersion) {
      throw FormatException(
        'this book was written by a newer version of the app (format $format) '
        'and this one would have to guess at it',
      );
    }
    final rowsRaw = raw['register'];
    if (rowsRaw != null && rowsRaw is! List) {
      throw const FormatException('the register is not a list');
    }
    return Book(
      register: <RegisterEntry>[
        for (final r in (rowsRaw as List? ?? const <Object?>[]))
          RegisterEntry.fromJson(r),
      ],
      settings: BookSettings.fromJson(raw['settings']),
    );
  }
}
