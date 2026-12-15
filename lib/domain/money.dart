/// Money for the van book.
///
/// Every amount in this app is a whole number of **minor units** held in an
/// `int` - paise in India, centavos in the Philippines. There is no `double`
/// anywhere near an amount: a day's settlement is replayed from every invoice
/// on the run, and a shortage argued over a tenth of a paise is an argument
/// nobody can win.
///
/// **The rounding rule: this app never rounds.** Every amount it computes is a
/// sum or a whole-number multiple of amounts the salesman typed - line value is
/// `quantity * unit price`, both integers - so no division and no rounding mode
/// is involved. The one place a decimal could arrive is the keyboard, and there
/// an amount with more decimal places than the currency has is **refused, not
/// rounded** ([parseAmount]). `rounding_test.dart` holds that rule in place.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// The currencies this tool is built for, both of which have 100 minor units
/// in a major unit.
///
/// Codes are stored in the book and in exports, so they must not change. The
/// ISO code is used rather than the symbol because the app's text is plain
/// ASCII, which is what keeps it from fetching a font (see the README).
enum Currency {
  inr('INR', 'paise'),
  php('PHP', 'centavos');

  const Currency(this.code, this.minorName);

  /// `INR` or `PHP`. Stored verbatim.
  final String code;

  /// What one hundredth of a unit is called where the app is used.
  final String minorName;

  /// Minor units in one major unit. Both currencies have 100.
  int get minorPerMajor => 100;

  /// Decimal places the currency is written with.
  int get decimals => 2;

  /// Reads a stored currency code. Returns `null` for anything unknown rather
  /// than defaulting to one, because an amount in the wrong currency is worse
  /// than an amount the app admits it cannot read.
  static Currency? fromCode(String? code) {
    for (final c in Currency.values) {
      if (c.code == code) return c;
    }
    return null;
  }
}

/// The largest amount the book will hold, in minor units: ten crore major
/// units. A van run is a few lakh at the very most, so a figure above this is
/// a typing slip and is refused at the keyboard rather than stored.
const int maxAmountMinor = 1000000000;

/// Formats [minor] minor units as plain ASCII, e.g. `INR 12,345.60`.
///
/// Digits are grouped in threes, which is how a Philippine peso figure is
/// written and how most Indian billing software writes a rupee figure. No
/// currency symbol is used: the app's text is ASCII so that no font is ever
/// fetched for a glyph.
String formatMoney(int minor, Currency currency) =>
    '${currency.code} ${formatAmount(minor, currency)}';

/// The number on its own, without the currency code, e.g. `12,345.60`.
String formatAmount(int minor, Currency currency) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ currency.minorPerMajor;
  final rest = abs % currency.minorPerMajor;
  final digits = major.toString();
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  final fraction = rest.toString().padLeft(currency.decimals, '0');
  return '${negative ? '-' : ''}$grouped.$fraction';
}

/// A signed amount with its sign spelled out, for a variance line.
String formatSigned(int minor, Currency currency) => minor > 0
    ? '+${formatMoney(minor, currency)}'
    : formatMoney(minor, currency);

/// What came back from reading an amount a person typed.
class AmountParse {
  const AmountParse.ok(this.minor) : problem = null;

  /// The text could not be read as an amount in this currency. [problem] is
  /// for the operator, not for a log.
  const AmountParse.failed(this.problem) : minor = 0;

  /// The amount in minor units. Only meaningful when [problem] is null.
  final int minor;

  /// `null` when the text was read.
  final String? problem;

  bool get isOk => problem == null;
}

/// Reads an amount typed by a salesman into minor units.
///
/// Accepts `1234`, `1234.5`, `1,234.50`, `0`. **Refuses** anything with more
/// decimal places than the currency has, rather than rounding it: a figure the
/// app silently altered is a figure the salesman cannot check. Refuses a
/// negative amount - money moves in one direction per entry, and a correction
/// is a new entry, never a negative one.
AmountParse parseAmount(String text, Currency currency) {
  final cleaned = text.replaceAll(',', '').replaceAll(' ', '').trim();
  if (cleaned.isEmpty) return const AmountParse.failed('Write an amount.');
  if (cleaned.startsWith('-')) {
    return const AmountParse.failed(
      'An amount cannot be negative. Record the other side of the entry '
      'instead, or append a correction.',
    );
  }
  final parts = cleaned.split('.');
  if (parts.length > 2) {
    return const AmountParse.failed('That is not an amount.');
  }
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac = parts.length == 2 ? parts[1] : '';
  if (!_isDigits(whole) || (frac.isNotEmpty && !_isDigits(frac))) {
    return const AmountParse.failed('An amount is digits and one dot.');
  }
  if (frac.length > currency.decimals) {
    return AmountParse.failed(
      '${currency.code} is written with ${currency.decimals} decimal places. '
      'This app does not round an amount for you - write it exactly.',
    );
  }
  final major = int.tryParse(whole);
  if (major == null) return const AmountParse.failed('That number is too big.');
  final minorPart = frac.isEmpty
      ? 0
      : int.parse(frac.padRight(currency.decimals, '0'));
  final total = major * currency.minorPerMajor + minorPart;
  if (major > maxAmountMinor ~/ currency.minorPerMajor ||
      total > maxAmountMinor) {
    return const AmountParse.failed(
      'That amount is larger than this book holds.',
    );
  }
  return AmountParse.ok(total);
}

bool _isDigits(String s) {
  if (s.isEmpty) return false;
  for (final unit in s.codeUnits) {
    if (unit < 0x30 || unit > 0x39) return false;
  }
  return true;
}
