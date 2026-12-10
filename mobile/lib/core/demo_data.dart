/// Demo rejimi uchun ma'lumot — serverdagi registrning ko'chirmasi.
///
/// NIMA UCHUN KERAK: ilova mijoz, serversiz esa ko'rsatadigan hech narsasi
/// yo'q edi. Sinash uchun backend ko'tarishni talab qilish noto'g'ri —
/// ilova o'zi ishlaydigan holatda ochilishi kerak.
///
/// Bu yerdagi KURSLAR O'YLAB TOPILGAN. Ular valyutalarning taxminiy USD
/// kursidan hosil qilinadi va har bir kanal uchun deterministik ustama
/// qo'shiladi — ya'ni ekranda aqlga sig'adigan, lekin HAQIQIY BO'LMAGAN
/// raqamlar chiqadi. Ilovada bu har doim banner bilan aytiladi.

class DemoCountry {
  final String code;
  final String name;
  final String currency;
  final String flag;
  const DemoCountry(this.code, this.name, this.currency, this.flag);
}

const demoCountries = <String, DemoCountry>{
  'UZ': DemoCountry('UZ', "O'zbekiston", 'UZS', '🇺🇿'),
  'KR': DemoCountry('KR', 'Koreya', 'KRW', '🇰🇷'),
  'RU': DemoCountry('RU', 'Rossiya', 'RUB', '🇷🇺'),
  'KZ': DemoCountry('KZ', "Qozog'iston", 'KZT', '🇰🇿'),
  'KG': DemoCountry('KG', "Qirg'iziston", 'KGS', '🇰🇬'),
  'TJ': DemoCountry('TJ', 'Tojikiston', 'TJS', '🇹🇯'),
  'US': DemoCountry('US', 'AQSh', 'USD', '🇺🇸'),
  'TR': DemoCountry('TR', 'Turkiya', 'TRY', '🇹🇷'),
  'AE': DemoCountry('AE', 'BAA', 'AED', '🇦🇪'),
  'SA': DemoCountry('SA', 'Saudiya', 'SAR', '🇸🇦'),
  'QA': DemoCountry('QA', 'Qatar', 'QAR', '🇶🇦'),
  'KW': DemoCountry('KW', 'Kuvayt', 'KWD', '🇰🇼'),
  'IL': DemoCountry('IL', 'Isroil', 'ILS', '🇮🇱'),
  'PL': DemoCountry('PL', 'Polsha', 'PLN', '🇵🇱'),
  'CZ': DemoCountry('CZ', 'Chexiya', 'CZK', '🇨🇿'),
  'GB': DemoCountry('GB', 'Buyuk Britaniya', 'GBP', '🇬🇧'),
  'DE': DemoCountry('DE', 'Germaniya', 'EUR', '🇩🇪'),
  'IT': DemoCountry('IT', 'Italiya', 'EUR', '🇮🇹'),
  'FR': DemoCountry('FR', 'Fransiya', 'EUR', '🇫🇷'),
  'LT': DemoCountry('LT', 'Litva', 'EUR', '🇱🇹'),
  'LV': DemoCountry('LV', 'Latviya', 'EUR', '🇱🇻'),
  'SE': DemoCountry('SE', 'Shvetsiya', 'SEK', '🇸🇪'),
  'JP': DemoCountry('JP', 'Yaponiya', 'JPY', '🇯🇵'),
  'CN': DemoCountry('CN', 'Xitoy', 'CNY', '🇨🇳'),
  'MY': DemoCountry('MY', 'Malayziya', 'MYR', '🇲🇾'),
  'CA': DemoCountry('CA', 'Kanada', 'CAD', '🇨🇦'),
  'AZ': DemoCountry('AZ', 'Ozarbayjon', 'AZN', '🇦🇿'),
  'GE': DemoCountry('GE', 'Gruziya', 'GEL', '🇬🇪'),
};

/// 1 USD taxminan necha birlik. Faqat demo kurslarini hosil qilish uchun.
const demoPerUsd = <String, double>{
  'UZS': 12034, 'KRW': 1400, 'RUB': 80, 'KZT': 500, 'KGS': 87, 'TJS': 10.9,
  'USD': 1, 'EUR': 0.92, 'TRY': 40, 'AED': 3.67, 'SAR': 3.75, 'QAR': 3.64,
  'KWD': 0.31, 'ILS': 3.7, 'PLN': 4, 'CZK': 23, 'GBP': 0.79, 'SEK': 10.5,
  'JPY': 150, 'CNY': 7.1, 'MYR': 4.2, 'CAD': 1.36, 'AZN': 1.7, 'GEL': 2.7,
};

/// O'zbekistonga yuboruvchi davlatlar
const demoToUz = <String>[
  'RU', 'KR', 'KZ', 'TR', 'US', 'AE', 'SA', 'QA', 'KW', 'IL',
  'PL', 'CZ', 'GB', 'DE', 'JP', 'KG', 'TJ', 'AZ', 'GE', 'MY',
  'IT', 'FR', 'CA', 'SE', 'LT', 'LV', 'CN',
];

