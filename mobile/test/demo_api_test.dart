import 'package:flutter_test/flutter_test.dart';
import 'package:chiroq/core/demo_api.dart';
import 'package:chiroq/core/demo_data.dart';
import 'package:chiroq/models/comparison.dart';

void main() {
  final api = DemoApiClient();

  group('demo rejimi serversiz ishlaydi', () {
    test('davlatlar ro\'yxati bo\'sh emas va yo\'nalishlari bor', () async {
      final list = await api.countries();
      expect(list.length, greaterThanOrEqualTo(15));
      for (final o in list) {
        expect(o.to, isNotEmpty, reason: '${o.country.code} uchun yo\'nalish yo\'q');
      }
      final kr = list.firstWhere((o) => o.country.code == 'KR');
      expect(kr.to.map((c) => c.code), contains('UZ'));
    });

    test('O\'zbekistondan ham yuborish mumkin', () async {
      final list = await api.countries();
      final uz = list.where((o) => o.country.code == 'UZ');
      expect(uz, isNotEmpty);
      expect(uz.first.to.map((c) => c.code), contains('RU'));
    });

    test('koridorlar ro\'yxati to\'liq', () async {
      final list = await api.corridors();
      expect(list.length, greaterThanOrEqualTo(35));
      final ids = list.map((c) => c.id).toSet();
      expect(ids.length, list.length, reason: 'takror koridor bor');
      expect(ids, contains('KR-UZ'));
      expect(ids, contains('UZ-KR'));
    });
  });

  group('taqqoslash', () {
    test('kanallar qo\'lga tekkan summa bo\'yicha tartiblangan', () async {
      final c = await api.comparison('KR-UZ');
      expect(c.rows.length, greaterThanOrEqualTo(5));
      for (var i = 1; i < c.rows.length; i++) {
        expect(
          c.rows[i - 1].recvNormalized.minor >= c.rows[i].recvNormalized.minor,
          isTrue,
          reason: 'tartib buzilgan',
        );
      }
      expect(c.rows.first.rank, 1);
      expect(c.rows.first.gapFromBest, 0);
    });

    test('valyutalar koridordan olinadi', () async {
      final c = await api.comparison('KR-UZ');
      expect(c.sendCurrency, 'KRW');
      expect(c.recvCurrency, 'UZS');
      expect(c.corridorLabel, "Koreya → O'zbekiston");
      expect(c.rows.first.recvNormalized.currency, 'UZS');
    });

    test('summa berilmasa namunaviy qiymat ishlatiladi', () async {
      final c = await api.comparison('KR-UZ');
      expect(c.isSample, isTrue);
      expect(c.amountSend.minor, demoSampleMinor('KRW'));
    });

    test('kiritilgan summa uchun proporsional qayta hisoblanadi', () async {
      final one = await api.comparison('KR-UZ', amountMajor: '100000');
      final ten = await api.comparison('KR-UZ', amountMajor: '1000000');
      expect(one.isSample, isFalse);

      final a = one.rows.first.recvNormalized.minor.toDouble();
      final b = ten.rows.first.recvNormalized.minor.toDouble();
      expect(b / a, closeTo(10, 0.01));

      // Tartib summadan qat'i nazar o'zgarmaydi
      expect(ten.rows.map((r) => r.displayName).toList(),
          one.rows.map((r) => r.displayName).toList());
    });

    test('teskari yo\'nalish ham ishlaydi', () async {
      final c = await api.comparison('UZ-RU');
      expect(c.sendCurrency, 'UZS');
      expect(c.recvCurrency, 'RUB');
      expect(c.rows, isNotEmpty);
    });

    test('Rossiya koridori o\'z valyutasida', () async {
      final c = await api.comparison('RU-UZ');
      expect(c.sendCurrency, 'RUB');
      expect(c.amountSend.minor, demoSampleMinor('RUB'));
      expect(c.rows.first.displayName, isNotEmpty);
    });

    test('bir xil kirish doim bir xil natija beradi', () async {
      final a = await api.comparison('KR-UZ');
      final b = await api.comparison('KR-UZ');
      expect(a.rows.first.recvNormalized.minor, b.rows.first.recvNormalized.minor);
    });

    test('noma\'lum yo\'nalishda tushunarli xato', () async {
      expect(() => api.comparison('XX-YY'), throwsA(isA<Exception>()));
    });

    test('verdict hisoblanadi', () async {
      final c = await api.comparison('KR-UZ');
      expect(c.verdict, isNot(Verdict.insufficientData));
      expect(c.spread, greaterThan(0));
    });
  });

  group('maqsadlar va o\'tkazmalar', () {
    test('boshlang\'ich maqsadlar bor', () async {
      final g = await api.goals(DemoApiClient.demoHousehold);
      expect(g.length, greaterThanOrEqualTo(2));
      expect(g.first.target.currency, 'UZS');
    });

    test('yangi maqsad qo\'shiladi', () async {
      final fresh = DemoApiClient();
      final before = (await fresh.goals('x')).length;
      await fresh.createGoal(
        householdId: 'x',
        title: 'Mashina',
        targetMinor: BigInt.parse('5000000000'),
      );
      final after = await fresh.goals('x');
      expect(after.length, before + 1);
      expect(after.last.title, 'Mashina');
    });

    test('hissa qo\'shilganda progress o\'sadi', () async {
      final fresh = DemoApiClient();
      final before = (await fresh.goals('x')).first;
      await fresh.contribute(before.id, BigInt.parse('1000000000'));
      final after = (await fresh.goals('x')).first;
      expect(after.saved.minor, greaterThan(before.saved.minor));
      expect(after.ratio, greaterThan(before.ratio));
      expect(after.ratio, lessThanOrEqualTo(1.0));
    });

    test('kutilayotgan o\'tkazmalar bor va valyutasi to\'g\'ri', () async {
      final p = await api.pendingTransfers(DemoApiClient.demoHousehold);
      expect(p, isNotEmpty);
      expect(p.first.sent.currency, 'KRW');
      expect(p.first.expected!.currency, 'UZS');
    });

    test('yangi o\'tkazma qo\'shiladi va prognozi bo\'ladi', () async {
      final fresh = DemoApiClient();
      final id = await fresh.declareTransfer(
        householdId: 'x',
        corridorId: 'RU-UZ',
        sentMinor: BigInt.parse('1000000'),
      );
      final list = await fresh.pendingTransfers('x');
      final t = list.firstWhere((x) => x.id == id);
      expect(t.sent.currency, 'RUB');
      expect(t.expected, isNotNull);
      expect(t.expected!.minor, greaterThan(BigInt.zero));
    });

    test('qaytarilgan ro\'yxat nusxa — ekran ushlagani ostidan o\'zgarmaydi', () async {
      final fresh = DemoApiClient();
      final held = await fresh.pendingTransfers('x');
      final n = held.length;
      final cands = await fresh.matchCandidates(held.first.id);
      await fresh.confirmMatch(held.first.id, cands.first['eventId'] as String);
      expect(held.length, n, reason: 'ichki ro\'yxat qaytarilgan');

      final heldGoals = await fresh.goals('x');
      final gn = heldGoals.length;
      await fresh.createGoal(
          householdId: 'x', title: 'T', targetMinor: BigInt.from(1000));
      expect(heldGoals.length, gn, reason: 'ichki maqsadlar ro\'yxati qaytarilgan');
    });

    test('nomzodlar ro\'yxati va tasdiqlash', () async {
      final fresh = DemoApiClient();
      final list = await fresh.pendingTransfers('x');
      final cands = await fresh.matchCandidates(list.first.id);
      expect(cands.length, 2);
      expect(cands.first['isStrong'], isTrue);

      await fresh.confirmMatch(list.first.id, cands.first['eventId'] as String);
      final after = await fresh.pendingTransfers('x');
      expect(after.length, list.length - 1);
    });
  });

  group('namunaviy summa', () {
    test('~100 USD ekvivalentiga yaqin yumaloq son', () {
      expect(demoSampleMinor('USD'), BigInt.from(10000)); // 100.00
      expect(demoSampleMinor('KRW'), BigInt.from(100000)); // kasrsiz
      expect(demoSampleMinor('RUB'), BigInt.from(1000000)); // 10 000,00
    });

    test('har bir valyuta uchun musbat', () {
      for (final cur in demoPerUsd.keys) {
        expect(demoSampleMinor(cur), greaterThan(BigInt.zero), reason: cur);
      }
    });
  });

  group('ma\'lumot izchilligi', () {
    test('har bir koridorning yuboruvchi davlatida kanal bor', () {
      for (final id in demoCorridorIds()) {
        final from = id.split('-')[0];
        expect(demoProviders[from], isNotNull, reason: '$from uchun kanal yo\'q');
        expect(demoProviders[from]!, isNotEmpty);
      }
    });

    test('har bir koridorning davlatlari registrda bor', () {
      for (final id in demoCorridorIds()) {
        for (final c in id.split('-')) {
          expect(demoCountries[c], isNotNull, reason: '$c registrda yo\'q');
        }
      }
    });

    test('har bir valyutaning USD kursi bor', () {
      for (final c in demoCountries.values) {
        expect(demoPerUsd[c.currency], isNotNull, reason: c.currency);
      }
    });
  });
}
