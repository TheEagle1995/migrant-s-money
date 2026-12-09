/**
 * KRW→UZS kursini USD orqali chiqarish.
 *
 * NEGA: Eximbank UZS bermaydi, CBU esa KRW'ni UZS'ga beradi — lekin ikkinchisi
 * O'zbekiston rasmiy kursi, Naver ko'rsatadigan koreys 매매기준율 emas. Ikkisi
 * bir xil emas va farqi sezilarli bo'lishi mumkin. Shuning uchun ikki yo'l
 * ham qoldirilgan va qaysi biri ishlatilgani ilovada ko'rinadi:
 *
 *   to'g'ri:    CBU(KRW→UZS)                       — bitta rasmiy manba
 *   ko'paytma:  Eximbank(KRW→USD) × CBU(USD→UZS)   — Naver asosi + rasmiy UZS
 *
 * KO'PAYTMA XATOSI: ikki kurs bir vaqtda e'lon qilinmaydi (Eximbank ~11:00 KST,
 * CBU Toshkent kuni boshida). Ya'ni natija eng eski oyog'i qanchalik eski
 * bo'lsa, shunchalik eski. `asOf` eng eskisidan olinadi — yangi ko'rinib
 * turgan, lekin aslida eski raqam berishdan ko'ra halolroq.
 */

import { CurrencyCode } from '../../domain/currency';
import { Dec, decToString, divDec, mulDec, rescale } from '../../domain/decimal';
import { ReferenceRate, SourceKind } from './source.port';

export interface CrossResult {
  rate: ReferenceRate;
  /** Eng eski oyoq qancha vaqt oldin e'lon qilingan (daqiqa). */
  oldestLegAgeMinutes: number;
}

/**
 * Ikki kursni ko'paytiradi: base→pivot va pivot→quote.
 * Oyoqlar mos kelmasa xato qaytaradi — jim o'tkazib yubormaydi, chunki
 * teskari qo'yilgan kurs 100 barobar xato beradi va buni sezish qiyin.
 */
export function crossRate(
  left: ReferenceRate,
  right: ReferenceRate,
  now: Date,
): CrossResult | { error: string } {
  if (left.quote !== right.base) {
    return {
      error: `Oyoqlar ulanmaydi: ${left.base}→${left.quote} va ${right.base}→${right.quote}`,
    };
  }
  if (left.base === right.quote) {
    return { error: `Ko'paytma o'ziga qaytadi: ${left.base}` };
  }
  if (left.rate.v <= 0n || right.rate.v <= 0n) {
    return { error: "Kurs musbat emas" };
  }

  const product: Dec = rescale(mulDec(left.rate, right.rate), 10);

  const asOf = left.asOf <= right.asOf ? left.asOf : right.asOf;
  const fetchedAt = left.fetchedAt <= right.fetchedAt ? left.fetchedAt : right.fetchedAt;

  // Ishonch ikkisining eng pasti bo'yicha.
  const kind: SourceKind =
    left.sourceKind === right.sourceKind ? left.sourceKind : lowerTrust(left.sourceKind, right.sourceKind);

  return {
    rate: {
      base: left.base,
      quote: right.quote,
      rate: product,
      asOf,
      fetchedAt,
      sourceId: `cross(${left.sourceId}×${right.sourceId})`,
      sourceKind: kind,
      derivedFrom: [left.sourceId, right.sourceId],
    },
    oldestLegAgeMinutes: Math.max(0, Math.floor((now.getTime() - asOf.getTime()) / 60000)),
  };
}

function lowerTrust(a: SourceKind, b: SourceKind): SourceKind {
  const order: SourceKind[] = ['MANUAL', 'PUBLIC_PAGE', 'OFFICIAL_API', 'OBSERVED', 'PARTNER_API'];
  return order.indexOf(a) <= order.indexOf(b) ? a : b;
}

/** Kursni teskari buradi: base→quote dan quote→base. */
export function invertRate(r: ReferenceRate, scale = 10): ReferenceRate | { error: string } {
  if (r.rate.v <= 0n) return { error: "Kurs musbat emas" };
  const inverted = divDec({ v: 1n, s: 0 }, r.rate, scale);
  return {
    ...r,
    base: r.quote,
    quote: r.base,
    rate: inverted,
    sourceId: `inv(${r.sourceId})`,
    derivedFrom: [...(r.derivedFrom ?? [r.sourceId])],
  };
}

/**
 * Bir nechta yo'ldan kelgan kurslarni solishtiradi va ularning tarqalishini
 * qaytaradi. Agar to'g'ri kurs va ko'paytma kurs bir-biridan ko'p farq qilsa,
 * bu manbalardan biri eskirgan yoki nominal xato o'qilgan degani —
 * foydalanuvchiga ko'rsatishdan oldin ogohlantirish kerak.
 */
export function rateDisagreement(rates: ReferenceRate[]): number {
  const positive = rates.filter((r) => r.rate.v > 0n);
  if (positive.length < 2) return 0;
  const nums = positive.map((r) => Number(decToString(r.rate)));
  const min = Math.min(...nums);
  const max = Math.max(...nums);
  if (min <= 0) return 0;
  return (max - min) / min;
}

/** 2% dan ortiq farq — manbalardan biri ishonchsiz. */
export const MAX_SANE_DISAGREEMENT = 0.02;

export function pivotFor(base: CurrencyCode, quote: CurrencyCode): CurrencyCode | null {
  if (base === 'USD' || quote === 'USD') return null;
  return 'USD';
}
