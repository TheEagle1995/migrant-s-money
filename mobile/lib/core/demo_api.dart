import 'api_client.dart';
import 'demo_data.dart';
import 'money.dart';
import '../models/comparison.dart';
import '../models/corridor.dart';
import '../models/goal.dart';

/// Serversiz ishlaydigan mijoz.
///
/// NIMA UCHUN: ilova backendsiz butunlay bo'sh qolardi — uchala bo'lim ham.
/// Sinash uchun backend ko'tarishni talab qilish noto'g'ri. Demo rejimi
/// ilovaning o'zida ma'lumot hosil qiladi, shuning uchun u o'rnatilgan
/// zahoti ishlaydi.
///
/// KURSLAR O'YLAB TOPILGAN. Ekranda bu har doim banner bilan aytiladi va
/// `isDemo` bayrog'i orqali UI buni biladi.
class DemoApiClient extends ApiClient {
  DemoApiClient() : super('demo://ichki');

  static const demoHousehold = 'demo-oila';

  @override
  Future<List<SendOption>> countries() async {
    await _tick();
    // Yuboruvchi davlat -> qaysi davlatlarga yuborish mumkin
    final map = <String, List<String>>{};
    for (final id in demoCorridorIds()) {
      final parts = id.split('-');
      map.putIfAbsent(parts[0], () => []).add(parts[1]);
    }
    final codes = map.keys.toList()
      ..sort((a, b) => demoCountries[a]!.name.compareTo(demoCountries[b]!.name));

    return codes.map((code) {
      final to = map[code]!
        ..sort((a, b) => demoCountries[a]!.name.compareTo(demoCountries[b]!.name));
      return SendOption(
        country: _info(code),
        to: to.map(_info).toList(),
      );
    }).toList();
  }

  @override
  Future<List<CorridorInfo>> corridors() async {
    await _tick();
    return demoCorridorIds().map((id) {
      final p = id.split('-');
      final from = demoCountries[p[0]]!;
      final to = demoCountries[p[1]]!;
      return CorridorInfo(
        id: id,
        label: '${from.name} → ${to.name}',
        sendCountry: from.code,
        recvCountry: to.code,
        sendCurrency: from.currency,
        recvCurrency: to.currency,
        sendFlag: from.flag,
        recvFlag: to.flag,
        sampleSendMinor: demoSampleMinor(from.currency),
      );
    }).toList();
  }

  @override
  Future<Comparison> comparison(
    String corridorId, {
    String? amountMajor,
    String? payoutCurrency,
  }) async {
    await _tick();
    final id = corridorId.toUpperCase();
    final parts = id.split('-');
    final from = demoCountries[parts[0]];
    final to = parts.length > 1 ? demoCountries[parts[1]] : null;
    if (from == null || to == null) {
      throw ApiException(404, 'Noma\'lum yo\'nalish: $corridorId');
    }

    // Oluvchi qaysi valyutada oladi. O'zbekistonda so'm ham, dollar ham
    // bo'ladi — ikkisining kursi boshqa, shuning uchun bu tanlov
    // hisobga kiritilishi SHART.
    final allowed = demoPayoutCurrencies(to.code);
    final recvCurrency = payoutCurrency != null &&
            allowed.contains(payoutCurrency.toUpperCase())
        ? payoutCurrency.toUpperCase()
        : allowed.first;

    final sample = demoSampleMinor(from.currency);
    final entered = amountMajor == null || amountMajor.trim().isEmpty
        ? null
        : Money.parseMajor(amountMajor, from.currency);
    final amount = entered ?? sample;
    final isSample = entered == null;

    // Mid-market kursdan har bir kanal uchun 0.4%..6.5% ustama
    final mid = (demoPerUsd[recvCurrency] ?? 1) / (demoPerUsd[from.currency] ?? 1);
    final sendFactor = BigInt.from(10).pow(demoDecimals(from.currency));
    final recvFactor = BigInt.from(10).pow(demoDecimals(recvCurrency));
    final amountMajorValue = amount / sendFactor;

    final list = demoProviders[from.code] ?? const <DemoProvider>[];
    final rows = <ComparisonRow>[];
    for (final p in list) {
      final markup = 0.004 + demoHash('$id${p.name}') * 0.061;
      final rate = mid * (1 - markup);
      final recvMinor = BigInt.from((amountMajorValue * rate * recvFactor.toDouble()).round());
      rows.add(ComparisonRow(
        providerSlug: p.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-'),
        displayName: p.name,
        recvNormalized: Money(recvMinor, recvCurrency),
        payoutMethod: p.payout,
        etaMinutes: p.etaMinutes,
        isPromotional: demoHash('promo$id${p.name}') > 0.88,
        isStale: false,
        staleHours: 0,
        rank: 0,
        gapFromBest: 0,
      ));
    }
    rows.sort((a, b) => b.recvNormalized.minor.compareTo(a.recvNormalized.minor));

    // Tartib va farqni qayta hisoblaymiz
    final ranked = <ComparisonRow>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final best = rows.first.recvNormalized.minor;
      ranked.add(ComparisonRow(
        providerSlug: r.providerSlug,
        displayName: r.displayName,
        recvNormalized: r.recvNormalized,
        payoutMethod: r.payoutMethod,
        etaMinutes: r.etaMinutes,
        isPromotional: r.isPromotional,
        isStale: r.isStale,
        staleHours: r.staleHours,
        rank: i + 1,
        gapFromBest: best == BigInt.zero
            ? 0
            : r.recvNormalized.minor / best - 1,
      ));
    }

