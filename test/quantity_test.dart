import 'package:flutter_test/flutter_test.dart';
import 'package:van_settle/domain/quantity.dart';

/// Quantities are whole units of one named unit, and the unit never leaves the
/// figure. A variance line without its unit is how a case becomes a piece in
/// an argument about somebody's pay.
void main() {
  test('whole units are read, decimals are refused rather than rounded', () {
    expect(parseQty('120').qty, 120);
    expect(parseQty('1,200').qty, 1200);
    expect(parseQty('0').qty, 0, reason: 'counted zero is a real count');
    expect(parseQty('2.5').problem, contains('whole units'));
    expect(parseQty('-3').problem, contains('cannot be negative'));
    expect(parseQty('').problem, contains('Write a quantity'));
    expect(parseQty('ten').problem, contains('digits only'));
    expect(
      parseQty('9999999').problem,
      contains('larger than this book holds'),
    );
  });

  test('a quantity is always shown with its unit', () {
    expect(formatQty(120, QtyUnit.cse), '120 case');
    expect(formatQty(0, QtyUnit.pcs), '0 pcs');
    expect(formatQtySigned(-2, QtyUnit.btl), '-2 btl');
    expect(formatQtySigned(3, QtyUnit.kg), '+3 kg');
  });

  test('unit codes are stable, and an unknown code is never guessed at', () {
    expect(QtyUnit.fromCode('case'), QtyUnit.cse);
    expect(QtyUnit.fromCode('sachet'), QtyUnit.sct);
    expect(QtyUnit.fromCode('crate'), isNull);
    expect(QtyUnit.fromCode(null), isNull);
    // These codes are written into hashed rows: changing one would make every
    // existing book read as tampered with.
    expect(QtyUnit.values.map((u) => u.code).toList(), <String>[
      'pcs',
      'case',
      'btl',
      'pkt',
      'sachet',
      'kg',
      'ltr',
      'bag',
    ]);
  });
}
