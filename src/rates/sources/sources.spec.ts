import { decToString } from '../../domain/decimal';
import { CbuSource, parseCbuDate, parseNominal, listCbuCurrencies } from './cbu.source';
import {
  KoreaEximSource,
  cleanEximNumber,
  listEximCurrencies,
  parseCurUnit,
} from './koreaexim.source';
import { crossRate, invertRate, rateDisagreement } from './cross';
import { ReferenceRate, isStale, ageMinutes, SOURCE_TRUST } from './source.port';

/** Eximbank javobining haqiqiy shakli — maydon nomlari API hujjatidan. */
const EXIM_BODY = JSON.stringify([
  {
    result: 1,
    cur_unit: 'USD',
    cur_nm: '미국 달러',
    ttb: '1,432.50',
    tts: '1,461.90',
    deal_bas_r: '1,447.20',
    bkpr: '1,447',
    kftc_deal_bas_r: '1,447.20',
    kftc_bkpr: '1,447',
  },
  {
    result: 1,
    cur_unit: 'JPY(100)',
    cur_nm: '일본 옌',
    ttb: '935.11',
    tts: '954.30',
    deal_bas_r: '944.71',
    bkpr: '944',
  },
]);

/** CBU javobining haqiqiy shakli. */
const CBU_USD_BODY = JSON.stringify([
  {
    id: 69,
    Code: '840',
    Ccy: 'USD',
    CcyNm_UZ: 'AQSH dollari',
    CcyNm_RU: 'Доллар США',
    CcyNm_EN: 'US Dollar',
    Nominal: '1',
    Rate: '12046.92',
    Diff: '-7.15',
    Date: '10.12.2026',
  },
]);

const NOW = new Date('2026-12-10T05:00:00Z');

