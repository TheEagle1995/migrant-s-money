/**
 * Kurs manbalari.
 *
 * ENG MUHIM AJRATISH: ma'lumotnoma kursi (Naver ko'rsatadigan 매매기준율) va
 * kanal kotirovkasi (Hanpass sizga beradigan kurs) — ikki boshqa narsa.
 * Birinchisiga pul JO'NATIB BO'LMAYDI: u bozor o'rtasi, bank o'z ustamasini
 * qo'shadi. Shuning uchun ular bir xil turda emas — `ReferenceRate` va
 * `Quote` alohida. Ma'lumotnoma kursi taqqoslash ro'yxatiga tushib qolsa,
 * foydalanuvchi erisha olmaydigan raqamni eng yaxshi variant deb ko'radi;
 * bu ilova qila oladigan eng zararli xato. Turlar buni imkonsiz qiladi.
 */

import { CurrencyCode } from '../../domain/currency';
import { Dec } from '../../domain/decimal';
import { PayoutMethod } from '../../domain/types';

/**
 * Raqam qayerdan kelgani. Ilovada har bir kurs yonida ko'rsatiladi —
 * "real vaqt" deb taxminni ko'rsatishdan ko'ra manbani aytish halolroq.
 */
export type SourceKind =
  /** Markaziy bank yoki davlat banki, hujjatlashtirilgan API. Eng ishonchli. */
  | 'OFFICIAL_API'
  /** Kanalning o'zi shartnoma bilan bergan API. Kotirovka uchun eng yaxshisi. */
  | 'PARTNER_API'
  /** Kanal o'z ochiq sahifasida e'lon qilgan kurs, biz o'qib olamiz. */
  | 'PUBLIC_PAGE'
  /** Foydalanuvchi tasdiqlagan haqiqiy o'tkazmadan chiqqan kurs. */
  | 'OBSERVED'
  /** Qo'lda o'lchab kiritilgan. */
  | 'MANUAL';

/** Ishonch tartibi — bir xil kanal uchun ikki raqam bo'lsa qaysi biri yutadi. */
export const SOURCE_TRUST: Record<SourceKind, number> = {
  PARTNER_API: 5,
  OBSERVED: 4,
  OFFICIAL_API: 3,
  PUBLIC_PAGE: 2,
  MANUAL: 1,
};

export const SOURCE_LABEL_UZ: Record<SourceKind, string> = {
  OFFICIAL_API: 'Rasmiy bank kursi',
  PARTNER_API: 'Kanaldan bevosita',
  PUBLIC_PAGE: "Kanalning ochiq sahifasidan",
  OBSERVED: "Haqiqiy o'tkazmalardan",
  MANUAL: "Qo'lda o'lchangan",
};

/**
 * Bozor o'rtasi kursi: 1 birlik `base` necha `quote` turadi.
 * Nominal bilan — ba'zi manbalar "100 JPY = X" shaklida beradi.
 */
export interface ReferenceRate {
  base: CurrencyCode;
  quote: CurrencyCode;
  /** 1 `base` uchun `quote` miqdori (nominal allaqachon bo'lingan). */
  rate: Dec;
  /** Manba e'lon qilgan sana/vaqt — biz o'qigan vaqt emas. */
  asOf: Date;
  fetchedAt: Date;
  sourceId: string;
  sourceKind: SourceKind;
  /** USD orqali chiqarilgan bo'lsa, qaysi ikki kursdan. */
  derivedFrom?: string[];
}

/** Kanal kotirovkasi — jo'natib bo'ladigan haqiqiy taklif. */
export interface ProviderQuote {
  providerSlug: string;
  corridorId: string;
  sendCurrency: CurrencyCode;
  recvCurrency: CurrencyCode;
  /** Qaysi summa uchun — kurs summaga qarab o'zgaradi. */
  sendMinor: bigint;
  feeMinor: bigint;
  recvMinor: bigint;
  payoutMethod: PayoutMethod | null;
  recvBank: string | null;
  etaMinutes: number | null;
  isPromotional: boolean;
  asOf: Date;
  fetchedAt: Date;
  sourceId: string;
  sourceKind: SourceKind;
}

export type FetchOutcome<T> =
  | { ok: true; data: T; raw?: string }
  | { ok: false; status: FetchFailure; message: string; retryable: boolean };

export type FetchFailure =
  | 'NETWORK'
  | 'AUTH'
  | 'RATE_LIMITED'
  | 'PARSE_ERROR'
  | 'NOT_SUPPORTED'
  | 'EMPTY'
  | 'BLOCKED';

/**
 * Manbaning o'zi. Diqqat: `parse` tarmoqqa chiqmaydi — xom javobni oladi.
 * Shuning uchun har bir manba yozib olingan haqiqiy javob (fixture) bilan
 * test qilinadi, tarmoq bo'lmasa ham.
 */
export interface ReferenceRateSource {
  readonly id: string;
  readonly kind: SourceKind;
  /** Nimani bera oladi — kollektor shunga qarab so'raydi. */
  supports(base: CurrencyCode, quote: CurrencyCode): boolean;
  /** Kalit kerak bo'lsa va yo'q bo'lsa — kollektor bu manbani o'tkazib yuboradi. */
  readonly needsApiKey: boolean;
  /** Manba qancha tez-tez yangilanadi (daqiqa). Yangilik chegarasi shundan. */
  readonly refreshMinutes: number;
  buildRequest(base: CurrencyCode, quote: CurrencyCode, when?: Date): HttpRequest;
  parse(body: string, base: CurrencyCode, quote: CurrencyCode, now: Date): FetchOutcome<ReferenceRate>;
}

export interface ProviderQuoteSource {
  readonly id: string;
  readonly kind: SourceKind;
  readonly providerSlug: string;
  readonly needsApiKey: boolean;
  readonly refreshMinutes: number;
  supportsCorridor(corridorId: string): boolean;
  buildRequest(corridorId: string, sendMinor: bigint): HttpRequest;
  parse(body: string, corridorId: string, sendMinor: bigint, now: Date): FetchOutcome<ProviderQuote>;
}

export interface HttpRequest {
  url: string;
  method: 'GET' | 'POST';
  headers?: Record<string, string>;
  body?: string;
  timeoutMs: number;
}

/** Yangilikni tekshirish — `refreshMinutes`dan ikki barobar o'tgani eski. */
export function isStale(r: { fetchedAt: Date }, refreshMinutes: number, now: Date): boolean {
  const ageMin = (now.getTime() - r.fetchedAt.getTime()) / 60000;
  return ageMin > refreshMinutes * 2;
}

export function ageMinutes(r: { fetchedAt: Date }, now: Date): number {
  return Math.max(0, Math.floor((now.getTime() - r.fetchedAt.getTime()) / 60000));
}
