import {
  addDec,
  cmpDec,
  decToString,
  divDec,
  mulDec,
  parseDec,
  parseDecOrThrow,
  rescale,
  subDec,
} from './decimal';

describe('o\'nlik son', () => {
  describe('o\'qish', () => {
    it('kasrli va butun sonni o\'qiydi', () => {
      expect(parseDec('1447.20')).toEqual({ v: 144720n, s: 2 });
      expect(parseDec('1447')).toEqual({ v: 1447n, s: 0 });
      expect(parseDec('0.00008333')).toEqual({ v: 8333n, s: 8 });
    });

    it('manfiyni o\'qiydi', () => {
      expect(parseDec('-7.15')).toEqual({ v: -715n, s: 2 });
    });

    it('son bo\'lmaganni rad etadi', () => {
      // Ming ajratgich ataylab rad etiladi: vergul qaysi roldaligi valyutaga
      // qarab o'zgaradi, bu yerda taxmin qilish xato manbai.
      expect(parseDec('1,447.20')).toBeNull();
      expect(parseDec('')).toBeNull();
      expect(parseDec('abc')).toBeNull();
      expect(parseDec('1.2.3')).toBeNull();
      expect(parseDec('1447.')).toBeNull();
      expect(parseDec(null)).toBeNull();
      expect(parseDec(undefined)).toBeNull();
    });

    it('xato bo\'lsa nom bilan tashlaydi', () => {
      expect(() => parseDecOrThrow('xxx', 'deal_bas_r')).toThrow(/deal_bas_r/);
    });
  });

  describe('amallar', () => {
    it('har xil kasrni qo\'shadi', () => {
      expect(decToString(addDec(parseDec('1.5')!, parseDec('2.25')!))).toBe('3.75');
      expect(decToString(subDec(parseDec('10')!, parseDec('0.001')!))).toBe('9.999');
    });

    it('ko\'paytirishda hech narsa yo\'qolmaydi', () => {
      const r = mulDec(parseDec('1.5')!, parseDec('1.5')!);
      expect(decToString(r)).toBe('2.25');
    });

    it('bo\'lishda yarimdan yuqorisi uzoqlashtiriladi', () => {
      expect(decToString(divDec(parseDec('1')!, parseDec('3')!, 4))).toBe('0.3333');
      expect(decToString(divDec(parseDec('2')!, parseDec('3')!, 4))).toBe('0.6667');
      expect(decToString(divDec(parseDec('1')!, parseDec('2')!, 0))).toBe('1');
      expect(decToString(divDec(parseDec('-1')!, parseDec('2')!, 0))).toBe('-1');
    });

    it('nolga bo\'lishda tashlaydi', () => {
      expect(() => divDec(parseDec('1')!, parseDec('0')!, 2)).toThrow(/Nolga/);
    });

    it('kasrni oshirganda qiymat o\'zgarmaydi', () => {
      const a = parseDec('8.32')!;
      expect(decToString(rescale(a, 6))).toBe('8.320000');
      expect(cmpDec(rescale(a, 6), a)).toBe(0);
    });

    it('kasrni kamaytirganda yumalatadi', () => {
      expect(decToString(rescale(parseDec('8.3249')!, 2))).toBe('8.32');
      expect(decToString(rescale(parseDec('8.3250')!, 2))).toBe('8.33');
    });
  });

  describe('satrga aylantirish', () => {
    it('nolni to\'ldiradi', () => {
      expect(decToString({ v: 5n, s: 3 })).toBe('0.005');
      expect(decToString({ v: 0n, s: 2 })).toBe('0.00');
      expect(decToString({ v: -5n, s: 3 })).toBe('-0.005');
    });

    it('o\'qib-yozib aylanganda o\'zgarmaydi', () => {
      for (const s of ['1447.20', '0.00008333', '-7.15', '12046.92', '9.3104']) {
        expect(decToString(parseDec(s)!)).toBe(s);
      }
    });
  });

  it('katta sonda aniqlikni yo\'qotmaydi — float bilan yo\'qolar edi', () => {
    // 10 million so'mni KRW'ga: float bilan oxirgi raqamlar adashadi
    const uzs = parseDec('10000000.00')!;
    const rate = parseDec('8.32431234')!;
    const krw = divDec(uzs, rate, 2);
    expect(decToString(krw)).toBe('1201300.43');
  });
});
