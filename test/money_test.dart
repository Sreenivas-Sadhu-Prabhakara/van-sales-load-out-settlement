import 'package:flutter_test/flutter_test.dart';
import 'package:van_settle/domain/money.dart';
import 'package:van_settle/domain/quantity.dart';
import 'package:van_settle/domain/register.dart';

/// Money is whole minor units, and **this app never rounds**. These tests are
/// the rounding rule: an amount that would need rounding is refused at the
/// keyboard, and every figure the app computes is a sum or a whole-number
/// multiple of amounts somebody typed.
void main() {
  group('reading an amount a salesman typed', () {
    test('whole and part amounts become minor units exactly', () {
      expect(parseAmount('1234', Currency.inr).minor, 123400);
      expect(parseAmount('1,234.50', Currency.inr).minor, 123450);
      expect(parseAmount('0.05', Currency.php).minor, 5);
      expect(parseAmount('0', Currency.inr).minor, 0);
      expect(parseAmount('.5', Currency.inr).minor, 50);
      expect(parseAmount(' 99.9 ', Currency.php).minor, 9990);
    });

    test('a third decimal place is REFUSED, never rounded', () {
      final result = parseAmount('10.005', Currency.inr);
      expect(result.isOk, isFalse);
      expect(result.problem, contains('does not round'));
      // The dangerous near-miss: both of these would round to the same paise.
      expect(parseAmount('10.004', Currency.inr).isOk, isFalse);
      expect(parseAmount('10.006', Currency.inr).isOk, isFalse);
    });

    test('nonsense and negatives are refused with a reason', () {
      expect(
        parseAmount('', Currency.inr).problem,
        contains('Write an amount'),
      );
      expect(parseAmount('abc', Currency.inr).problem, contains('digits'));
      expect(
        parseAmount('1.2.3', Currency.inr).problem,
        contains('not an amount'),
      );
      expect(
        parseAmount('-50', Currency.inr).problem,
        contains('cannot be negative'),
      );
      expect(
        parseAmount('99999999999', Currency.inr).problem,
        contains('larger than this book holds'),
      );
    });
  });

  group('showing an amount', () {
    test('formats in plain ASCII with the currency code, never a symbol', () {
      expect(formatMoney(123450, Currency.inr), 'INR 1,234.50');
      expect(formatMoney(5, Currency.php), 'PHP 0.05');
      expect(formatMoney(0, Currency.inr), 'INR 0.00');
      expect(formatMoney(-28000, Currency.inr), 'INR -280.00');
      expect(formatAmount(100000000, Currency.php), '1,000,000.00');
      expect(formatSigned(2500, Currency.inr), '+INR 25.00');
      for (final text in <String>[
        formatMoney(123450, Currency.inr),
        formatMoney(-5, Currency.php),
      ]) {
        expect(text.runes.every((r) => r < 0x80), isTrue);
      }
    });

    test('a round trip through text and back changes nothing', () {
      for (final minor in <int>[0, 1, 99, 100, 123456, 999999999]) {
        final text = formatAmount(minor, Currency.inr);
        expect(parseAmount(text, Currency.inr).minor, minor);
      }
    });
  });

  group('there is nothing to round', () {
    test('a line value is an integer multiple, exact at any size', () {
      const line = SaleLine(
        sku: 'BIS',
        unit: QtyUnit.pcs,
        qty: 777,
        unitPriceMinor: 1333,
      );
      expect(line.valueMinor, 777 * 1333);
      expect(line.valueMinor, 1035741);
    });

    test('a free line is worth nothing however many units it moves', () {
      const line = SaleLine(
        sku: 'BIS',
        unit: QtyUnit.pcs,
        qty: 999,
        unitPriceMinor: 0,
        isFree: true,
      );
      expect(line.valueMinor, 0);
    });

    test('a bill is the sum of its lines, to the paise', () {
      final entry = RegisterEntry.appendedTo(
        <RegisterEntry>[],
        id: 's1',
        kind: EntryKind.sale,
        runId: 'r',
        recordedAt: DateTime(2026, 6, 1, 9),
        outlet: 'Shop',
        invoiceNo: 'B-1',
        lines: const <SaleLine>[
          SaleLine(sku: 'A', unit: QtyUnit.pcs, qty: 3, unitPriceMinor: 333),
          SaleLine(sku: 'B', unit: QtyUnit.btl, qty: 7, unitPriceMinor: 6501),
          SaleLine(
            sku: 'C',
            unit: QtyUnit.pcs,
            qty: 2,
            unitPriceMinor: 0,
            isFree: true,
          ),
        ],
        cashMinor: 999,
        creditMinor: 1000,
      );
      expect(entry.billedMinor, 3 * 333 + 7 * 6501);
      expect(entry.billedMinor, 46506);
      expect(entry.accountedMinor, 1999);
      expect(entry.invoiceGapMinor, 44507);
    });
  });
}
