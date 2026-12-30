/// Formats amounts to be shown to the user, always with `.` for the decimals
/// and `,` for the thousands, whatever the locale of the device is.
///
/// The results are only meant to be read. They can't be parsed back into a
/// number nor used to build a transaction.
class DisplayAmount {
  static const _significantDigits = 4;
  static const _unknownFiat = '\$_.__';

  /// A value in USD with two decimals, e.g. `$30,384.00`.
  static String fiat(double? value) {
    if (value == null || !value.isFinite) return _unknownFiat;
    if (value > 0 && value < 0.01) return '<\$0.01';
    // From 1e21 on toStringAsFixed uses scientific notation
    final fixed = value.abs() < 1e21
        ? value.toStringAsFixed(2)
        : BigInt.from(value).toString();
    final (:negative, :integer, :fraction) = _parse(fixed)!;
    final sign = negative ? '-' : '';
    return '$sign\$${_group(integer)}.${fraction.padRight(2, '0')}';
  }

  /// A token balance with up to two decimals, or up to four significant digits
  /// when it's below one. It's truncated, so that it never looks bigger than
  /// it is.
  static String tokenBalance(String? value) {
    final amount = _parse(value ?? '');
    if (amount == null) return '0';
    final (:negative, :integer, :fraction) = amount;

    var decimals = 2;
    if (integer == '0') {
      final leadingZeros = RegExp(r'^0*').stringMatch(fraction)!.length;
      decimals = leadingZeros + _significantDigits;
    }
    return _join(
      negative: negative,
      integer: integer,
      fraction: fraction.length > decimals
          ? fraction.substring(0, decimals)
          : fraction,
    );
  }

  /// A token amount with all its decimals, neither rounded nor truncated.
  ///
  /// [decimals] are those of the token, if known. Any digit after them can't be
  /// sent, so it's left out.
  static String exact(String? value, {int? decimals}) {
    final amount = _parse(value ?? '');
    if (amount == null) return '0';
    final (:negative, :integer, :fraction) = amount;
    return _join(
      negative: negative,
      integer: integer,
      fraction: decimals != null && fraction.length > decimals
          ? fraction.substring(0, decimals)
          : fraction,
    );
  }

  static String _join({
    required bool negative,
    required String integer,
    required String fraction,
  }) {
    final decimals = fraction.replaceFirst(RegExp(r'0+$'), '');
    final number = decimals.isEmpty
        ? _group(integer)
        : '${_group(integer)}.$decimals';
    return negative && number != '0' ? '-$number' : number;
  }

  static String _group(String integer) => integer.replaceAllMapped(
    RegExp(r'\d(?=(?:\d{3})+$)'),
    (match) => '${match[0]},',
  );

  static final _number = RegExp(r'^(-?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$');

  /// The largest exponent of a double is 308, and the smallest one is -324.
  static const _maxExponent = 400;

  /// Splits a decimal number, with or without exponent, without converting it
  /// to a double. Returns `null` if it's not a number.
  static ({bool negative, String integer, String fraction})? _parse(
    String value,
  ) {
    final match = _number.firstMatch(value.trim());
    if (match == null) return null;
    var integer = match[2]!;
    var fraction = match[3] ?? '';
    if (integer.isEmpty && fraction.isEmpty) return null;

    final exponent = int.tryParse(match[4] ?? '0');
    if (exponent == null || exponent.abs() > _maxExponent) return null;
    if (exponent > 0) {
      fraction = fraction.padRight(exponent, '0');
      integer += fraction.substring(0, exponent);
      fraction = fraction.substring(exponent);
    } else if (exponent < 0) {
      integer = integer.padLeft(-exponent, '0');
      final split = integer.length + exponent;
      fraction = integer.substring(split) + fraction;
      integer = integer.substring(0, split);
    }

    integer = integer.replaceFirst(RegExp(r'^0+'), '');
    return (
      negative: match[1] == '-',
      integer: integer.isEmpty ? '0' : integer,
      fraction: fraction,
    );
  }
}
