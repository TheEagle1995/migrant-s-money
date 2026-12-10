/// O'zbekiston Markaziy banki rasmiy kurslari — TO'G'RIDAN-TO'G'RI telefondan.
///
/// NEGA SERVERSIZ: CBU API kalit talab qilmaydi va ochiq. Ya'ni ilova backend
/// ko'tarilmagan holatda ham HAQIQIY rasmiy kursni ko'rsata oladi. Demo
/// rejimida faqat kanal kurslari o'ylab topilgan bo'lib qoladi, ma'lumotnoma
/// kursi esa haqiqiy.
///
/// NIMANI BERMAYDI: bu bozor o'rtasi / rasmiy kurs. Hanpass yoki Sentbe
/// sizga shu kursni BERMAYDI — ular o'z ustamasini qo'shadi. Shuning uchun
/// bu raqam taqqoslash ro'yxatiga tushmaydi, faqat o'lchov chizig'i sifatida
/// yuqorida turadi.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'dec.dart';

/// Rasmiy kurs: 1 birlik [base] necha [quote] turadi.
class OfficialRate {
  final String base;
  final String quote;
  final Dec rate;

  /// CBU e'lon qilgan sana (Toshkent kuni boshi).
  final DateTime asOf;

  /// Biz o'qigan vaqt.
  final DateTime fetchedAt;

  /// 'DIRECT' yoki 'PIVOT:UZS' — qanday chiqqani.
  final String path;

  const OfficialRate({
    required this.base,
    required this.quote,
    required this.rate,
    required this.asOf,
    required this.fetchedAt,
    required this.path,
  });

  int ageMinutes(DateTime now) {
    final m = now.difference(fetchedAt).inMinutes;
    return m < 0 ? 0 : m;
  }

  /// CBU kuniga bir marta e'lon qiladi — 26 soatdan oshgani eski.
  bool isStale(DateTime now) => now.difference(asOf).inHours > 26;
}

class CbuFailure implements Exception {
  final String reason;
  final bool retryable;
  CbuFailure(this.reason, {this.retryable = true});
  @override
  String toString() => reason;
}

/// Bitta valyuta kursi, nominalga bo'lingan holda.
class _CbuEntry {
  final Dec uzsPerUnit;
  final DateTime asOf;
  _CbuEntry(this.uzsPerUnit, this.asOf);
}

class CbuClient {
  final http.Client _http;
  final String lang;
  final Duration timeout;

  /// Kesh: CBU kuniga bir marta yangilanadi, har ochganda so'rash ortiqcha.
  final Map<String, _CbuEntry> _cache = {};
  final Map<String, DateTime> _cachedAt = {};
  final Duration cacheFor;

  CbuClient({
    http.Client? httpClient,
    this.lang = 'uz',
    this.timeout = const Duration(seconds: 10),
    this.cacheFor = const Duration(hours: 3),
  }) : _http = httpClient ?? http.Client();

  void close() => _http.close();

  Uri uriFor(String ccy) =>
      Uri.parse('https://cbu.uz/$lang/arkhiv-kursov-valyut/json/$ccy/');

  /// Bitta valyutaning so'mga nisbatan rasmiy kursi.
  Future<_CbuEntry> _entry(String ccy, DateTime now) async {
    final key = ccy.toUpperCase();
    final cached = _cache[key];
    final at = _cachedAt[key];
    if (cached != null && at != null && now.difference(at) < cacheFor) {
      return cached;
    }

    final http.Response res;
    try {
      res = await _http.get(uriFor(key)).timeout(timeout);
    } on TimeoutException {
      throw CbuFailure("Markaziy bank javob bermadi (vaqt tugadi)");
    } catch (e) {
      throw CbuFailure("Tarmoq xatosi: $e");
    }

    if (res.statusCode == 429) {
      throw CbuFailure("So'rov chegarasi — keyinroq urinib ko'ring");
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw CbuFailure("Markaziy bank ${res.statusCode} qaytardi");
    }

    final parsed = parseCbuBody(res.body, key, now);
    _cache[key] = parsed;
    _cachedAt[key] = now;
    return parsed;
  }

  /// [base] → [quote] kursi. Bir tomoni UZS bo'lsa to'g'ridan, aks holda
  /// UZS orqali ko'paytiriladi (RU→KG, RU→TJ, KZ→KG shunday chiqadi).
  Future<OfficialRate> rate(String base, String quote, {DateTime? at}) async {
    final now = at ?? DateTime.now();
    final b = base.toUpperCase();
    final q = quote.toUpperCase();

    if (b == q) throw CbuFailure("Bir xil valyuta", retryable: false);

    if (q == 'UZS') {
      final e = await _entry(b, now);
      return OfficialRate(
        base: b, quote: q, rate: e.uzsPerUnit,
        asOf: e.asOf, fetchedAt: now, path: 'DIRECT',
      );
    }
    if (b == 'UZS') {
      final e = await _entry(q, now);
      return OfficialRate(
        base: b, quote: q,
        rate: Dec.one.divide(e.uzsPerUnit, 12),
        asOf: e.asOf, fetchedAt: now, path: 'DIRECT',
      );
    }

    // UZS orqali: base→UZS × UZS→quote
    final left = await _entry(b, now);
    final right = await _entry(q, now);
    final crossed = left.uzsPerUnit.divide(right.uzsPerUnit, 10);

    // Eng eski oyoq vaqtini olamiz — yangi ko'rinib turgan eski raqam bermaslik uchun
    final asOf = left.asOf.isBefore(right.asOf) ? left.asOf : right.asOf;
    return OfficialRate(
      base: b, quote: q, rate: crossed,
      asOf: asOf, fetchedAt: now, path: 'PIVOT:UZS',
    );
  }
}

