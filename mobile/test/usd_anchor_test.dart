import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chiroq/core/cbu_client.dart';
import 'package:chiroq/core/dec.dart';
import 'package:chiroq/core/demo_api.dart';
import 'package:chiroq/core/demo_data.dart';
import 'package:chiroq/core/money.dart';

final now = DateTime.utc(2026, 12, 10, 5);

String body(String ccy, String rate, {String nominal = '1', String date = '10.12.2026'}) =>
    jsonEncode([
      {'Ccy': ccy, 'Nominal': nominal, 'Rate': rate, 'Date': date}
    ]);

MockClient net(Map<String, String> byCcy, {List<Uri>? seen}) => MockClient((req) async {
      seen?.add(req.url);
      for (final e in byCcy.entries) {
        if (req.url.path.contains('/${e.key}/')) {
          return http.Response(e.value, 200, headers: {'content-type': 'application/json'});
        }
      }
      return http.Response('not found', 404);
    });

void main() {
  group('dollar tayanchi', () {
    test('USD→KRW ni ikki "X→UZS" kursidan chiqaradi', () async {
      final c = CbuClient(
        httpClient: net({
          'USD': body('USD', '12046.92'),
          'KRW': body('KRW', '832.43', nominal: '100'),
        }),
      );
      final a = await c.usdAnchor('KRW', localMinorDigits: 0, at: now);

      expect(a.localCurrency, 'KRW');
      // Backend testi bilan bir xil qiymat
      expect(a.perUsd.toString(), '1447.19916389');
      expect(a.anchorLocalMinor, BigInt.from(144720));
    });

    test('100 dollar necha won — odam aslida shunga qaraydi', () async {
      final c = CbuClient(
        httpClient: net({
          'USD': body('USD', '12046.92'),
          'KRW': body('KRW', '832.43', nominal: '100'),
        }),
      );
      final a = await c.usdAnchor('KRW', localMinorDigits: 0, at: now);
      expect(Money(a.anchorLocalMinor, 'KRW').formatted, '144,720');
    });

    test('tayanch summani o\'zgartirish mumkin', () async {
      final c = CbuClient(
        httpClient: net({
          'USD': body('USD', '12046.92'),
          'KRW': body('KRW', '832.43', nominal: '100'),
        }),
      );
      final a = await c.usdAnchor('KRW', anchorUsd: 500, localMinorDigits: 0, at: now);
      expect(a.anchorUsd, 500);
      expect(a.anchorLocalMinor, BigInt.from(723600));
    });

    test('mahalliy valyuta so\'m bo\'lsa to\'g\'ridan-to\'g\'ri', () async {
      final seen = <Uri>[];
      final c = CbuClient(httpClient: net({'USD': body('USD', '12046.92')}, seen: seen));
      final a = await c.usdAnchor('UZS', localMinorDigits: 2, at: now);

      expect(a.perUsd.toString(), '12046.92000000');
      expect(a.anchorLocalMinor, BigInt.from(120469200));
      // Faqat USD so'rovi — UZS/UZS so'ralmaydi
      expect(seen.length, 1);
    });

    test('mahalliy valyuta USD bo\'lsa rad etadi', () async {
      final c = CbuClient(httpClient: net({}));
      expect(
        () => c.usdAnchor('USD', localMinorDigits: 2, at: now),
        throwsA(isA<CbuFailure>()),
      );
    });

    test('musbat bo\'lmagan tayanch summani rad etadi', () async {
      final c = CbuClient(httpClient: net({}));
      expect(
        () => c.usdAnchor('KRW', anchorUsd: 0, localMinorDigits: 0, at: now),
        throwsA(isA<CbuFailure>()),
      );
    });

    test('eng eski oyoq sanasini oladi', () async {
      final c = CbuClient(
        httpClient: net({
          'USD': body('USD', '12046.92', date: '10.12.2026'),
          'KRW': body('KRW', '832.43', nominal: '100', date: '08.12.2026'),
        }),
      );
      final a = await c.usdAnchor('KRW', localMinorDigits: 0, at: now);
      expect(a.asOf.toUtc().toIso8601String(), '2026-12-07T19:00:00.000Z');
    });

    test('kiritilgan summa qancha dollar', () async {
      final c = CbuClient(
        httpClient: net({
          'USD': body('USD', '12046.92'),
          'KRW': body('KRW', '832.43', nominal: '100'),
        }),
      );
      final a = await c.usdAnchor('KRW', localMinorDigits: 0, at: now);
      expect(a.toUsdMajor(BigInt.from(144720), 0), '100.00');
      expect(a.toUsdMajor(BigInt.from(150000), 0), '103.65');
    });

    test('aylanib qaytganda bir xil summa', () async {
      final c = CbuClient(
        httpClient: net({
          'USD': body('USD', '12046.92'),
          'KRW': body('KRW', '832.43', nominal: '100'),
        }),
      );
      final a = await c.usdAnchor('KRW', localMinorDigits: 0, at: now);
      final minor = anchorMinor(a.perUsd, 250, 0);
      expect(a.toUsdMajor(minor, 0), '250.00');
    });

    group('valyuta kasri', () {
      test('kasrsiz valyutada butun son', () {
        expect(anchorMinor(Dec.tryParse('1447.20')!, 100, 0), BigInt.from(144720));
      });

      test('ikki kasrli valyutada minor birlik', () {
        expect(anchorMinor(Dec.tryParse('12046.92')!, 100, 2), BigInt.from(120469200));
      });

      test('uch kasrli valyutada ham to\'g\'ri', () {
        expect(anchorMinor(Dec.tryParse('0.306')!, 100, 3), BigInt.from(30600));
      });
    });
  });

  group('qabul valyutasi', () {
    test('O\'zbekistonda so\'m ham, dollar ham', () {
      expect(demoPayoutCurrencies('UZ'), ['UZS', 'USD']);
    });

    test('boshqa davlatlarda o\'z valyutasi', () {
      expect(demoPayoutCurrencies('KR'), ['KRW']);
      expect(demoPayoutCurrencies('RU'), ['RUB']);
    });

    test('noma\'lum davlatda yiqilmaydi', () {
      expect(demoPayoutCurrencies('XX'), isNotEmpty);
    });

    test('standart — birinchi element', () {
      for (final code in demoCountries.keys) {
        final opts = demoPayoutCurrencies(code);
        expect(opts, isNotEmpty, reason: code);
        expect(opts.toSet().length, opts.length, reason: '$code takror');
      }
    });

    test('dollar tanlansa ro\'yxat dollarda chiqadi', () async {
      final api = DemoApiClient();
      final uzs = await api.comparison('KR-UZ', payoutCurrency: 'UZS');
      final usd = await api.comparison('KR-UZ', payoutCurrency: 'USD');

      expect(uzs.recvCurrency, 'UZS');
      expect(usd.recvCurrency, 'USD');
      expect(usd.rows.first.recvNormalized.currency, 'USD');
      // Dollar summasi so'm summasidan ancha kichik bo'ladi
      expect(usd.rows.first.recvNormalized.minor,
          lessThan(uzs.rows.first.recvNormalized.minor));
    });

    test('tanlov berilmasa standart valyuta', () async {
      final api = DemoApiClient();
      final r = await api.comparison('KR-UZ');
      expect(r.recvCurrency, 'UZS');
    });

    test('qo\'llanmaydigan valyuta berilsa standartga qaytadi', () async {
      final api = DemoApiClient();
      final r = await api.comparison('KR-UZ', payoutCurrency: 'EUR');
      expect(r.recvCurrency, 'UZS');
    });

    test('dollarda ham tartib qo\'lga tekkan summa bo\'yicha', () async {
      final api = DemoApiClient();
      final r = await api.comparison('KR-UZ', payoutCurrency: 'USD');
      for (var i = 1; i < r.rows.length; i++) {
        expect(r.rows[i - 1].recvNormalized.minor >= r.rows[i].recvNormalized.minor, isTrue);
      }
      expect(r.rows.first.rank, 1);
    });

    test('dollarda summa kiritish ham ishlaydi', () async {
      final api = DemoApiClient();
      final a = await api.comparison('KR-UZ', amountMajor: '100000', payoutCurrency: 'USD');
      final b = await api.comparison('KR-UZ', amountMajor: '1000000', payoutCurrency: 'USD');
      expect(
        b.rows.first.recvNormalized.minor.toDouble() /
            a.rows.first.recvNormalized.minor.toDouble(),
        closeTo(10, 0.02),
      );
    });
  });
}
