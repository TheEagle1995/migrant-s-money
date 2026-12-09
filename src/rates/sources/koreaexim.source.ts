/**
 * Koreya Eksport-Import banki (한국수출입은행) ochiq API.
 *
 * Naver ko'rsatadigan raqamning manbasi — 매매기준율 (deal_bas_r). O'sha
 * sahifadagi "송금 보내실 때" esa tts: bank sizdan pul o'tkazma uchun oladigan
 * kurs. Ikkalasini ham olamiz, chunki foydalanuvchi Naverda birinchisini
 * ko'radi, lekin bankdan jo'natganda ikkinchisini to'laydi.
 *
 * Kalit: bepul, koreaexim.go.kr yoki data.go.kr orqali olinadi.
 * Domen 2025.06.25 da www.koreaexim.go.kr → oapi.koreaexim.go.kr ga ko'chdi,
 * eskisi 2026.04.30 da to'xtadi — shuning uchun faqat yangisi yozilgan.
 *
 * MUHIM CHEKLOV: kuniga bir marta, ish kunlari ~11:00 KST da yangilanadi.
 * Ish kunidan tashqari yoki 11:00 dan oldin so'ralsa BO'SH massiv keladi.
 * Bu xato emas — kollektor oldingi ish kunini so'rashi kerak.
 * Ya'ni bu kurs "real vaqt" emas va ilovada shunday ko'rsatiladi.
 *
 * UZS BU API'DA YO'Q. 23 ta asosiy valyuta bor. KRW→UZS uchun USD orqali
 * ko'paytirish kerak — `cross.ts` shuni qiladi.
 */

import { CurrencyCode, isCurrencyCode } from '../../domain/currency';
import { Dec, divDec, parseDec } from '../../domain/decimal';
import {
  FetchOutcome,
  HttpRequest,
  ReferenceRate,
  ReferenceRateSource,
  SourceKind,
} from './source.port';

/** API javobidagi bitta yozuv. Maydon nomlari API hujjatidan. */
interface EximRow {
  result?: number;
  cur_unit?: string;
  cur_nm?: string;
  /** 송금 받으실 때 */
  ttb?: string;
  /** 송금 보내실 때 */
  tts?: string;
  /** 매매기준율 — Naver ko'rsatadigani */
  deal_bas_r?: string;
  kftc_deal_bas_r?: string;
}

/** result kodlari — API hujjatidan. */
const RESULT_MESSAGE: Record<number, { message: string; retryable: boolean }> = {
  1: { message: 'OK', retryable: false },
  2: { message: "DATA kodi xato", retryable: false },
  3: { message: "Autentifikatsiya kodi xato yoki ro'yxatdan o'tmagan", retryable: false },
  4: { message: "Kunlik so'rov chegarasi tugadi", retryable: true },
};

/**
 * API "JPY(100)" kabi nominal bilan beradi — 100 yen uchun kurs.
 * Qaytaradi: [valyuta kodi, nominal].
 */
export function parseCurUnit(raw: string): [string, bigint] | null {
  const t = raw.trim();
  const m = /^([A-Z]{3})(?:\((\d+)\))?$/.exec(t);
  if (!m) return null;
  const nominal = m[2] ? BigInt(m[2]) : 1n;
  if (nominal <= 0n) return null;
  return [m[1], nominal];
}

/**
 * API sonlarida ming ajratgich sifatida vergul bor: "1,234.56".
 * Bu yerda vergulni olib tashlash xavfsiz, chunki Eximbank doim
 * ingliz konventsiyasida beradi (nuqta — kasr).
 */
export function cleanEximNumber(raw: string | undefined): string | null {
  if (!raw) return null;
  const t = raw.trim().replace(/,/g, '');
  return t.length > 0 ? t : null;
}

export type EximRateField = 'deal_bas_r' | 'tts' | 'ttb';

export class KoreaEximSource implements ReferenceRateSource {
  readonly kind: SourceKind = 'OFFICIAL_API';
  readonly needsApiKey = true;
  /** Kuniga bir marta yangilanadi; 6 soat — ortiqcha so'rovsiz kifoya. */
  readonly refreshMinutes = 360;

  constructor(
    private readonly apiKey: string,
    /** Qaysi ustun kerak: ma'lumotnoma uchun deal_bas_r, bank jo'natmasi uchun tts. */
    private readonly field: EximRateField = 'deal_bas_r',
  ) {}

  get id(): string {
    return `koreaexim:${this.field}`;
  }

  /** KRW bir tomonda bo'lishi shart va ikkinchisi API ro'yxatida bo'lishi kerak. */
  supports(base: CurrencyCode, quote: CurrencyCode): boolean {
    if (base === quote) return false;
    const other = base === 'KRW' ? quote : quote === 'KRW' ? base : null;
    return other !== null && EXIM_CURRENCIES.has(other);
  }

  buildRequest(_base: CurrencyCode, _quote: CurrencyCode, when: Date = new Date()): HttpRequest {
    const d = kstDateString(when);
    const url =
      `https://oapi.koreaexim.go.kr/site/program/financial/exchangeJSON` +
      `?authkey=${encodeURIComponent(this.apiKey)}&searchdate=${d}&data=AP01`;
    return { url, method: 'GET', timeoutMs: 10_000 };
  }