/// O'zbekistondan chiquvchi yo'nalishlar
const demoFromUz = <String>['RU', 'KR', 'KZ', 'TR', 'US', 'AE', 'DE', 'GB', 'CN', 'JP'];

/// Mintaqa ichidagi qo'shimcha yo'nalishlar
const demoExtraPairs = <List<String>>[
  ['RU', 'KG'], ['RU', 'TJ'], ['KZ', 'KG'],
];

/// Kanal: nomi, olish usuli, taxminiy tezlik
class DemoProvider {
  final String name;
  final String payout;
  final int etaMinutes;
  const DemoProvider(this.name, this.payout, this.etaMinutes);
}

const demoProviders = <String, List<DemoProvider>>{
  'KR': [
    DemoProvider('Toss', 'CARD', 120),
    DemoProvider('Sentbe', 'CARD', 240),
    DemoProvider('Hanpass', 'CASH_PICKUP', 360),
    DemoProvider('GME', 'CASH_DELIVERY', 1440),
    DemoProvider('Cross', 'CARD', 720),
    DemoProvider('WireBarley', 'BANK_ACCOUNT', 1440),
    DemoProvider('E9pay', 'CARD', 300),
    DemoProvider('GmoneyTrans', 'CASH_PICKUP', 480),
    DemoProvider('KEB Hana Bank', 'BANK_ACCOUNT', 2880),
  ],
  'RU': [
    DemoProvider('Korona Pay', 'CARD', 15),
    DemoProvider('Unistream', 'CASH_PICKUP', 60),
    DemoProvider('Zolotaya Korona', 'CARD', 30),
    DemoProvider('Contact', 'CASH_PICKUP', 120),
    DemoProvider('T-Bank', 'CARD', 20),
    DemoProvider('Sberbank', 'BANK_ACCOUNT', 1440),
    DemoProvider('Alfa-Bank', 'CARD', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'KZ': [
    DemoProvider('Kaspi', 'CARD', 20),
    DemoProvider('Korona Pay', 'CARD', 30),
    DemoProvider('Halyk Bank', 'BANK_ACCOUNT', 120),
    DemoProvider('Freedom Pay', 'CARD', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'US': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Paysend', 'CARD', 60),
    DemoProvider('TapTap Send', 'CARD', 30),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
    DemoProvider('MoneyGram', 'CASH_PICKUP', 60),
    DemoProvider('Ria Money', 'CASH_PICKUP', 120),
  ],
  'TR': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
    DemoProvider('Ria Money', 'CASH_PICKUP', 120),
    DemoProvider('Unistream', 'CARD', 120),
    DemoProvider('Paysend', 'CARD', 60),
  ],
  'AE': [
    DemoProvider('Al Ansari', 'CASH_PICKUP', 60),
    DemoProvider('LuLu Exchange', 'CASH_PICKUP', 60),
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'SA': [
    DemoProvider('Enjaz', 'CASH_PICKUP', 60),
    DemoProvider('stc pay', 'CARD', 30),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'QA': [
    DemoProvider('LuLu Exchange', 'CASH_PICKUP', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
    DemoProvider('MoneyGram', 'CASH_PICKUP', 60),
  ],
  'KW': [
    DemoProvider('LuLu Exchange', 'CASH_PICKUP', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
    DemoProvider('MoneyGram', 'CASH_PICKUP', 60),
  ],
  'IL': [
    DemoProvider('GMT', 'CASH_PICKUP', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
    DemoProvider('MoneyGram', 'CASH_PICKUP', 60),
  ],
  'PL': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Profee', 'CARD', 60),
    DemoProvider('Paysend', 'CARD', 60),
    DemoProvider('Revolut', 'BANK_ACCOUNT', 1440),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'CZ': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Profee', 'CARD', 60),
    DemoProvider('Ria Money', 'CASH_PICKUP', 120),
    DemoProvider('Revolut', 'BANK_ACCOUNT', 1440),
  ],
  'GB': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Revolut', 'BANK_ACCOUNT', 1440),
    DemoProvider('Paysend', 'CARD', 60),
    DemoProvider('TapTap Send', 'CARD', 30),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'DE': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Profee', 'CARD', 60),
    DemoProvider('Revolut', 'BANK_ACCOUNT', 1440),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'IT': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Profee', 'CARD', 60),
    DemoProvider('Ria Money', 'CASH_PICKUP', 120),
  ],
  'FR': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Profee', 'CARD', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'LT': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Profee', 'CARD', 60),
    DemoProvider('Revolut', 'BANK_ACCOUNT', 1440),
  ],
  'LV': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Profee', 'CARD', 60),
    DemoProvider('Revolut', 'BANK_ACCOUNT', 1440),
  ],
  'SE': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Profee', 'CARD', 60),
  ],
  'JP': [
    DemoProvider('SBI Remit', 'CARD', 180),
    DemoProvider('Seven Bank', 'BANK_ACCOUNT', 1440),
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
  ],
  'CN': [
    DemoProvider('Alipay', 'WALLET', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'MY': [
    DemoProvider('Merchantrade', 'CASH_PICKUP', 60),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'CA': [
    DemoProvider('Wise', 'BANK_ACCOUNT', 1440),
    DemoProvider('Remitly', 'CARD', 120),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'AZ': [
    DemoProvider('Korona Pay', 'CARD', 30),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'GE': [
    DemoProvider('Korona Pay', 'CARD', 30),
    DemoProvider('Western Union', 'CASH_PICKUP', 60),
  ],
  'KG': [
    DemoProvider('Korona Pay', 'CARD', 30),
    DemoProvider('MBANK', 'CARD', 20),
  ],
  'TJ': [
    DemoProvider('Korona Pay', 'CARD', 30),
    DemoProvider('Alif Bank', 'CARD', 60),
  ],
  'UZ': [
    DemoProvider('Humo', 'CARD', 60),
    DemoProvider('Uzcard', 'CARD', 60),
    DemoProvider('Payme', 'WALLET', 30),
    DemoProvider('Click', 'WALLET', 30),
    DemoProvider('TBC Bank', 'CARD', 60),
    DemoProvider('Uzum Bank', 'CARD', 60),
    DemoProvider('Kapitalbank', 'BANK_ACCOUNT', 1440),
    DemoProvider('SWIFT (bank)', 'BANK_ACCOUNT', 4320),
  ],
};

/// Mavjud yo'nalishlar ro'yxati: "KR-UZ" ko'rinishida
List<String> demoCorridorIds() {
  final out = <String>[];
  for (final c in demoToUz) {
    out.add('$c-UZ');
  }
  for (final c in demoFromUz) {
    out.add('UZ-$c');
  }
  for (final p in demoExtraPairs) {
    out.add('${p[0]}-${p[1]}');
  }
  return out;
}

/// Valyuta kasri — Money bilan bir xil bo'lishi kerak
int demoDecimals(String currency) {
  switch (currency) {
    case 'KRW':
    case 'JPY':
      return 0;
    case 'KWD':
      return 3;
    default:
      return 2;
  }
}

/// ~100 USD ga teng, 1/2/5 × 10ⁿ ko'rinishida yumaloqlangan namunaviy summa
BigInt demoSampleMinor(String currency) {
  final perUsd = demoPerUsd[currency] ?? 1;
  final raw = 100 * perUsd;
  final exp = (_log10(raw)).floor();
  final base = _pow10(exp);
  final candidates = [base, base * 2, base * 5, base * 10];
  var nice = candidates.first;
  for (final c in candidates) {
    if ((c - raw).abs() < (nice - raw).abs()) nice = c;
  }
  final factor = BigInt.from(10).pow(demoDecimals(currency));
  return BigInt.from(nice.round()) * factor;
}

double _log10(double v) {
  var n = 0.0;
  var x = v;
  while (x >= 10) {
    x /= 10;
    n += 1;
  }
  while (x < 1 && x > 0) {
    x *= 10;
    n -= 1;
  }
  return n;
}

double _pow10(int e) {
  var r = 1.0;
  for (var i = 0; i < e.abs(); i++) {
    r = e >= 0 ? r * 10 : r / 10;
  }
  return r;
}

/// Deterministik "soxta" tasodif: bir xil kirish doim bir xil chiqish beradi,
/// ya'ni ekrandagi raqamlar har ochganda sakrab ketmaydi.
double demoHash(String s) {
  var h = 2166136261;
  for (var i = 0; i < s.length; i++) {
    h ^= s.codeUnitAt(i);
    h = (h * 16777619) & 0xFFFFFFFF;
  }
  return (h % 1000) / 1000.0;
}

/// Qaysi davlatda pulni qaysi valyutada olish mumkin.
///
/// Backend'dagi `COUNTRIES[*].payoutCurrencies` bilan bir xil bo'lishi
/// kerak. O'zbekistonda so'm kartaga ham, dollar kartaga yoki naqd
/// dollarga ham tushadi — ko'pchilik aslida dollar oladi, shuning uchun
/// bu tanlov ilovada bo'lishi shart.
///
/// Birinchi element — standart. Faqat asosi bor joyga USD qo'shilgan.
const Map<String, List<String>> demoPayouts = {
  'UZ': ['UZS', 'USD'],
};

List<String> demoPayoutCurrencies(String countryCode) {
  final c = demoCountries[countryCode.toUpperCase()];
  final extra = demoPayouts[countryCode.toUpperCase()];
  if (extra != null) return extra;
  return c == null ? const ['USD'] : [c.currency];
}