/// Dollar tayanchi: 1 USD necha mahalliy valyuta, va tayanch summa.
///
/// NEGA KERAK: Koreyadan yuboradigan odam won↔so'm kursiga qaramaydi.
/// "100 dollar qancha won" ni ko'radi va shunga moslab won jo'natadi,
/// chunki uyda dollar olinadi.
class UsdAnchor {
  final String localCurrency;

  /// 1 USD necha [localCurrency].
  final Dec perUsd;

  final int anchorUsd;

  /// [anchorUsd] dollar necha minor birlik mahalliy valyuta.
  final BigInt anchorLocalMinor;

  final DateTime asOf;
  final DateTime fetchedAt;

  const UsdAnchor({
    required this.localCurrency,
    required this.perUsd,
    required this.anchorUsd,
    required this.anchorLocalMinor,
    required this.asOf,
    required this.fetchedAt,
  });

  bool isStale(DateTime now) => now.difference(asOf).inHours > 26;

  /// Mahalliy summa qancha dollar — kiritilgan summa yonida ko'rsatish uchun.
  String toUsdMajor(BigInt localMinor, int localDigits) {
    if (!perUsd.isPositive) throw CbuFailure("Kurs musbat emas", retryable: false);
    return Dec(localMinor, localDigits).divide(perUsd, 2).toString();
  }
}

extension CbuUsdAnchor on CbuClient {
  /// USD→local kursi ikki "X→UZS" kursidan chiqadi, qo'shimcha API kerak emas.
  /// Istalgan davlat uchun ishlaydi, chunki CBU hammasini so'mga beradi.
  Future<UsdAnchor> usdAnchor(
    String localCurrency, {
    int anchorUsd = 100,
    required int localMinorDigits,
    DateTime? at,
  }) async {
    final now = at ?? DateTime.now();
    final local = localCurrency.toUpperCase();
    if (local == 'USD') {
      throw CbuFailure("Mahalliy valyuta USD — tayanch kerak emas", retryable: false);
    }
    if (anchorUsd <= 0) {
      throw CbuFailure("Tayanch summa musbat bo'lishi kerak", retryable: false);
    }

    final usd = await rate('USD', 'UZS', at: now);
    final loc = local == 'UZS' ? null : await rate(local, 'UZS', at: now);

    final perUsd = loc == null ? usd.rate : usd.rate.divide(loc.rate, 8);
    final asOf = loc == null
        ? usd.asOf
        : (usd.asOf.isBefore(loc.asOf) ? usd.asOf : loc.asOf);

    return UsdAnchor(
      localCurrency: local,
      perUsd: perUsd,
      anchorUsd: anchorUsd,
      anchorLocalMinor: anchorMinor(perUsd, anchorUsd, localMinorDigits),
      asOf: asOf,
      fetchedAt: now,
    );
  }
}

/// [anchorUsd] dollar necha minor birlik — valyuta kasri hisobga olinadi.
BigInt anchorMinor(Dec perUsd, int anchorUsd, int localMinorDigits) {
  final usd = Dec(BigInt.from(anchorUsd) * BigInt.from(100), 2);
  return (usd * perUsd).rescale(localMinorDigits).v;
}

/// Javobni o'qish — tarmoqdan ajratilgan, shuning uchun test qilinadi.
_CbuEntry parseCbuBody(String body, String expectCcy, DateTime now) {
  final dynamic decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    throw CbuFailure("Javob JSON emas", retryable: false);
  }
  if (decoded is! List) {
    throw CbuFailure("Javob massiv emas", retryable: false);
  }
  if (decoded.isEmpty) {
    throw CbuFailure("Javob bo'sh");
  }

  final row = decoded.firstWhere(
    (r) => r is Map && (r['Ccy'] as String?)?.trim().toUpperCase() == expectCcy,
    orElse: () => null,
  );
  if (row == null) {
    throw CbuFailure("$expectCcy Markaziy bank ro'yxatida yo'q", retryable: false);
  }

  final m = row as Map;
  final rateRaw = Dec.tryParse((m['Rate'] as String?)?.trim());
  if (rateRaw == null || !rateRaw.isPositive) {
    throw CbuFailure("Kurs o'qilmadi: ${m['Rate']}", retryable: false);
  }

  final nominal = parseNominal(m['Nominal'] as String?);
  if (nominal == null) {
    throw CbuFailure("Nominal o'qilmadi: ${m['Nominal']}", retryable: false);
  }

  final perUnit = rateRaw.divide(Dec(nominal, 0), 8);
  return _CbuEntry(perUnit, parseCbuDate(m['Date'] as String?) ?? now);
}

/// Nominal bo'sh bo'lsa 1. Nol yoki harf — xato.
BigInt? parseNominal(String? raw) {
  if (raw == null) return BigInt.one;
  final t = raw.trim().replaceAll(RegExp(r'\s'), '');
  if (t.isEmpty) return BigInt.one;
  if (!RegExp(r'^\d+$').hasMatch(t)) return null;
  final n = BigInt.parse(t);
  return n > BigInt.zero ? n : null;
}

/// CBU "DD.MM.YYYY" beradi. Toshkent UTC+5, kurs kun boshida amal qiladi.
DateTime? parseCbuDate(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(raw.trim());
  if (m == null) return null;
  return DateTime.tryParse('${m.group(3)}-${m.group(2)}-${m.group(1)}T00:00:00+05:00');
}
