import 'package:flutter_test/flutter_test.dart';
import 'package:chiroq/core/money.dart';

/// Ilova va server bitta sonni BIR XIL ko'rsatishi va BIR XIL o'qishi kerak.
///
/// Bu fayl `src/domain/currency.spec.ts` dagi kutilgan qiymatlarni
/// takrorlaydi. CI bitta nomuvofiqlikni allaqachon tutdi: Dart KRW ni
/// "144 720" deb, backend "144,720" deb formatlagan edi — bitta son,
/// ikki xil ko'rinish. Shu testlar shuni qaytib kelishiga yo'l qo'ymaydi.
void main() {
  group('formatlash — valyuta konventsiyasi', () {
    test('vergul ming, nuqta kasr: KRW, USD, JPY', () {
      expect(Money(BigInt.from(144720), 'KRW').formatted, '144,720');
      expect(Money(BigInt.from(1000000), 'KRW').formatted, '1,000,000');
      expect(Money(BigInt.from(71050), 'USD').formatted, '710.50');
      expect(Money(BigInt.from(100000), 'USD').formatted, '1,000');
      expect(Money(BigInt.from(12345), 'JPY').formatted, '12,345');
    });

    test('bo\'shliq ming, vergul kasr: UZS, RUB, KZT, EUR', () {
      expect(Money(BigInt.from(854000000), 'UZS').formatted, '8 540 000');
      expect(Money(BigInt.from(120469250), 'UZS').formatted, '1 204 692,50');
      expect(Money(BigInt.from(1524000), 'RUB').formatted, '15 240');
      expect(Money(BigInt.from(100050), 'EUR').formatted, '1 000,50');
    });

    test('nuqta ming, vergul kasr: TRY', () {
      expect(Money(BigInt.from(100050), 'TRY').formatted, '1.000,50');
    });

    test('kasr nol bo\'lsa ko\'rsatilmaydi', () {
      expect(Money(BigInt.from(120469200), 'UZS').formatted, '1 204 692');
      expect(Money(BigInt.from(100000), 'USD').formatted, '1,000');
    });

    test('uch kasrli valyuta', () {
      expect(Money(BigInt.from(30600), 'KWD').formatted, '30.600');
      expect(Money(BigInt.from(1250), 'KWD').formatted, '1.250');
    });

    test('manfiy son', () {
      expect(Money(BigInt.from(-144720), 'KRW').formatted, '-144,720');
    });

    test('noma\'lum valyutada standart konventsiya', () {
      expect(Money.separatorsOf('XYZ'), [' ', ',']);
    });
  });

  group('o\'qish — backend bilan bir xil qoidalar', () {
    test('oddiy son', () {
      expect(Money.parseMajor('100000', 'KRW'), BigInt.from(100000));
      expect(Money.parseMajor('1000', 'UZS'), BigInt.from(100000));
    });

    test('ming ajratgichini tushunadi', () {
      expect(Money.parseMajor('144,720', 'KRW'), BigInt.from(144720));
      expect(Money.parseMajor('1 204 692', 'UZS'), BigInt.from(120469200));
      expect(Money.parseMajor('1 204 692', 'UZS'), BigInt.from(120469200));
    });

    test('KASRNI TASHLAB YUBORMAYDI — avval 100 barobar xato berardi', () {
      // "1000,50" so'm = 1000 so'm 50 tiyin = 100050 tiyin.
      // Avvalgi versiya hamma belgini tashlab 100050 × 100 = 10005000
      // qaytarardi, ya'ni 100 050 so'm.
      expect(Money.parseMajor('1000,50', 'UZS'), BigInt.from(100050));
      expect(Money.parseMajor('1 204 692,50', 'UZS'), BigInt.from(120469250));
    });

    test('aylanib qaytganda o\'zgarmaydi', () {
      for (final c in ['UZS', 'KRW', 'USD', 'RUB', 'TRY', 'KWD']) {
        for (final v in [1, 1000, 144720, 120469250]) {
          final m = Money(BigInt.from(v), c);
          expect(Money.parseMajor(m.formatted, c), m.minor,
              reason: '$c $v → "${m.formatted}"');
        }
      }
    });

    test('kasrsiz valyutada kasr yozilsa rad etadi — jim yaxlitlamaydi', () {
      expect(Money.parseMajor('1000.5', 'KRW'), isNull);
      expect(Money.parseMajor('1000,50', 'KRW'), isNull);
    });

    test('KWD: ajratgich valyuta odati bo\'yicha talqin qilinadi', () {
      // Uch kasrli: nuqta kasr, vergul ming
      expect(Money.parseMajor('1.250', 'KWD'), BigInt.from(1250));
      expect(Money.parseMajor('1,250', 'KWD'), BigInt.from(1250000));
    });

    test('juda uzun kasrni rad etadi', () {
      expect(Money.parseMajor('100,1234', 'UZS'), isNull);
    });

    test('harf yoki bo\'sh matnni rad etadi', () {
      expect(Money.parseMajor('abc', 'UZS'), isNull);
      expect(Money.parseMajor('', 'UZS'), isNull);
      expect(Money.parseMajor('   ', 'UZS'), isNull);
      expect(Money.parseMajor('100abc', 'UZS'), isNull);
      expect(Money.parseMajor('\$100', 'USD'), isNull);
    });

    test('nol va manfiyni rad etadi', () {
      expect(Money.parseMajor('0', 'UZS'), isNull);
      expect(Money.parseMajor('0,00', 'UZS'), isNull);
    });

    test('ajratgich oldida raqam bo\'lmasa rad etadi', () {
      expect(Money.parseMajor(',50', 'UZS'), isNull);
      expect(Money.parseMajor('.50', 'USD'), isNull);
    });

    test('rus matnidagi nuqtani kasr deb oladi', () {
      // UZS da standart kasr vergul, lekin nuqta ham uchraydi
      expect(Money.parseMajor('1000.50', 'UZS'), BigInt.from(100050));
    });
  });

  group('valyuta kasri', () {
    test('digitsOf Money yasamasdan ishlaydi', () {
      expect(Money.digitsOf('KRW'), 0);
      expect(Money.digitsOf('JPY'), 0);
      expect(Money.digitsOf('KWD'), 3);
      expect(Money.digitsOf('UZS'), 2);
      expect(Money.digitsOf('XYZ'), 2);
    });
  });
}