    final spread = ranked.length > 1 && ranked.last.recvNormalized.minor > BigInt.zero
        ? ranked.first.recvNormalized.minor / ranked.last.recvNormalized.minor - 1
        : 0.0;
    final annual = ranked.length > 1
        ? (ranked.first.recvNormalized.minor - ranked.last.recvNormalized.minor) *
            BigInt.from(12)
        : BigInt.zero;

    return Comparison(
      corridorId: id,
      corridorLabel: '${from.name} → ${to.name}',
      sendCurrency: from.currency,
      recvCurrency: recvCurrency,
      amountSend: Money(amount, from.currency),
      isSample: isSample,
      rows: ranked,
      spread: spread,
      annualLoss: Money(annual, to.currency),
      verdict: ranked.length < 2
          ? Verdict.insufficientData
          : (spread >= 0.03
              ? Verdict.alive
              : (spread <= 0.01 ? Verdict.dead : Verdict.marginal)),
      measuredAt: DateTime.now(),
    );
  }

  @override
  Future<Map<String, List<MethodInfo>>> methods() async {
    await _tick();
    return {
      'payouts': const [
        MethodInfo(code: 'CARD', label: 'Kartaga', note: 'Eng tez va odatda eng arzon'),
        MethodInfo(code: 'BANK_ACCOUNT', label: 'Bank hisobiga', note: 'Katta summalar uchun'),
        MethodInfo(code: 'CASH_PICKUP', label: 'Filialdan naqd', note: 'Karta kerak emas'),
        MethodInfo(code: 'CASH_DELIVERY', label: 'Uyga yetkazish', note: 'Qishloq uchun qulay'),
        MethodInfo(code: 'WALLET', label: 'Mobil hamyonga', note: 'Darhol tushadi'),
      ],
      'funding': const [
        MethodInfo(code: 'BANK_TRANSFER', label: 'Bank o\'tkazmasi'),
        MethodInfo(code: 'DEBIT_CARD', label: 'Debet karta'),
        MethodInfo(code: 'CASH_AGENT', label: 'Agentda naqd'),
      ],
    };
  }

  @override
  Future<List<GoalProgress>> goals(String householdId) async {
    await _tick();
    return List.of(_goals);
  }

  @override
  Future<void> createGoal({
    required String householdId,
    required String title,
    required BigInt targetMinor,
    DateTime? dueDate,
  }) async {
    await _tick();
    _goals.add(GoalProgress(
      id: 'demo-${_goals.length + 1}',
      title: title,
      target: Money(targetMinor, 'UZS'),
      saved: Money(BigInt.zero, 'UZS'),
      remaining: Money(targetMinor, 'UZS'),
      ratio: 0,
      isComplete: false,
    ));
  }

  @override
  Future<void> contribute(String goalId, BigInt amountMinor) async {
    await _tick();
    final i = _goals.indexWhere((g) => g.id == goalId);
    if (i == -1) return;
    final g = _goals[i];
    final saved = g.saved.minor + amountMinor;
    final remaining = g.target.minor > saved ? g.target.minor - saved : BigInt.zero;
    _goals[i] = GoalProgress(
      id: g.id,
      title: g.title,
      target: g.target,
      saved: Money(saved, 'UZS'),
      remaining: Money(remaining, 'UZS'),
      ratio: g.target.minor == BigInt.zero
          ? 0
          : (saved / g.target.minor).clamp(0.0, 1.0).toDouble(),
      isComplete: remaining == BigInt.zero,
      daysLeft: g.daysLeft,
      requiredPerMonth: g.requiredPerMonth,
    );
  }

  @override
  Future<List<PendingTransfer>> pendingTransfers(String householdId) async {
    await _tick();
    return List.of(_pending);
  }

  @override
  Future<String> declareTransfer({
    required String householdId,
    required String corridorId,
    required BigInt sentMinor,
    String? providerSlug,
  }) async {
    await _tick();
    final id = corridorId.toUpperCase();
    final parts = id.split('-');
    final from = demoCountries[parts[0]]!;
    final to = demoCountries[parts.length > 1 ? parts[1] : 'UZ']!;
    final mid = (demoPerUsd[to.currency] ?? 1) / (demoPerUsd[from.currency] ?? 1);
    final sendFactor = BigInt.from(10).pow(demoDecimals(from.currency));
    final recvFactor = BigInt.from(10).pow(demoDecimals(to.currency));
    final expected = BigInt.from(
        ((sentMinor / sendFactor) * mid * 0.98 * recvFactor.toDouble()).round());

    final t = PendingTransfer(
      id: 'demo-t${_pending.length + 1}',
      corridorId: id,
      sent: Money(sentMinor, from.currency),
      expected: Money(expected, to.currency),
      declaredAt: DateTime.now(),
    );
    _pending.insert(0, t);
    return t.id;
  }

  @override
  Future<List<Map<String, dynamic>>> matchCandidates(String transferId) async {
    await _tick();
    final t = _pending.where((x) => x.id == transferId).toList();
    if (t.isEmpty || t.first.expected == null) return [];
    final exp = t.first.expected!;
    final cur = exp.currency;
    return [
      {
        'eventId': 'demo-e1',
        'amountMinor': (exp.minor + exp.minor ~/ BigInt.from(500)).toString(),
        'occurredAt': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
        'bankSlug': 'kapital',
        'deviation': 0.002,
        'isStrong': true,
        'currency': cur,
      },
      {
        'eventId': 'demo-e2',
        'amountMinor': (exp.minor + exp.minor ~/ BigInt.from(33)).toString(),
        'occurredAt': DateTime.now().subtract(const Duration(hours: 20)).toIso8601String(),
        'bankSlug': 'kapital',
        'deviation': 0.03,
        'isStrong': false,
        'currency': cur,
      },
    ];
  }

  @override
  Future<void> confirmMatch(String transferId, String eventId) async {
    await _tick();
    _pending.removeWhere((t) => t.id == transferId);
  }

  @override
  Future<void> sendEvent(Map<String, dynamic> parsed) async => _tick();

  @override
  Future<List<Map<String, dynamic>>> parserTemplates(int sinceVersion) async {
    await _tick();
    return const [];
  }

  // --- ichki holat: ilova ochiq turganda saqlanadi ---

  static CountryInfo _info(String code) {
    final c = demoCountries[code]!;
    return CountryInfo(
        code: c.code, name: c.name, flag: c.flag, currency: c.currency);
  }

  /// Tarmoq kechikishiga o'xshatish — yuklanish holati ko'rinib tursin
  Future<void> _tick() => Future<void>.delayed(const Duration(milliseconds: 120));

  final List<GoalProgress> _goals = [
    GoalProgress(
      id: 'demo-1',
      title: "Uy ta'miri",
      target: Money(BigInt.parse('10000000000'), 'UZS'),
      saved: Money(BigInt.parse('2500000000'), 'UZS'),
      remaining: Money(BigInt.parse('7500000000'), 'UZS'),
      ratio: 0.25,
      isComplete: false,
      daysLeft: 90,
      requiredPerMonth: Money(BigInt.parse('2500000000'), 'UZS'),
    ),
    GoalProgress(
      id: 'demo-2',
      title: "To'y",
      target: Money(BigInt.parse('5000000000'), 'UZS'),
      saved: Money(BigInt.parse('5000000000'), 'UZS'),
      remaining: Money(BigInt.zero, 'UZS'),
      ratio: 1,
      isComplete: true,
    ),
  ];

  final List<PendingTransfer> _pending = [
    PendingTransfer(
      id: 'demo-t1',
      corridorId: 'KR-UZ',
      sent: Money(BigInt.from(100000), 'KRW'),
      expected: Money(BigInt.parse('85400000'), 'UZS'),
      declaredAt: DateTime.now().subtract(const Duration(hours: 9)),
    ),
    PendingTransfer(
      id: 'demo-t2',
      corridorId: 'RU-UZ',
      sent: Money(BigInt.parse('1000000'), 'RUB'),
      expected: Money(BigInt.parse('150400000'), 'UZS'),
      declaredAt: DateTime.now().subtract(const Duration(hours: 30)),
    ),
  ];
}
