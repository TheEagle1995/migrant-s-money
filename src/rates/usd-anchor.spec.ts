import { decToString, parseDec } from '../domain/decimal';
import { formatMinor } from '../domain/currency';
import { COUNTRIES, liveCorridors } from '../domain/corridor';
import { ReferenceRate } from './sources/source.port';
import {
  anchorInMinor,
  minorToUsdMajor,
  usdAnchorDirect,
  usdAnchorFromUzs,
} from './usd-anchor';

const NOW = new Date('2026-12-10T05:00:00Z');

const mk = (base: string, quote: string, rate: string, asOf = NOW): ReferenceRate => ({
  base: base as never,
  quote: quote as never,
  rate: parseDec(rate)!,
  asOf,
  fetchedAt: NOW,
  sourceId: `${base}-${quote}`,
  sourceKind: 'OFFICIAL_API',
});

describe('dollar tayanchi', () => {
  const usdUzs = mk('USD', 'UZS', '12046.92');
  const krwUzs = mk('KRW', 'UZS', '8.32430000');

  it('ikki "X→UZS" kursidan USD→KRW ni chiqaradi', () => {
    const a = usdAnchorFromUzs(usdUzs, krwUzs);
    expect('error' in a).toBe(false);
    if ('error' in a) return;
    // 12046.92 / 8.3243 = 1447.19916389
    expect(decToString(a.perUsd)).toBe('1447.19916389');
    expect(a.localCurrency).toBe('KRW');
  });

  it('100 dollar necha won — odam aslida shunga qaraydi', () => {
    const a = usdAnchorFromUzs(usdUzs, krwUzs, 100);
    if ('error' in a) throw new Error(a.error);
    // KRW kasrsiz, shuning uchun minor = major
    expect(a.anchorLocalMinor).toBe(144720n);
    expect(formatMinor(a.anchorLocalMinor, 'KRW')).toBe('144,720');
  });

  it('tayanch summani o\'zgartirish mumkin', () => {
    const a = usdAnchorFromUzs(usdUzs, krwUzs, 500);
    if ('error' in a) throw new Error(a.error);
    expect(a.anchorUsd).toBe(500);
    expect(a.anchorLocalMinor).toBe(723600n);
  });

  it('to\'g\'ridan-to\'g\'ri USD→KRW kursidan ham ishlaydi', () => {
    const a = usdAnchorDirect(mk('USD', 'KRW', '1447.20'), 100);
    if ('error' in a) throw new Error(a.error);
    expect(decToString(a.perUsd)).toBe('1447.20');
    expect(a.anchorLocalMinor).toBe(144720n);
  });

  it('ikki yo\'l yaqin, lekin bir xil emas — manbalar mustaqil e\'lon qiladi', () => {
    // CBU KRW kursini MUSTAQIL e'lon qiladi, Eximbank USD/KRW ni ham.
    // Ya'ni ikki yo'l bir xil raqam bermasligi normal — muhimi, farq kichik.
    // Farq kattalashsa, manbalardan biri eskirgan degani.
    const cbuKrw = mk('KRW', 'UZS', '8.31000000');
    const viaCbu = usdAnchorFromUzs(usdUzs, cbuKrw, 100);
    const direct = usdAnchorDirect(mk('USD', 'KRW', '1447.20'), 100);
    if ('error' in viaCbu || 'error' in direct) throw new Error('kutilmagan xato');

    expect(viaCbu.anchorLocalMinor).toBe(144969n);
    expect(viaCbu.anchorLocalMinor).not.toBe(direct.anchorLocalMinor);

    const diff =
      Math.abs(Number(viaCbu.anchorLocalMinor) - Number(direct.anchorLocalMinor)) /
      Number(direct.anchorLocalMinor);
    expect(diff).toBeLessThan(0.01);
  });

  it('eng eski oyoq vaqtini oladi', () => {
    const old = mk('KRW', 'UZS', '8.32430000', new Date('2026-12-08T19:00:00Z'));
    const a = usdAnchorFromUzs(usdUzs, old);
    if ('error' in a) throw new Error(a.error);
    expect(a.asOf).toEqual(old.asOf);
  });

  it('qaysi manbalardan chiqqanini yozadi', () => {
    const a = usdAnchorFromUzs(usdUzs, krwUzs);
    if ('error' in a) throw new Error(a.error);
    expect(a.derivedFrom).toEqual(['USD-UZS', 'KRW-UZS']);
  });

  describe('xato holatlar — jim noto\'g\'ri raqam bermaydi', () => {
    it('oyoqlar teskari qo\'yilsa tutadi', () => {
      expect('error' in usdAnchorFromUzs(krwUzs, usdUzs)).toBe(true);
    });

    it('ikkinchi oyoq UZS ga nisbatan bo\'lmasa tutadi', () => {
      expect('error' in usdAnchorFromUzs(usdUzs, mk('KRW', 'USD', '0.00069'))).toBe(true);
    });

    it('mahalliy valyuta USD bo\'lsa tayanch kerak emas', () => {
      expect('error' in usdAnchorFromUzs(usdUzs, usdUzs)).toBe(true);
      expect('error' in usdAnchorDirect(mk('USD', 'USD', '1'))).toBe(true);
    });

    it('musbat bo\'lmagan kursni rad etadi', () => {
      expect('error' in usdAnchorFromUzs(usdUzs, mk('KRW', 'UZS', '0'))).toBe(true);
    });

    it('musbat bo\'lmagan tayanch summani rad etadi', () => {
      expect('error' in usdAnchorFromUzs(usdUzs, krwUzs, 0)).toBe(true);
      expect('error' in usdAnchorFromUzs(usdUzs, krwUzs, -100)).toBe(true);
      expect('error' in usdAnchorFromUzs(usdUzs, krwUzs, NaN)).toBe(true);
    });
  });

  describe('valyuta kasri', () => {
    it('kasrsiz valyutada butun son beradi', () => {
      expect(anchorInMinor(parseDec('1447.20')!, 100, 'KRW')).toBe(144720n);
    });

    it('ikki kasrli valyutada minor birlikka keltiradi', () => {
      // 1 USD = 12046.92 UZS → 100 USD = 1 204 692.00 so'm = 120469200 tiyin
      expect(anchorInMinor(parseDec('12046.92')!, 100, 'UZS')).toBe(120469200n);
      // formatMinor kasr nol bo'lsa ko'rsatmaydi — shuning uchun kasrsiz
      expect(formatMinor(anchorInMinor(parseDec('12046.92')!, 100, 'UZS'), 'UZS'))
        .toBe('1 204 692');
      expect(formatMinor(anchorInMinor(parseDec('12046.92')!, 100, 'UZS'), 'UZS', { decimals: true }))
        .toBe('1 204 692,00');
    });

    it('uch kasrli valyutada ham to\'g\'ri', () => {
      // KWD uch kasrli: 1 USD = 0.306 KWD → 100 USD = 30.600 KWD = 30600 fils
      expect(anchorInMinor(parseDec('0.306')!, 100, 'KWD')).toBe(30600n);
    });
  });

  describe('teskari hisob — kiritilgan summa qancha dollar', () => {
    it('won summasini dollarga aylantiradi', () => {
      expect(minorToUsdMajor(150000n, parseDec('1447.20')!, 'KRW')).toBe('103.65');
    });

    it('so\'m summasini dollarga aylantiradi', () => {
      expect(minorToUsdMajor(120469200n, parseDec('12046.92')!, 'UZS')).toBe('100.00');
    });

    it('nol kursda tashlaydi', () => {
      expect(() => minorToUsdMajor(1000n, parseDec('0')!, 'KRW')).toThrow();
    });

    it('aylanib qaytganda bir xil summa chiqadi', () => {
      const perUsd = parseDec('1447.20')!;
      const minor = anchorInMinor(perUsd, 100, 'KRW');
      expect(minorToUsdMajor(minor, perUsd, 'KRW')).toBe('100.00');
    });
  });
});

describe('qabul valyutasi tanlovi', () => {
  it('O\'zbekistonda so\'m ham, dollar ham olinadi', () => {
    expect(COUNTRIES.UZ.payoutCurrencies).toEqual(['UZS', 'USD']);
  });

  it('standart tanlov — birinchi element va u davlat valyutasi', () => {
    for (const c of Object.values(COUNTRIES)) {
      expect(c.payoutCurrencies.length).toBeGreaterThan(0);
      expect(c.payoutCurrencies[0]).toBe(c.currency);
    }
  });

  it('har bir davlatda takror valyuta yo\'q', () => {
    for (const c of Object.values(COUNTRIES)) {
      expect(new Set(c.payoutCurrencies).size).toBe(c.payoutCurrencies.length);
    }
  });

  it('qabul qiluvchi davlatlarda kamida bitta valyuta bor', () => {
    for (const c of liveCorridors()) {
      expect(COUNTRIES[c.recv].payoutCurrencies.length).toBeGreaterThan(0);
    }
  });
});