describe('Koreya Eksport-Import banki', () => {
  const src = new KoreaEximSource('test-key');

  describe('cur_unit o\'qish', () => {
    it('nominalsiz va nominalli kodni ajratadi', () => {
      expect(parseCurUnit('USD')).toEqual(['USD', 1n]);
      expect(parseCurUnit('JPY(100)')).toEqual(['JPY', 100n]);
      expect(parseCurUnit('IDR(100)')).toEqual(['IDR', 100n]);
    });

    it('yaroqsizni rad etadi', () => {
      expect(parseCurUnit('')).toBeNull();
      expect(parseCurUnit('USDD')).toBeNull();
      expect(parseCurUnit('JPY(0)')).toBeNull();
    });
  });

  it('ming ajratgichni tozalaydi', () => {
    expect(cleanEximNumber('1,447.20')).toBe('1447.20');
    expect(cleanEximNumber('  1,234,567.89 ')).toBe('1234567.89');
    expect(cleanEximNumber(undefined)).toBeNull();
  });

  it('so\'rov manzilini yangi domenga yasaydi', () => {
    const req = src.buildRequest('USD', 'KRW', NOW);
    expect(req.url).toContain('oapi.koreaexim.go.kr');
    expect(req.url).toContain('searchdate=20261210');
    expect(req.url).toContain('data=AP01');
    expect(req.url).not.toContain('www.koreaexim.go.kr');
  });

  it('USD→KRW magna 매매기준율 ni beradi', () => {
    const r = src.parse(EXIM_BODY, 'USD', 'KRW', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(decToString(r.data.rate)).toBe('1447.20000000');
    expect(r.data.sourceKind).toBe('OFFICIAL_API');
  });

  it('KRW→USD teskari hisoblanadi', () => {
    const r = src.parse(EXIM_BODY, 'KRW', 'USD', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(decToString(r.data.rate)).toBe('0.0006909895');
  });

  it('JPY(100) nominalga bo\'linadi — aks holda 100 barobar xato', () => {
    const r = src.parse(EXIM_BODY, 'JPY', 'KRW', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    // 944.71 / 100 = 9.4471 KRW bitta yen uchun
    expect(decToString(r.data.rate)).toBe('9.44710000');
  });

  it('tts ustunini ham o\'qiydi — bankdan jo\'natish kursi', () => {
    const tts = new KoreaEximSource('k', 'tts');
    const r = tts.parse(EXIM_BODY, 'USD', 'KRW', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(decToString(r.data.rate)).toBe('1461.90000000');
    expect(tts.id).toBe('koreaexim:tts');
  });

  it('bo\'sh massiv — ish kuni emas, xato emas va qayta so\'rash mumkin', () => {
    const r = src.parse('[]', 'USD', 'KRW', NOW);
    expect(r.ok).toBe(false);
    if (r.ok) return;
    expect(r.status).toBe('EMPTY');
    expect(r.retryable).toBe(true);
  });

  it('result=3 — kalit xato, qayta so\'rash foydasiz', () => {
    const r = src.parse(JSON.stringify([{ result: 3 }]), 'USD', 'KRW', NOW);
    expect(r.ok).toBe(false);
    if (r.ok) return;
    expect(r.status).toBe('AUTH');
    expect(r.retryable).toBe(false);
  });

  it('result=4 — kunlik chegara, keyinroq qayta so\'raladi', () => {
    const r = src.parse(JSON.stringify([{ result: 4 }]), 'USD', 'KRW', NOW);
    expect(r.ok).toBe(false);
    if (r.ok) return;
    expect(r.status).toBe('RATE_LIMITED');
    expect(r.retryable).toBe(true);
  });

  it('valyuta javobda bo\'lmasa aniq aytadi', () => {
    const r = src.parse(EXIM_BODY, 'UZS', 'KRW', NOW);
    expect(r.ok).toBe(false);
    if (r.ok) return;
    expect(r.status).toBe('NOT_SUPPORTED');
  });

  it('buzuq JSON ni yutmaydi', () => {
    const r = src.parse('<html>502</html>', 'USD', 'KRW', NOW);
    expect(r.ok).toBe(false);
    if (r.ok) return;
    expect(r.status).toBe('PARSE_ERROR');
  });

  it('UZS ni qo\'llamasligini oldindan aytadi', () => {
    expect(src.supports('KRW', 'UZS')).toBe(false);
    expect(src.supports('KRW', 'USD')).toBe(true);
    expect(src.supports('USD', 'KRW')).toBe(true);
    expect(src.supports('KRW', 'KRW')).toBe(false);
  });

  it('javobdagi valyutalarni sanab beradi', () => {
    expect(listEximCurrencies(EXIM_BODY)).toEqual(['USD', 'JPY']);
    expect(listEximCurrencies('buzuq')).toEqual([]);
  });
});

describe('O\'zbekiston Markaziy banki', () => {
  const src = new CbuSource();

  it('kalit talab qilmaydi', () => {
    expect(src.needsApiKey).toBe(false);
  });

  it('so\'rov manzilini valyuta bilan yasaydi', () => {
    expect(src.buildRequest('USD', 'UZS').url).toBe(
      'https://cbu.uz/uz/arkhiv-kursov-valyut/json/USD/',
    );
    // Teskari yo'nalishda ham so'ralgan valyuta USD bo'lib qoladi
    expect(src.buildRequest('UZS', 'USD').url).toContain('/USD/');
  });

  it('USD→UZS rasmiy kursini beradi', () => {
    const r = src.parse(CBU_USD_BODY, 'USD', 'UZS', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(decToString(r.data.rate)).toBe('12046.92000000');
    expect(r.data.sourceKind).toBe('OFFICIAL_API');
  });

  it('e\'lon sanasini o\'qiydi — o\'qilgan vaqt bilan aralashtirmaydi', () => {
    const r = src.parse(CBU_USD_BODY, 'USD', 'UZS', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(r.data.asOf.toISOString()).toBe('2026-12-09T19:00:00.000Z'); // 10.12 00:00 +05
    expect(r.data.fetchedAt).toBe(NOW);
  });

  it('UZS→USD teskari hisoblanadi', () => {
    const r = src.parse(CBU_USD_BODY, 'UZS', 'USD', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(decToString(r.data.rate)).toBe('0.000083008769');
  });

  it('nominali 100 bo\'lgan valyutani bo\'ladi', () => {
    const body = JSON.stringify([
      { Ccy: 'KRW', Nominal: '100', Rate: '832.43', Date: '10.12.2026' },
    ]);
    const r = src.parse(body, 'KRW', 'UZS', NOW);
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    expect(decToString(r.data.rate)).toBe('8.32430000');
  });

  describe('nominal o\'qish', () => {
    it('bo\'sh bo\'lsa 1 deb oladi', () => {
      expect(parseNominal(undefined)).toBe(1n);
      expect(parseNominal('')).toBe(1n);
      expect(parseNominal('  ')).toBe(1n);
    });

    it('bo\'shliqli sonni o\'qiydi', () => {
      expect(parseNominal('1 000')).toBe(1000n);
    });

    it('nol va harfni rad etadi', () => {
      expect(parseNominal('0')).toBeNull();
      expect(parseNominal('abc')).toBeNull();
    });
  });

  describe('sana o\'qish', () => {
    it('DD.MM.YYYY ni o\'qiydi', () => {
      expect(parseCbuDate('01.03.2026')?.toISOString()).toBe('2026-02-28T19:00:00.000Z');
    });

    it('boshqa shaklni rad etadi', () => {
      expect(parseCbuDate('2026-03-01')).toBeNull();
      expect(parseCbuDate(undefined)).toBeNull();
    });
  });

  it('valyuta javobda bo\'lmasa aniq aytadi', () => {
    const r = src.parse(CBU_USD_BODY, 'EUR', 'UZS', NOW);
    expect(r.ok).toBe(false);
    if (r.ok) return;
    expect(r.status).toBe('NOT_SUPPORTED');
  });

  it('bir tomoni UZS bo\'lishini talab qiladi', () => {
    expect(src.supports('KRW', 'UZS')).toBe(true);
    expect(src.supports('UZS', 'RUB')).toBe(true);
    expect(src.supports('KRW', 'USD')).toBe(false);
  });

  it('javobdagi valyutalarni sanab beradi', () => {
    expect(listCbuCurrencies(CBU_USD_BODY)).toEqual(['USD']);
  });
});

describe('USD orqali ko\'paytirish', () => {
  const krwUsd: ReferenceRate = {
    base: 'KRW',
    quote: 'USD',
    rate: { v: 6909895n, s: 10 },
    asOf: new Date('2026-12-10T02:00:00Z'),
    fetchedAt: new Date('2026-12-10T04:00:00Z'),
    sourceId: 'koreaexim:deal_bas_r',
    sourceKind: 'OFFICIAL_API',
  };
  const usdUzs: ReferenceRate = {
    base: 'USD',
    quote: 'UZS',
    rate: { v: 1204692000000n, s: 8 },
    asOf: new Date('2026-12-09T19:00:00Z'),
    fetchedAt: new Date('2026-12-10T04:30:00Z'),
    sourceId: 'cbu',
    sourceKind: 'OFFICIAL_API',
  };

  it('KRW→UZS ni chiqaradi', () => {
    const r = crossRate(krwUsd, usdUzs, NOW);
    expect('error' in r).toBe(false);
    if ('error' in r) return;
    expect(r.rate.base).toBe('KRW');
    expect(r.rate.quote).toBe('UZS');
    // 12046.92 / 1447.20 ≈ 8.3243
    expect(Number(decToString(r.rate.rate))).toBeCloseTo(8.3243, 3);
  });

  it('natija eng ESKI oyoq vaqtini oladi — yangi ko\'rinib turmasligi uchun', () => {
    const r = crossRate(krwUsd, usdUzs, NOW);
    if ('error' in r) throw new Error('kutilmagan xato');
    expect(r.rate.asOf).toBe(usdUzs.asOf);
    expect(r.rate.fetchedAt).toBe(krwUsd.fetchedAt);
    expect(r.oldestLegAgeMinutes).toBe(600); // 19:00 → 05:00 = 10 soat
  });

  it('qaysi ikki manbadan chiqqanini yozib qo\'yadi', () => {
    const r = crossRate(krwUsd, usdUzs, NOW);
    if ('error' in r) throw new Error('kutilmagan xato');
    expect(r.rate.derivedFrom).toEqual(['koreaexim:deal_bas_r', 'cbu']);
    expect(r.rate.sourceId).toContain('cross(');
  });

  it('oyoqlar ulanmasa jim o\'tkazmaydi', () => {
    const r = crossRate(usdUzs, krwUsd, NOW);
    expect('error' in r).toBe(true);
  });

  it('o\'ziga qaytadigan ko\'paytmani rad etadi', () => {
    const usdKrw = invertRate(krwUsd);
    if ('error' in usdKrw) throw new Error('kutilmagan xato');
    const r = crossRate(krwUsd, usdKrw, NOW);
    expect('error' in r).toBe(true);
  });

  it('ishonchning eng pastini oladi', () => {
    const page: ReferenceRate = { ...usdUzs, sourceKind: 'PUBLIC_PAGE' };
    const r = crossRate(krwUsd, page, NOW);
    if ('error' in r) throw new Error('kutilmagan xato');
    expect(r.rate.sourceKind).toBe('PUBLIC_PAGE');
  });

  it('teskari burish aylanib kelganda bir xil qiymat beradi', () => {
    const inv = invertRate(usdUzs, 12);
    if ('error' in inv) throw new Error('kutilmagan xato');
    const back = invertRate(inv, 8);
    if ('error' in back) throw new Error('kutilmagan xato');
    expect(Number(decToString(back.rate))).toBeCloseTo(12046.92, 2);
  });
});

describe('manbalar kelishmovchiligi', () => {
  const mk = (v: bigint): ReferenceRate => ({
    base: 'KRW',
    quote: 'UZS',
    rate: { v, s: 4 },
    asOf: NOW,
    fetchedAt: NOW,
    sourceId: 'x',
    sourceKind: 'OFFICIAL_API',
  });

  it('bitta manbada kelishmovchilik yo\'q', () => {
    expect(rateDisagreement([mk(83243n)])).toBe(0);
  });

  it('farqni nisbat sifatida qaytaradi', () => {
    expect(rateDisagreement([mk(80000n), mk(84000n)])).toBeCloseTo(0.05, 4);
  });

  it('yaqin kurslarda kichik farq', () => {
    expect(rateDisagreement([mk(83243n), mk(83300n)])).toBeLessThan(0.01);
  });
});

describe('yangilik', () => {
  const r = { fetchedAt: new Date('2026-12-10T04:00:00Z') };

  it('yoshni daqiqada beradi', () => {
    expect(ageMinutes(r, NOW)).toBe(60);
  });

  it('kelajakdagi vaqtda manfiy bermaydi', () => {
    expect(ageMinutes({ fetchedAt: new Date('2026-12-10T06:00:00Z') }, NOW)).toBe(0);
  });

  it('yangilash davridan ikki barobar o\'tgani eski', () => {
    expect(isStale(r, 360, NOW)).toBe(false);
    expect(isStale(r, 20, NOW)).toBe(true);
  });
});

describe('ishonch tartibi', () => {
  it('hamkor API va kuzatilgan kurs rasmiy kursdan yuqori — jo\'natish kursi uchun', () => {
    expect(SOURCE_TRUST.PARTNER_API).toBeGreaterThan(SOURCE_TRUST.OFFICIAL_API);
    expect(SOURCE_TRUST.OBSERVED).toBeGreaterThan(SOURCE_TRUST.OFFICIAL_API);
  });

  it('qo\'lda kiritilgan eng past', () => {
    const vals = Object.values(SOURCE_TRUST);
    expect(SOURCE_TRUST.MANUAL).toBe(Math.min(...vals));
  });
});
