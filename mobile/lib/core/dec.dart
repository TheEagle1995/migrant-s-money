/// Kurs arifmetikasi uchun fiksirlangan nuqtali son.
///
/// `double` ishlatilmaydi: 12046.92 / 1447.20 kabi hisobda oxirgi raqamlar
/// adashadi va million so'mda bu sezilarli bo'ladi. Backend'dagi
/// `src/domain/decimal.ts` bilan bir xil mantiq — yumalatish ham bir xil,
/// aks holda ilova va server boshqa raqam ko'rsatadi.
///
/// Qiymat = v / 10^s.
class Dec {
  final BigInt v;
  final int s;

  const Dec(this.v, this.s);

  static final Dec zero = Dec(BigInt.zero, 0);
  static final Dec one = Dec(BigInt.one, 0);

  static final List<BigInt> _pow10 = [BigInt.one];

  static BigInt _p10(int n) {
    if (n < 0) throw ArgumentError("Manfiy kasr: $n");
    while (_pow10.length <= n) {
      _pow10.add(_pow10.last * BigInt.from(10));
    }
    return _pow10[n];
  }

  /// Faqat `-?raqamlar[.raqamlar]`. Ming ajratgich ataylab rad etiladi —
  /// vergul qaysi roldaligi valyutaga qarab o'zgaradi.
  static Dec? tryParse(String? raw) {
    if (raw == null) return null;
    final t = raw.trim();
    if (!RegExp(r'^-?\d+(\.\d+)?$').hasMatch(t)) return null;

    final neg = t.startsWith('-');
    final body = neg ? t.substring(1) : t;
    final dot = body.indexOf('.');
    final intPart = dot < 0 ? body : body.substring(0, dot);
    final fracPart = dot < 0 ? '' : body.substring(dot + 1);
    final digits = intPart + fracPart;
    if (digits.isEmpty) return null;

    final value = BigInt.parse(digits);
    return Dec(neg ? -value : value, fracPart.length);
  }

  bool get isPositive => v > BigInt.zero;

  Dec operator *(Dec o) => Dec(v * o.v, s + o.s);

  /// Bo'lish — natija kasri berilishi shart. Yarimdan yuqorisi noldan
  /// uzoqlashtirib yumalatiladi (0.5 → 1, -0.5 → -1).
  Dec divide(Dec o, int scale) {
    if (o.v == BigInt.zero) throw ArgumentError("Nolga bo'lish");
    if (scale < 0) throw ArgumentError("Yaroqsiz kasr: $scale");

    final shift = scale + o.s - s;
    var num = v;
    var den = o.v;
    if (shift >= 0) {
      num *= _p10(shift);
    } else {
      den *= _p10(-shift);
    }

    final neg = (num.isNegative) != (den.isNegative);
    final an = num.abs();
    final ad = den.abs();

    final q = an ~/ ad;
    final r = an % ad;
    final rounded = (r * BigInt.two) >= ad ? q + BigInt.one : q;
    return Dec(neg ? -rounded : rounded, scale);
  }

  Dec rescale(int scale) {
    if (scale == s) return this;
    if (scale > s) return Dec(v * _p10(scale - s), scale);
    return divide(Dec.one, scale);
  }

  @override
  String toString() {
    final neg = v.isNegative;
    var abs = (neg ? -v : v).toString();
    if (abs.length < s + 1) {
      abs = abs.padLeft(s + 1, '0');
    }
    final body = s == 0 ? abs : '${abs.substring(0, abs.length - s)}.${abs.substring(abs.length - s)}';
    return neg ? '-$body' : body;
  }

  /// Faqat ko'rsatish uchun — pul hisobida ishlatilmaydi.
  double toDouble() => double.parse(toString());

  /// Ko'rsatish uchun: ortiqcha nollarni olib tashlaydi, lekin
  /// `minFrac` tagidan tushmaydi.
  String display({int maxFrac = 4, int minFrac = 2}) {
    var d = s > maxFrac ? rescale(maxFrac) : this;
    var out = d.toString();
    if (!out.contains('.')) {
      return minFrac > 0 ? '$out.${'0' * minFrac}' : out;
    }
    var parts = out.split('.');
    var frac = parts[1];
    while (frac.length > minFrac && frac.endsWith('0')) {
      frac = frac.substring(0, frac.length - 1);
    }
    return frac.isEmpty ? parts[0] : '${parts[0]}.$frac';
  }

  @override
  bool operator ==(Object other) {
    if (other is! Dec) return false;
    final m = s > other.s ? s : other.s;
    return rescale(m).v == other.rescale(m).v;
  }

  @override
  int get hashCode {
    // Teng qiymatlar bir xil hash berishi uchun normallashtiriladi
    var x = v;
    var sc = s;
    while (sc > 0 && x % BigInt.from(10) == BigInt.zero) {
      x = x ~/ BigInt.from(10);
      sc--;
    }
    return Object.hash(x, sc);
  }
}
