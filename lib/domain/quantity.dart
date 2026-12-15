/// Stock quantities for the van book.
///
/// A quantity is a **whole number of one named unit**, held in an `int`. There
/// are no fractions: a van salesman counts pieces, cases, bottles and packets,
/// and the number he counts at the back of the van has to be the same number
/// the settlement expects, with nothing to argue about after the decimal
/// point.
///
/// **A unit is part of the quantity and is never converted.** This app does not
/// know how many pieces are in your case, how many sachets are in your packet,
/// or what a bottle of your product weighs - that is the brand's business and
/// it changes per SKU and per pack change. Declare each SKU in the unit you
/// actually count on the van, and load, sell, return and count in that unit.
/// A sale in a unit the SKU was not loaded in is refused, not converted.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// The units a van salesman actually counts in.
///
/// Codes are stored in the book, in the hashed canonical form of every entry
/// and in exports, so they must not change. Adding a unit here is safe;
/// renaming a code is not.
enum QtyUnit {
  pcs('pcs', 'pieces'),
  cse('case', 'cases'),
  btl('btl', 'bottles'),
  pkt('pkt', 'packets'),
  sct('sachet', 'sachets'),
  kg('kg', 'kilograms'),
  ltr('ltr', 'litres'),
  bag('bag', 'bags');

  const QtyUnit(this.code, this.label);

  /// Short form, as written on the load sheet, e.g. `case`. Stored verbatim.
  final String code;

  /// Spelled out, for a settings list.
  final String label;

  /// Reads a stored unit code. Returns `null` for anything unknown rather than
  /// guessing: a book row whose unit cannot be read is a failure and has to
  /// surface as one.
  static QtyUnit? fromCode(String? code) {
    for (final u in QtyUnit.values) {
      if (u.code == code) return u;
    }
    return null;
  }
}

/// The largest quantity the book will hold. A van holds hundreds of cases, not
/// hundreds of thousands, so a bigger figure is a typing slip.
const int maxQty = 1000000;

/// `120 case`. The unit is never dropped: a bare number on a variance line is
/// how a case becomes a piece in an argument.
String formatQty(int qty, QtyUnit unit) => '$qty ${unit.code}';

/// A signed quantity, for a variance line: `-2 case`, `+3 pcs`.
String formatQtySigned(int qty, QtyUnit unit) =>
    qty > 0 ? '+$qty ${unit.code}' : '$qty ${unit.code}';

/// What came back from reading a quantity a person typed.
class QtyParse {
  const QtyParse.ok(this.qty) : problem = null;

  const QtyParse.failed(this.problem) : qty = 0;

  final int qty;

  /// `null` when the text was read.
  final String? problem;

  bool get isOk => problem == null;
}

/// Reads a typed quantity. Whole units only.
///
/// A decimal is **refused, not rounded**: if you need half a case, the SKU is
/// declared in the wrong unit. Zero is allowed, because "counted zero" is a
/// real and important count - it is not the same as not counted at all.
QtyParse parseQty(String text) {
  final cleaned = text.replaceAll(',', '').replaceAll(' ', '').trim();
  if (cleaned.isEmpty) return const QtyParse.failed('Write a quantity.');
  if (cleaned.contains('.')) {
    return const QtyParse.failed(
      'Quantities are whole units. If you need a part unit, declare the SKU in '
      'the unit you count it in.',
    );
  }
  if (cleaned.startsWith('-')) {
    return const QtyParse.failed(
      'A quantity cannot be negative. Record a return or a breakage instead.',
    );
  }
  final qty = int.tryParse(cleaned);
  if (qty == null) return const QtyParse.failed('A quantity is digits only.');
  if (qty > maxQty) {
    return const QtyParse.failed(
      'That quantity is larger than this book holds.',
    );
  }
  return QtyParse.ok(qty);
}
