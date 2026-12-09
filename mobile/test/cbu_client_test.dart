import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chiroq/core/cbu_client.dart';
import 'package:chiroq/core/dec.dart';

final now = DateTime.utc(2026, 12, 10, 5);

String cbuBody(String ccy, String rate, {String nominal = '1', String date = '10.12.2026'}) =>
    jsonEncode([
      {
        'id': 69,
        'Code': '840',
        'Ccy': ccy,
        'CcyNm_UZ': 'test',
        'Nominal': nominal,
        'Rate': rate,
        'Diff': '-7.15',
        'Date': date,
      }
    ]);

/// So'rovlarni yozib boradigan soxta tarmoq.
MockClient mockNet(Map<String, String> byCcy, {int status = 200, List<Uri>? seen}) {
  return MockClient((req) async {
    seen?.add(req.url);
    for (final e in byCcy.entries) {
      if (req.url.path.contains('/${e.key}/')) {
        return http.Response(e.value, status, headers: {'content-type': 'application/json'});
      }
    }
    return http.Response('not found', 404);
  });
}

void main() {
  group('o\'nlik son', () {
    test('o\'qiydi va qaytib yozadi', () {
      for (final s in ['12046.92', '8.3243', '0.000083008769', '-7.15', '1447']) {
        expect(Dec.tryParse(s).toString(), s);
      }
    });

    test('ming ajratgichni rad etadi', () {
      expect(Dec.tryParse('1,447.20'), isNull);
      expect(Dec.tryParse(''), isNull);
      expect(Dec.tryParse('abc'), isNull);
      expect(Dec.tryParse(null), isNull);
    });

    test('ko\'paytirishda aniqlik yo\'qolmaydi', () {
      expect((Dec.tryParse('1.5')! * Dec.tryParse('1.5')!).toString(), '2.25');
    });

    test('bo\'lishda yarimdan yuqorisi uzoqlashtiriladi', () {
      expect(Dec.tryParse('1')!.divide(Dec.tryParse('3')!, 4).toString(), '0.3333');
      expect(Dec.tryParse('2')!.divide(Dec.tryParse('3')!, 4).toString(), '0.6667');
    });

    test('backend bilan bir xil natija beradi', () {
      // src/domain/decimal.spec.ts dagi bir xil hisob
      expect(
        Dec.tryParse('10000000.00')!.divide(Dec.tryParse('8.32431234')!, 2).toString(),
        '1201300.43',
      );
      expect(Dec.one.divide(Dec.tryParse('12046.92')!, 12).toString(), '0.000083008769');
    });

    test('nolga bo\'lishda tashlaydi', () {
      expect(() => Dec.one.divide(Dec.zero, 2), throwsArgumentError);
    });

    test('ko\'rsatishda ortiqcha nollarni olib tashlaydi', () {
      expect(Dec.tryParse('12046.92000000')!.display(), '12046.92');
      expect(Dec.tryParse('8.32430000')!.display(), '8.3243');
      expect(Dec.tryParse('1447')!.display(), '1447.00');
      expect(Dec.tryParse('8.32434999')!.display(maxFrac: 4), '8.3243');
    });

    test('teng qiymatlar kasridan qat\'i nazar teng', () {
      expect(Dec.tryParse('8.30'), Dec.tryParse('8.3'));
      expect(Dec.tryParse('8.30').hashCode, Dec.tryParse('8.3').hashCode);
    });
  });

  group('javobni o\'qish', () {
    test('kursni nominalga bo\'ladi', () {
      final e = parseCbuBody(cbuBody('KRW', '832.43', nominal: '100'), 'KRW', now);
      expect(e.uzsPerUnit.toString(), '8.32430000');
    });

    test('nominal bo\'lmasa 1 deb oladi', () {
      expect(parseNominal(null), BigInt.one);
      expect(parseNominal(''), BigInt.one);
      expect(parseNominal('1 000'), BigInt.from(1000));
      expect(parseNominal('0'), isNull);
      expect(parseNominal('abc'), isNull);
    });

    test('e\'lon sanasini Toshkent vaqtida o\'qiydi', () {
      expect(parseCbuDate('10.12.2026')!.toUtc().toIso8601String(), '2026-12-09T19:00:00.000Z');
      expect(parseCbuDate('2026-12-10'), isNull);
      expect(parseCbuDate(null), isNull);
    });

    test('valyuta javobda bo\'lmasa aniq aytadi', () {
      expect(
        () => parseCbuBody(cbuBody('USD', '12046.92'), 'EUR', now),
        throwsA(isA<CbuFailure>().having((e) => e.retryable, 'qayta urinish', false)),
      );
    });

    test('bo\'sh javobni qayta urinish mumkin deb belgilaydi', () {
      expect(
        () => parseCbuBody('[]', 'USD', now),
        throwsA(isA<CbuFailure>().having((e) => e.retryable, 'qayta urinish', true)),
      );
    });

    test('HTML sahifani yutmaydi', () {
      expect(() => parseCbuBody('<html>502</html>', 'USD', now), throwsA(isA<CbuFailure>()));
    });

    test('manfiy kursni rad etadi', () {
      expect(() => parseCbuBody(cbuBody('USD', '-5'), 'USD', now), throwsA(isA<CbuFailure>()));
    });
  });

  group('kurs olish', () {
    test('X→UZS to\'g\'ridan-to\'g\'ri', () async {
      final c = CbuClient(httpClient: mockNet({'KRW': cbuBody('KRW', '832.43', nominal: '100')}));
      final r = await c.rate('KRW', 'UZS', at: now);

      expect(r.path, 'DIRECT');
      expect(r.rate.toString(), '8.32430000');
      expect(r.asOf.toUtc().toIso8601String(), '2026-12-09T19:00:00.000Z');
      expect(r.fetchedAt, now);
    });

    test('UZS→X teskari', () async {
      final c = CbuClient(httpClient: mockNet({'USD': cbuBody('USD', '12046.92')}));
      final r = await c.rate('UZS', 'USD', at: now);

      expect(r.path, 'DIRECT');
      expect(r.rate.toString(), '0.000083008769');
    });

    test('UZ qatnashmagan yo\'nalish UZS orqali chiqadi', () async {
      final c = CbuClient(
        httpClient: mockNet({
          'RUB': cbuBody('RUB', '152.40'),
          'KGS': cbuBody('KGS', '138.10'),
        }),
      );
      final r = await c.rate('RUB', 'KGS', at: now);

      expect(r.path, 'PIVOT:UZS');
      expect(r.rate.toDouble(), closeTo(152.40 / 138.10, 0.0001));
    });

    test('ko\'paytmada eng eski oyoq sanasi olinadi', () async {
      final c = CbuClient(
        httpClient: mockNet({
          'RUB': cbuBody('RUB', '152.40', date: '10.12.2026'),
          'KGS': cbuBody('KGS', '138.10', date: '08.12.2026'),
        }),
      );
      final r = await c.rate('RUB', 'KGS', at: now);
      expect(r.asOf.toUtc().toIso8601String(), '2026-12-07T19:00:00.000Z');
    });

    test('bir xil valyutani rad etadi', () async {
      final c = CbuClient(httpClient: mockNet({}));
      expect(() => c.rate('UZS', 'UZS', at: now), throwsA(isA<CbuFailure>()));
    });

    test('kesh ikkinchi so\'rovni yubormaydi', () async {
      final seen = <Uri>[];
      final c = CbuClient(
        httpClient: mockNet({'USD': cbuBody('USD', '12046.92')}, seen: seen),
      );
      await c.rate('USD', 'UZS', at: now);
      await c.rate('USD', 'UZS', at: now.add(const Duration(minutes: 30)));
      expect(seen.length, 1);
    });

    test('kesh muddati o\'tgach qayta so\'raydi', () async {
      final seen = <Uri>[];
      final c = CbuClient(
        httpClient: mockNet({'USD': cbuBody('USD', '12046.92')}, seen: seen),
        cacheFor: const Duration(minutes: 10),
      );
      await c.rate('USD', 'UZS', at: now);
      await c.rate('USD', 'UZS', at: now.add(const Duration(minutes: 30)));
      expect(seen.length, 2);
    });

    test('so\'rov manzili to\'g\'ri', () {
      final c = CbuClient(httpClient: mockNet({}));
      expect(c.uriFor('USD').toString(), 'https://cbu.uz/uz/arkhiv-kursov-valyut/json/USD/');
    });

    test('server xatosini tushunarli qilib beradi', () async {
      final c = CbuClient(httpClient: MockClient((_) async => http.Response('oops', 503)));
      expect(
        () => c.rate('USD', 'UZS', at: now),
        throwsA(isA<CbuFailure>().having((e) => e.reason, 'sabab', contains('503'))),
      );
    });

    test('tarmoq uzilsa tushunarli xato', () async {
      final c = CbuClient(httpClient: MockClient((_) async => throw Exception('ECONNRESET')));
      expect(
        () => c.rate('USD', 'UZS', at: now),
        throwsA(isA<CbuFailure>().having((e) => e.reason, 'sabab', contains('Tarmoq'))),
      );
    });
  });

  group('yangilik', () {
    OfficialRate mk(DateTime asOf, DateTime fetched) => OfficialRate(
          base: 'KRW', quote: 'UZS', rate: Dec.tryParse('8.3243')!,
          asOf: asOf, fetchedAt: fetched, path: 'DIRECT',
        );

    test('yoshni daqiqada beradi', () {
      expect(mk(now, now.subtract(const Duration(hours: 1))).ageMinutes(now), 60);
    });

    test('kelajak vaqtda manfiy bermaydi', () {
      expect(mk(now, now.add(const Duration(hours: 1))).ageMinutes(now), 0);
    });

    test('26 soatdan oshgani eski — CBU kuniga bir marta e\'lon qiladi', () {
      expect(mk(now.subtract(const Duration(hours: 20)), now).isStale(now), isFalse);
      expect(mk(now.subtract(const Duration(hours: 30)), now).isStale(now), isTrue);
    });
  });
}
