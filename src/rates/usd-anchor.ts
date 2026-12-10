/**
 * Dollar tayanchi.
 *
 * NEGA KERAK: Koreyadan pul yuboradigan odam won↔so'm kursiga qaramaydi.
 * U "100 dollar qancha won bo'ladi" ni ko'radi va shunga moslab won
 * jo'natadi, chunki uyda dollar olinadi. Ya'ni uning boshidagi o'lchov
 * birligi — dollar, won ham, so'm ham emas.
 *
 * Shuning uchun ilova uchta raqamni birga ko'rsatishi kerak:
 *   1 USD = 1 447.20 KRW      ← odam aslida shunga qaraydi
 *   1 KRW = 8.32 UZS          ← so'm oladigan uchun
 *   100 USD = 144 720 KRW     ← "shuncha jo'nataman" degan summa
 *
 * HAMMASI BIR MANBADAN CHIQADI: CBU hamma valyutani so'mga nisbatan
 * beradi, ya'ni USD→KRW = (USD→UZS) / (KRW→UZS). Qo'shimcha API kerak emas,
 * istalgan davlat uchun ishlaydi.
 */

import { CurrencyCode, minorFactor, toMinor } from '../domain/currency';
import { Dec, decToString, divDec, mulDec, rescale } from '../domain/decimal';
import { ReferenceRate } from './sources/source.port';

export interface UsdAnchor {
  /** Qaysi mahalliy valyutaga nisbatan. */
  localCurrency: CurrencyCode;
  /** 1 USD necha `localCurrency`. */
  perUsd: Dec;
  /** Tayanch summa (odatda 100) va uning mahalliy ekvivalenti. */
  anchorUsd: number;
  anchorLocalMinor: bigint;
  asOf: Date;
  fetchedAt: Date;
  sourceId: string;
  derivedFrom: string[];
}

/**
 * USD→local kursini ikki "X→UZS" kursidan chiqaradi.
 * Oyoqlar bir xil tomonda bo'lishi kerak: ikkisi ham `*→UZS`.
 */
export function usdAnchorFromUzs(
  usdToUzs: ReferenceRate,
  localToUzs: ReferenceRate,
  anchorUsd = 100,
): UsdAnchor | { error: string } {
  if (usdToUzs.base !== 'USD' || usdToUzs.quote !== 'UZS') {
    return { error: `Birinchi oyoq USD→UZS bo'lishi kerak, keldi: ${usdToUzs.base}→${usdToUzs.quote}` };
  }
  if (localToUzs.quote !== 'UZS') {
    return { error: `Ikkinchi oyoq *→UZS bo'lishi kerak, keldi: ${localToUzs.base}→${localToUzs.quote}` };
  }
  if (localToUzs.base === 'USD') {
    return { error: "Mahalliy valyuta USD — tayanch kerak emas" };
  }
  if (usdToUzs.rate.v <= 0n || localToUzs.rate.v <= 0n) {
    return { error: "Kurs musbat emas" };
  }
  if (!Number.isFinite(anchorUsd) || anchorUsd <= 0) {
    return { error: "Tayanch summa musbat bo'lishi kerak" };
  }

  // USD→local = (UZS per USD) / (UZS per local)
  const perUsd = divDec(usdToUzs.rate, localToUzs.rate, 8);

  const local = localToUzs.base;
  const anchorLocalMinor = anchorInMinor(perUsd, anchorUsd, local);

  const asOf = usdToUzs.asOf <= localToUzs.asOf ? usdToUzs.asOf : localToUzs.asOf;
  const fetchedAt =
    usdToUzs.fetchedAt <= localToUzs.fetchedAt ? usdToUzs.fetchedAt : localToUzs.fetchedAt;

  return {
    localCurrency: local,
    perUsd,
    anchorUsd,
    anchorLocalMinor,
    asOf,
    fetchedAt,
    sourceId: `usd-anchor(${usdToUzs.sourceId}÷${localToUzs.sourceId})`,
    derivedFrom: [usdToUzs.sourceId, localToUzs.sourceId],
  };
}

/** To'g'ridan-to'g'ri USD→local kursi bo'lsa (masalan Eximbank'dan). */
export function usdAnchorDirect(usdToLocal: ReferenceRate, anchorUsd = 100): UsdAnchor | { error: string } {
  if (usdToLocal.base !== 'USD') {
    return { error: `USD→* kerak, keldi: ${usdToLocal.base}→${usdToLocal.quote}` };
  }
  if (usdToLocal.quote === 'USD') {
    return { error: "Mahalliy valyuta USD — tayanch kerak emas" };
  }
  if (usdToLocal.rate.v <= 0n) return { error: "Kurs musbat emas" };
  if (!Number.isFinite(anchorUsd) || anchorUsd <= 0) {
    return { error: "Tayanch summa musbat bo'lishi kerak" };
  }

  return {
    localCurrency: usdToLocal.quote,
    perUsd: usdToLocal.rate,
    anchorUsd,
    anchorLocalMinor: anchorInMinor(usdToLocal.rate, anchorUsd, usdToLocal.quote),
    asOf: usdToLocal.asOf,
    fetchedAt: usdToLocal.fetchedAt,
    sourceId: `usd-anchor(${usdToLocal.sourceId})`,
    derivedFrom: [usdToLocal.sourceId],
  };
}

/**
 * `anchorUsd` dollar necha minor birlik mahalliy valyuta.
 * Valyuta kasri hisobga olinadi: KRW kasrsiz, UZS ikki kasrli.
 */
export function anchorInMinor(perUsd: Dec, anchorUsd: number, local: CurrencyCode): bigint {
  const usd: Dec = { v: toMinor(anchorUsd, 'USD'), s: 2 };
  const product = mulDec(usd, perUsd);
  const factor = minorFactor(local);
  const digits = factor.toString().length - 1;
  return rescale(product, digits).v;
}

/**
 * Teskari: foydalanuvchi mahalliy valyutada summa kiritdi — bu necha dollar.
 * "Men 150 000 won jo'nataman, bu qancha dollar?" uchun.
 */
export function minorToUsdMajor(localMinor: bigint, perUsd: Dec, local: CurrencyCode): string {
  if (perUsd.v <= 0n) throw new Error("Kurs musbat emas");
  const factor = minorFactor(local);
  const digits = factor.toString().length - 1;
  const localMajor: Dec = { v: localMinor, s: digits };
  return decToString(divDec(localMajor, perUsd, 2));
}
