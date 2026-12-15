/// The SKU list and the book's own settings.
///
/// This is the only part of the book that can be **changed**. It is not
/// evidence: it is the salesman's price list and the depot's name. Everything
/// that happens on a run is written into the register (`register.dart`), and
/// every register row carries the SKU code, the unit and the price it was
/// billed at, so editing a price here never moves a figure in a past
/// settlement.
///
/// Because of that, nothing in the settlement needs the catalogue: a run whose
/// SKU was later taken off the list still reconciles, and the screen shows the
/// SKU code where it no longer has a name.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'money.dart';
import 'quantity.dart';

/// One line of the salesman's price list.
class Sku {
  const Sku({
    required this.code,
    required this.name,
    required this.unit,
    required this.priceMinor,
  });

  /// The SKU code as the distributor writes it, e.g. `BIS-200G`. Upper-cased
  /// and trimmed by [problemWith] before it is stored; it is the key every
  /// register row refers to.
  final String code;

  /// What a shopkeeper calls it, e.g. `Glucose biscuit 200g`.
  final String name;

  /// The unit it is loaded, sold, returned and counted in. Never converted.
  final QtyUnit unit;

  /// The price of **one unit**, in minor units of the book's currency. Copied
  /// onto a sale line when the sale is written, so a later price change cannot
  /// reach back into a settled day.
  final int priceMinor;

  Sku copyWith({String? name, QtyUnit? unit, int? priceMinor}) => Sku(
    code: code,
    name: name ?? this.name,
    unit: unit ?? this.unit,
    priceMinor: priceMinor ?? this.priceMinor,
  );

  /// Why this SKU cannot be stored, or `null`.
  static String? problemWith({
    required String code,
    required String name,
    required int priceMinor,
  }) {
    if (code.trim().isEmpty) return 'Write the SKU code.';
    if (code.trim().length > 32) return 'That SKU code is too long.';
    if (name.trim().isEmpty) return 'Write what the SKU is called.';
    if (priceMinor < 0) return 'A price cannot be negative.';
    if (priceMinor > maxAmountMinor) return 'That price is too large.';
    return null;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'code': code,
    'name': name,
    'unit': unit.code,
    'priceMinor': priceMinor,
  };

  /// Reads a stored SKU. Throws [FormatException] rather than guessing a unit
  /// or a price, so that an unreadable book is reported and not half-opened.
  factory Sku.fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('an SKU is not an object');
    final unit = QtyUnit.fromCode(raw['unit'] as String?);
    if (unit == null) {
      throw FormatException('unknown unit "${raw['unit']}" on an SKU');
    }
    final price = raw['priceMinor'];
    if (price is! int) {
      throw const FormatException('an SKU price is not a whole number');
    }
    return Sku(
      code: (raw['code'] as String? ?? '').trim(),
      name: raw['name'] as String? ?? '',
      unit: unit,
      priceMinor: price,
    );
  }
}

/// The book's settings. Small on purpose.
///
/// There is deliberately **no cash tolerance setting**. A tolerance is how a
/// shortage becomes invisible: this app shows every gap, however small, and
/// leaves the judgement to the people settling the day.
class BookSettings {
  const BookSettings({
    this.currency = Currency.inr,
    this.depotName = '',
    this.skus = const <Sku>[],
  });

  final Currency currency;

  /// The distributor or depot the van loads from. Shown on the settlement
  /// sheet so a printed copy says whose run it was.
  final String depotName;

  /// The price list, in the order the salesman keeps it.
  final List<Sku> skus;

  Sku? skuByCode(String code) {
    final key = code.trim().toUpperCase();
    for (final s in skus) {
      if (s.code.toUpperCase() == key) return s;
    }
    return null;
  }

  /// The SKU's name if it is still on the list, otherwise its code. Used
  /// everywhere a figure is shown, so a deleted SKU reads as the code it was
  /// written under instead of as a blank.
  String nameFor(String code) => skuByCode(code)?.name ?? code;

  BookSettings copyWith({
    Currency? currency,
    String? depotName,
    List<Sku>? skus,
  }) => BookSettings(
    currency: currency ?? this.currency,
    depotName: depotName ?? this.depotName,
    skus: skus ?? this.skus,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'currency': currency.code,
    'depotName': depotName,
    'skus': skus.map((s) => s.toJson()).toList(),
  };

  factory BookSettings.fromJson(Object? raw) {
    if (raw == null) return const BookSettings();
    if (raw is! Map) throw const FormatException('settings are not an object');
    final currency = Currency.fromCode(raw['currency'] as String?);
    if (currency == null) {
      throw FormatException('unknown currency "${raw['currency']}"');
    }
    final skusRaw = raw['skus'];
    if (skusRaw != null && skusRaw is! List) {
      throw const FormatException('the SKU list is not a list');
    }
    return BookSettings(
      currency: currency,
      depotName: raw['depotName'] as String? ?? '',
      skus: <Sku>[
        for (final s in (skusRaw as List? ?? const <Object?>[]))
          Sku.fromJson(s),
      ],
    );
  }
}