  parse(
    body: string,
    base: CurrencyCode,
    quote: CurrencyCode,
    now: Date,
  ): FetchOutcome<ReferenceRate> {
    let rows: EximRow[];
    try {
      const parsed: unknown = JSON.parse(body);
      if (!Array.isArray(parsed)) {
        return { ok: false, status: 'PARSE_ERROR', message: 'Javob massiv emas', retryable: false };
      }
      rows = parsed as EximRow[];
    } catch {
      return { ok: false, status: 'PARSE_ERROR', message: "JSON o'qilmadi", retryable: false };
    }

    // Bo'sh massiv — ish kuni emas yoki 11:00 dan oldin. Xato emas.
    if (rows.length === 0) {
      return {
        ok: false,
        status: 'EMPTY',
        message: "Kurs hali e'lon qilinmagan (ish kuni emas yoki 11:00 KST dan oldin)",
        retryable: true,
      };
    }

    const bad = rows.find((r) => typeof r.result === 'number' && r.result !== 1);
    if (bad) {
      const info = RESULT_MESSAGE[bad.result as number] ?? {
        message: `Noma'lum result=${bad.result}`,
        retryable: false,
      };
      const status = bad.result === 3 ? 'AUTH' : bad.result === 4 ? 'RATE_LIMITED' : 'PARSE_ERROR';
      return { ok: false, status, message: info.message, retryable: info.retryable };
    }

    const other = base === 'KRW' ? quote : base;
    const inverted = base === 'KRW';

    const row = rows.find((r) => {
      const u = r.cur_unit ? parseCurUnit(r.cur_unit) : null;
      return u !== null && u[0] === other;
    });
    if (!row || !row.cur_unit) {
      return {
        ok: false,
        status: 'NOT_SUPPORTED',
        message: `${other} API javobida yo'q`,
        retryable: false,
      };
    }

    const unit = parseCurUnit(row.cur_unit);
    if (!unit) {
      return { ok: false, status: 'PARSE_ERROR', message: `cur_unit o'qilmadi: ${row.cur_unit}`, retryable: false };
    }
    const [, nominal] = unit;

    const perNominal = parseDec(cleanEximNumber(row[this.field]));
    if (perNominal === null || perNominal.v <= 0n) {
      return {
        ok: false,
        status: 'PARSE_ERROR',
        message: `${this.field} o'qilmadi yoki musbat emas`,
        retryable: false,
      };
    }

    // perNominal = `nominal` birlik `other` uchun KRW. 1 birlikka keltiramiz.
    const krwPerOther = divDec(perNominal, { v: nominal, s: 0 }, 8);

    // Natijani so'ralgan yo'nalishga burab beramiz.
    const rate: Dec = inverted ? divDec({ v: 1n, s: 0 }, krwPerOther, 10) : krwPerOther;

    const asOf = kstPublishTime(body, now);
    return {
      ok: true,
      data: {
        base,
        quote,
        rate,
        asOf,
        fetchedAt: now,
        sourceId: this.id,
        sourceKind: this.kind,
      },
    };
  }
}

/**
 * Eximbank beradigan valyutalar. UZS YO'Q — shuning uchun KRW→UZS
 * to'g'ridan-to'g'ri olinmaydi va USD orqali o'tiladi.
 */
export const EXIM_CURRENCIES = new Set<string>([
  'USD', 'EUR', 'JPY', 'CNH', 'GBP', 'CAD', 'CHF', 'HKD', 'SEK', 'AUD',
  'NZD', 'SGD', 'THB', 'BHD', 'AED', 'SAR', 'KWD', 'DKK', 'NOK', 'MYR',
  'IDR', 'BND', 'RUB',
]);

/** Ish kuni yoki yo'qligini bilmaydi — faqat KST sanasini yasaydi. */
export function kstDateString(when: Date): string {
  const kst = new Date(when.getTime() + 9 * 3600_000);
  const y = kst.getUTCFullYear();
  const m = String(kst.getUTCMonth() + 1).padStart(2, '0');
  const d = String(kst.getUTCDate()).padStart(2, '0');
  return `${y}${m}${d}`;
}

/**
 * API e'lon vaqtini bermaydi, faqat so'ralgan sanani. Shuning uchun
 * o'qilgan vaqtni qaytaramiz — soxta aniqlik yasamaymiz.
 */
function kstPublishTime(_body: string, now: Date): Date {
  return now;
}

/** Oldingi kunni so'rash uchun — dam olish kunlarida orqaga qaytish. */
export function previousDay(when: Date): Date {
  return new Date(when.getTime() - 24 * 3600_000);
}

/** Massivdan valyuta kodlarini chiqaradi — qaysi valyutalar borligini bilish uchun. */
export function listEximCurrencies(body: string): string[] {
  try {
    const rows: unknown = JSON.parse(body);
    if (!Array.isArray(rows)) return [];
    return (rows as EximRow[])
      .map((r) => (r.cur_unit ? parseCurUnit(r.cur_unit) : null))
      .filter((u): u is [string, bigint] => u !== null)
      .map((u) => u[0])
      .filter(isCurrencyCode);
  } catch {
    return [];
  }
}
