/**
 * O'zbekiston Respublikasi Markaziy banki — rasmiy kurslar, JSON.
 *
 * Kalit kerak emas, hujjatlashtirilgan, 74 valyuta, 2015 yildan arxiv:
 *   https://cbu.uz/uz/arkhiv-kursov-valyut/json/            — joriy
 *   https://cbu.uz/uz/arkhiv-kursov-valyut/json/USD/        — bitta valyuta
 *   https://cbu.uz/uz/arkhiv-kursov-valyut/json/all/2026-12-10/  — sana bo'yicha
 *
 * Kurs UZS'da, `Nominal` birlik uchun. KRW bor, lekin nominali 100 bo'lishi
 * mumkin — shuning uchun nominal doim hisobga olinadi.
 *
 * CHEKLOV: kuniga bir marta e'lon qiladi. Bu RASMIY kurs — bozorda naqd
 * dollar boshqa narxda yuradi va o'tkazma kanallari ham o'z kursini qo'yadi.
 * Ya'ni bu ham "real vaqt" emas, lekin barcha hisob uchun mustahkam asos.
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

/** Maydon nomlari CBU hujjatidan (XML teglari bilan bir xil). */
interface CbuRow {
  id?: number;
  Code?: string;
  Ccy?: string;
  CcyNm_UZ?: string;
  CcyNm_EN?: string;
  CcyNm_RU?: string;
  Nominal?: string;
  Rate?: string;
  Diff?: string;
  Date?: string;
}

export class CbuSource implements ReferenceRateSource {
  readonly id = 'cbu';
  readonly kind: SourceKind = 'OFFICIAL_API';
  readonly needsApiKey = false;
  /** Kuniga bir marta; 6 soat yetarli. */
  readonly refreshMinutes = 360;

  constructor(private readonly lang: 'uz' | 'ru' | 'en' = 'uz') {}

  /** Bir tomoni UZS bo'lishi shart. */
  supports(base: CurrencyCode, quote: CurrencyCode): boolean {
    if (base === quote) return false;
    return base === 'UZS' || quote === 'UZS';
  }

  buildRequest(base: CurrencyCode, quote: CurrencyCode): HttpRequest {
    const other = base === 'UZS' ? quote : base;
    return {
      url: `https://cbu.uz/${this.lang}/arkhiv-kursov-valyut/json/${other}/`,
      method: 'GET',
      timeoutMs: 10_000,
    };
  }

  parse(
    body: string,
    base: CurrencyCode,
    quote: CurrencyCode,
    now: Date,
  ): FetchOutcome<ReferenceRate> {
    let rows: CbuRow[];
    try {
      const parsed: unknown = JSON.parse(body);
      if (!Array.isArray(parsed)) {
        return { ok: false, status: 'PARSE_ERROR', message: 'Javob massiv emas', retryable: false };
      }
      rows = parsed as CbuRow[];
    } catch {
      return { ok: false, status: 'PARSE_ERROR', message: "JSON o'qilmadi", retryable: false };
    }

    if (rows.length === 0) {
      return { ok: false, status: 'EMPTY', message: "Javob bo'sh", retryable: true };
    }

    const other = base === 'UZS' ? quote : base;
    const inverted = base === 'UZS';

    const row = rows.find((r) => r.Ccy?.trim().toUpperCase() === other);
    if (!row) {
      return {
        ok: false,
        status: 'NOT_SUPPORTED',
        message: `${other} CBU javobida yo'q`,
        retryable: false,
      };
    }

    const rateRaw = parseDec(row.Rate?.trim());
    if (rateRaw === null || rateRaw.v <= 0n) {
      return {
        ok: false,
        status: 'PARSE_ERROR',
        message: `Rate o'qilmadi yoki musbat emas: ${String(row.Rate)}`,
        retryable: false,
      };
    }

    const nominal = parseNominal(row.Nominal);
    if (nominal === null) {
      return {
        ok: false,
        status: 'PARSE_ERROR',
        message: `Nominal o'qilmadi: ${String(row.Nominal)}`,
        retryable: false,
      };
    }

    // rateRaw = `nominal` birlik `other` uchun UZS → 1 birlikka keltiramiz.
    const uzsPerOther = divDec(rateRaw, { v: nominal, s: 0 }, 8);
    const rate: Dec = inverted ? divDec({ v: 1n, s: 0 }, uzsPerOther, 12) : uzsPerOther;

    return {
      ok: true,
      data: {
        base,
        quote,
        rate,
        asOf: parseCbuDate(row.Date) ?? now,
        fetchedAt: now,
        sourceId: this.id,
        sourceKind: this.kind,
      },
    };
  }
}

/** Nominal bo'sh bo'lsa 1 deb olamiz — CBU ba'zan tashlab ketadi. */
export function parseNominal(raw: string | undefined): bigint | null {
  if (raw === undefined || raw === null) return 1n;
  const t = String(raw).trim().replace(/\s/g, '');
  if (t === '') return 1n;
  if (!/^\d+$/.test(t)) return null;
  const n = BigInt(t);
  return n > 0n ? n : null;
}

/**
 * CBU sanani "DD.MM.YYYY" shaklida beradi. Toshkent vaqti UTC+5;
 * kurs kun boshida amal qiladi, shuning uchun 00:00 +05:00.
 */
export function parseCbuDate(raw: string | undefined): Date | null {
  if (!raw) return null;
  const m = /^(\d{2})\.(\d{2})\.(\d{4})$/.exec(raw.trim());
  if (!m) return null;
  const [, dd, mm, yyyy] = m;
  const t = Date.parse(`${yyyy}-${mm}-${dd}T00:00:00+05:00`);
  return Number.isNaN(t) ? null : new Date(t);
}

/** Javobdagi barcha valyuta kodlari — qaysi biri qo'llanishini bilish uchun. */
export function listCbuCurrencies(body: string): CurrencyCode[] {
  try {
    const rows: unknown = JSON.parse(body);
    if (!Array.isArray(rows)) return [];
    return (rows as CbuRow[])
      .map((r) => r.Ccy?.trim().toUpperCase())
      .filter((c): c is string => typeof c === 'string')
      .filter(isCurrencyCode);
  } catch {
    return [];
  }
}
