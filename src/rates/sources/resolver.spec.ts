import { decToString } from '../../domain/decimal';
import { CbuSource } from './cbu.source';
import { KoreaEximSource } from './koreaexim.source';
import { DEFAULT_PIVOTS, Fetcher, ReferenceRateResolver } from './resolver';
import { HttpRequest } from './source.port';
import { LOCAL_REFERENCES, localReference, referenceCoverage, wiredReferences } from './central-banks';
import { COUNTRIES, CountryCode, liveCorridors } from '../../domain/corridor';

const NOW = new Date('2026-12-10T05:00:00Z');

const EXIM_BODY = JSON.stringify([
  { result: 1, cur_unit: 'USD', deal_bas_r: '1,447.20', tts: '1,461.90', ttb: '1,432.50' },
]);
const CBU_USD = JSON.stringify([
  { Ccy: 'USD', Nominal: '1', Rate: '12046.92', Date: '10.12.2026' },
]);
const CBU_KRW = JSON.stringify([
  { Ccy: 'KRW', Nominal: '100', Rate: '832.43', Date: '10.12.2026' },
]);

/** So'rovlarni yozib boradigan soxta tarmoq. */
function fakeNet(routes: Array<[RegExp, { status: number; body: string }]>): {
  fetcher: Fetcher;
  calls: string[];
} {
  const calls: string[] = [];
  const fetcher: Fetcher = async (req: HttpRequest) => {
    calls.push(req.url);
    for (const [re, res] of routes) {
      if (re.test(req.url)) return res;
    }
    return { status: 404, body: 'not found' };
  };
  return { fetcher, calls };
}

describe('ma\'lumotnoma kursini topish', () => {
  it('KRW→UZS ni CBU dan to\'g\'ridan-to\'g\'ri oladi', async () => {
    const { fetcher, calls } = fakeNet([[/cbu\.uz.*KRW/, { status: 200, body: CBU_KRW }]]);
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('KRW', 'UZS', NOW);

    expect(r.path).toBe('DIRECT');
    expect(r.rate).not.toBeNull();
    expect(decToString(r.rate!.rate)).toBe('8.32430000');
    expect(calls).toHaveLength(1);
  });

  it('CBU yo\'q bo\'lsa USD orqali ko\'paytiradi', async () => {
    const { fetcher } = fakeNet([
      [/koreaexim/, { status: 200, body: EXIM_BODY }],
      [/cbu\.uz.*USD/, { status: 200, body: CBU_USD }],
      // KRW so'rovi bo'sh qaytadi — CBU'da KRW yo'qdek
      [/cbu\.uz.*KRW/, { status: 200, body: '[]' }],
    ]);
    const r = await new ReferenceRateResolver(
      [new CbuSource(), new KoreaEximSource('k')],
      fetcher,
    ).resolve('KRW', 'UZS', NOW);

    expect(r.path).toBe('PIVOT');
    expect(Number(decToString(r.rate!.rate))).toBeCloseTo(8.3243, 3);
    expect(r.rate!.derivedFrom).toHaveLength(2);
  });

  it('teskari yo\'nalishni burab oladi', async () => {
    // UZS→KRW so'ralsa, CBU KRW so'rovini beradi va natija burаladi
    const { fetcher } = fakeNet([[/cbu\.uz.*KRW/, { status: 200, body: CBU_KRW }]]);
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('UZS', 'KRW', NOW);

    // CbuSource UZS→KRW ni o'zi qo'llaydi, shuning uchun DIRECT
    expect(r.path).toBe('DIRECT');
    expect(Number(decToString(r.rate!.rate))).toBeCloseTo(1 / 8.3243, 6);
  });

  it('bir xil valyutada hisoblamaydi', async () => {
    const { fetcher, calls } = fakeNet([]);
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('UZS', 'UZS', NOW);
    expect(r.rate).toBeNull();
    expect(calls).toHaveLength(0);
  });

  it('kalit xato bo\'lsa AUTH deb belgilaydi', async () => {
    const { fetcher } = fakeNet([
      [/koreaexim/, { status: 200, body: JSON.stringify([{ result: 3 }]) }],
    ]);
    // KRW→USD ni faqat Eximbank qo'llaydi, ya'ni uning xatosi ko'rinadi
    const r = await new ReferenceRateResolver(
      [new KoreaEximSource('yomon-kalit')],
      fetcher,
    ).resolve('KRW', 'USD', NOW);

    expect(r.rate).toBeNull();
    expect(r.attempts.some((a) => a.status === 'AUTH')).toBe(true);
  });

  it('qo\'llamaydigan manbaga so\'rov yubormaydi', async () => {
    const { fetcher, calls } = fakeNet([[/cbu\.uz.*KRW/, { status: 200, body: CBU_KRW }]]);
    const r = await new ReferenceRateResolver(
      [new KoreaEximSource('k'), new CbuSource()],
      fetcher,
    ).resolve('KRW', 'UZS', NOW);

    expect(r.rate).not.toBeNull();
    // Eximbank UZS bermaydi — bekorga so'rov ketmasligi kerak
    expect(calls.some((u) => u.includes('koreaexim'))).toBe(false);
  });

  it('HTTP 429 ni chegara deb belgilaydi', async () => {
    const { fetcher } = fakeNet([[/cbu/, { status: 429, body: '' }]]);
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('KRW', 'UZS', NOW);
    expect(r.rate).toBeNull();
    expect(r.attempts[0].status).toBe('RATE_LIMITED');
  });

  it('tarmoq uzilsa yiqilmaydi, sababini qaytaradi', async () => {
    const fetcher: Fetcher = async () => {
      throw new Error('ECONNRESET');
    };
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('KRW', 'UZS', NOW);
    expect(r.rate).toBeNull();
    expect(r.attempts[0].status).toBe('NETWORK');
    expect(r.attempts[0].message).toContain('ECONNRESET');
  });

  it('hech narsa topilmasa nol emas, sabab qaytaradi', async () => {
    const { fetcher } = fakeNet([]);
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('KRW', 'THB', NOW);
    expect(r.rate).toBeNull();
    expect(r.path).toBe('NONE');
    expect(r.reason).toBeTruthy();
  });

  it('USD bir tomonda bo\'lsa cheksiz aylanmaydi', async () => {
    const { fetcher } = fakeNet([]);
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('USD', 'THB', NOW);
    expect(r.rate).toBeNull();
    expect(r.reason).toBeTruthy();
  });
});

