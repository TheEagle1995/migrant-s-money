/// Pul — har doim BigInt minor unit + valyuta kodi. double hech qachon.
///
/// Valyuta kasri hisobga olinadi: KRW kasrsiz, UZS va RUB ikki kasrli.
/// Shuning uchun 854000000 (tiyin) "8 540 000 so'm" bo'lib ko'rinadi.
class Money {
  final BigInt minor;
  final String currency;
  const Money(this.minor, this.currency);

  factory Money.uzs(BigInt v) => Money(v, 'UZS');
  factory Money.krw(BigInt v) => Money(v, 'KRW');

  static const Map<String, int> _digits = {
    'KRW': 0, 'JPY': 0, 'KWD': 3,
  };

  /// Ming va kasr ajratgichlari — valyutaga qarab.
  ///
  /// NEGA RO'YXAT: avval hammaga bo'shliq va vergul ishlatilgan edi, lekin
  /// backend har valyuta uchun o'z konventsiyasini qo'llaydi. Natijada
  /// ilova "144 720", server "144,720" ko'rsatardi — bitta son, ikki xil
  /// ko'rinish. CI testi shuni tutdi.
  /// `src/domain/currency.ts` dagi CURRENCIES bilan bir xil bo'lishi SHART.
  static const Map<String, List<String>> _separators = {
    // Vergul ming, nuqta kasr
    'KRW': [',', '.'], 'USD': [',', '.'], 'AED': [',', '.'], 'SAR': [',', '.'],
    'QAR': [',', '.'], 'KWD': [',', '.'], 'ILS': [',', '.'], 'GBP': [',', '.'],
    'JPY': [',', '.'], 'CNY': [',', '.'], 'MYR': [',', '.'], 'CAD': [',', '.'],
    'THB': [',', '.'],
    // Nuqta ming, vergul kasr
    'TRY': ['.', ','],
  };

  /// Standart — bo'shliq ming, vergul kasr (so'm, rubl, tenge, yevro...)
  static const List<String> _defaultSeparators = [' ', ','];

  static List<String> separatorsOf(String currency) =>
      _separators[currency] ?? _defaultSeparators;
  static const Map<String, String> _symbols = {
    'UZS': "so'm", 'KRW': '\u20A9', 'RUB': '\u20BD', 'KZT': '\u20B8',
    'USD': '\u0024', 'EUR': '\u20AC', 'TRY': '\u20BA', 'KGS': 'som',
    'TJS': 'SM', 'AED': 'AED', 'SAR': 'SAR', 'QAR': 'QAR', 'KWD': 'KWD',
    'ILS': '\u20AA', 'PLN': 'z\u0142', 'CZK': 'K\u010D', 'GBP': '\u00A3',
    'JPY': '\u00A5', 'CNY': '\u00A5', 'MYR': 'RM', 'CAD': 'C\u0024',
    'AZN': '\u20BC', 'GEL': '\u20BE', 'BYN': 'Br', 'THB': '\u0E3F', 'SEK': 'kr',
  };

  int get decimals => _digits[currency] ?? 2;

  /// Valyuta kasri — Money yasamasdan bilish kerak bo'lganda
  /// (dollar tayanchini hisoblashda).
  static int digitsOf(String currency) => _digits[currency] ?? 2;
  String get symbol => _symbols[currency] ?? currency;

  BigInt get _factor => BigInt.from(10).pow(decimals);

  /// 854000000 UZS -> "8 540 000", 144720 KRW -> "144,720"
  String get formatted {
    final sep = separatorsOf(currency);
    final group = sep[0];
    final dec = sep[1];

    final neg = minor.isNegative;
    final abs = neg ? -minor : minor;
    final whole = (abs ~/ _factor).toString();
    final buf = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) buf.write(group);
      buf.write(whole[i]);
    }
    var out = buf.toString();
    final frac = abs % _factor;
    if (decimals > 0 && frac != BigInt.zero) {
      out += dec + frac.toString().padLeft(decimals, '0');
    }
    return (neg ? '-' : '') + out;
  }

  String get display => '$formatted $symbol';

  /// Matndan o'qish — `src/domain/currency.ts` dagi `parseMinor` bilan
  /// BIR XIL qoidalar bo'yicha.
  ///
  /// Avvalgi versiya hamma raqamsiz belgini tashlab yuborardi, ya'ni
  /// "1000,50" so'm 100 050,00 bo'lib o'qilardi — 100 barobar xato.
  /// Ajratgich uzunligi bo'yicha taxmin qilish ham yetarli emas: KWD da
  /// "1.250" — 250 fils, "1,250" — 1250 dinor, ikkisi ham uch raqamli dum.
  /// Shuning uchun ajratgich valyuta odati bo'yicha talqin qilinadi.
  ///
  /// Shubhali matnda `null` qaytaradi — jimgina yaxlitlab noto'g'ri summa
  /// jo'natishdan ko'ra, foydalanuvchidan aniqlashtirish so'rash xavfsiz.
  static BigInt? parseMajor(String text, String currency) {
    final digits = _digits[currency] ?? 2;
    final sep = separatorsOf(currency);
    final groupChar = sep[0];
    final decChar = sep[1];

    // Bo'shliq, uzilmas bo'shliq va apostrof — ming ajratgichi sifatida
    var t = text.trim().replaceAll(RegExp('[\\s\u00a0\u202f\']'), '');
    if (t.isEmpty) return null;
    if (RegExp(r'[^\d.,]').hasMatch(t)) return null;

    var intPart = t;
    var fracPart = '';

    final lastComma = t.lastIndexOf(',');
    final lastDot = t.lastIndexOf('.');
    final sepPos = lastComma > lastDot ? lastComma : lastDot;

    if (sepPos != -1) {
      final sepChar = t[sepPos];
      final tail = t.substring(sepPos + 1);
      final head = t.substring(0, sepPos);
      final headHasDigits = head.replaceAll(RegExp(r'[.,]'), '').isNotEmpty;
      if (!RegExp(r'^\d+$').hasMatch(tail) || !headHasDigits) return null;

      final isDecimalChar = sepChar == decChar;
      final isGroupChar = sepChar == groupChar;

      if (digits == 0) {
        // Kasrsiz valyuta: 1-2 raqamli dum minglik guruhi bo'lmaydi,
        // demak kasr yozilgan — bu xato, jim yaxlitlamaymiz.
        if (tail.length <= 2) return null;
      } else if (isDecimalChar && tail.length <= digits) {
        intPart = head;
        fracPart = tail;
      } else if (!isGroupChar && tail.length <= 2) {
        // Boshqa odatdagi ajratgich — kasr deb olamiz
        intPart = head;
        fracPart = tail;
      } else if (isDecimalChar && tail.length > digits) {
        if (tail.length != 3) return null;
      }
    }

    intPart = intPart.replaceAll(RegExp(r'[.,]'), '');
    if (!RegExp(r'^\d+$').hasMatch(intPart)) return null;

    if (fracPart.isNotEmpty) {
      if (digits == 0) return null;
      if (fracPart.length > digits) return null;
    }

    final frac = fracPart.padRight(digits, '0');
    final v = BigInt.tryParse(intPart + frac);
    if (v == null || v <= BigInt.zero) return null;
    return v;
  }
}

BigInt normalizeTo(BigInt recv, BigInt sent, BigInt base) {
  if (sent <= BigInt.zero) {
    throw ArgumentError("Yuborilgan summa musbat bo'lishi kerak");
  }
  return (recv * base) ~/ sent;
}