describe('davlatlar qamrovi', () => {
  /** Jonli yo'nalishlarda qatnashadigan barcha davlatlar. */
  const liveCountries = (): CountryCode[] => {
    const s = new Set<CountryCode>();
    for (const c of liveCorridors()) {
      s.add(c.send);
      s.add(c.recv);
    }
    return [...s];
  };

  it('har bir jonli yo\'nalish uchun ma\'lumotnoma kursi bor', () => {
    const countries = liveCountries();
    expect(countries.length).toBeGreaterThan(10);
    for (const c of countries) {
      const cov = referenceCoverage(c);
      expect(cov.hasReference).toBe(true);
      expect(cov.via).toBeTruthy();
    }
  });

  it('CBU bilan qoplangan — har bir davlat valyutasi ma\'lum', () => {
    for (const c of liveCountries()) {
      const spec = COUNTRIES[c];
      expect(spec).toBeDefined();
      expect(spec.currency).toBeTruthy();
    }
  });

  it('UZ qatnashmagan yo\'nalishlar ham bor — ular UZS orqali o\'tadi', () => {
    const withoutUz = liveCorridors().filter((c) => c.send !== 'UZ' && c.recv !== 'UZ');
    // Bu yo'nalishlar uchun USD orqali o'tish ishlamaydi (CBU USD→KGS bermaydi),
    // shuning uchun DEFAULT_PIVOTS ichida UZS ham bo'lishi SHART.
    expect(withoutUz.map((c) => c.id).sort()).toEqual(['KZ-KG', 'RU-KG', 'RU-TJ']);
    expect(DEFAULT_PIVOTS).toContain('UZS');
  });

  it('UZ qatnashmagan yo\'nalish UZS orqali chiqadi — faqat CBU bilan', async () => {
    const { fetcher } = fakeNet([
      [/cbu\.uz.*RUB/, { status: 200, body: JSON.stringify([{ Ccy: 'RUB', Nominal: '1', Rate: '152.40', Date: '10.12.2026' }]) }],
      [/cbu\.uz.*KGS/, { status: 200, body: JSON.stringify([{ Ccy: 'KGS', Nominal: '1', Rate: '138.10', Date: '10.12.2026' }]) }],
      [/cbu\.uz.*USD/, { status: 200, body: CBU_USD }],
    ]);
    const r = await new ReferenceRateResolver([new CbuSource()], fetcher).resolve('RUB', 'KGS', NOW);

    expect(r.path).toBe('PIVOT');
    // 152.40 / 138.10 ≈ 1.1035 som bitta rubl uchun
    expect(Number(decToString(r.rate!.rate))).toBeCloseTo(1.1035, 3);
  });

  it('WIRED manbalar haqiqatan sourceId ga ega', () => {
    for (const r of wiredReferences()) {
      expect(r.sourceId).toBeTruthy();
    }
  });

  it('ro\'yxatda takror davlat yo\'q', () => {
    const codes = LOCAL_REFERENCES.map((r) => r.country);
    expect(new Set(codes).size).toBe(codes.length);
  });

  it('mahalliy ko\'rinish faqat ikki davlat uchun yozilgan — qolgani CBU', () => {
    // Bu testning maqsadi: holat o'zgarsa test yiqilib, ro'yxat ham
    // yangilanganini majbur qiladi. Soni emas, halolligi muhim.
    expect(wiredReferences().map((r) => r.country).sort()).toEqual(['KR', 'UZ']);
    expect(localReference('RU')?.status).toBe('DOCUMENTED');
    expect(referenceCoverage('RU').hasLocalView).toBe(false);
    expect(referenceCoverage('KR').hasLocalView).toBe(true);
  });
});
