/**
 * Ma'lumotnoma kursini topuvchi — HAMMA yo'nalish uchun bitta mantiq.
 *
 * Har bir davlat uchun alohida adapter yozish KERAK EMAS. Sabab: O'zbekiston
 * Markaziy banki 74 valyutani so'mga nisbatan e'lon qiladi, ilovadagi barcha
 * yo'nalishlarning esa bir tomoni O'zbekiston. Ya'ni CBU bitta o'zi
 * KR→UZ, RU→UZ, KZ→UZ, TR→UZ va teskarilarini qoplaydi.
 *
 * Qolgan manbalar (Koreya Eximbank kabi) qo'shimcha: ular o'sha davlatdagi
 * odamlar ko'nikkan raqamni beradi (Naver 매매기준율). Ikkisi bir xil emas —
 * CBU O'zbekiston rasmiy kursi, Eximbank koreys bank kursi. Shuning uchun
 * ikkisi ham saqlanadi va qaysi biri ko'rsatilgani belgilanadi.
 *
 * Qidiruv tartibi:
 *   1) to'g'ridan-to'g'ri qo'llaydigan manba
 *   2) USD orqali ko'paytma (ikki manba kerak)
 * Topilmasa — jim nol qaytarmaydi, sababini aytadi.
 */

import { CurrencyCode } from '../../domain/currency';
import { crossRate, invertRate } from './cross';
import {
  FetchFailure,
  HttpRequest,
  ReferenceRate,
  ReferenceRateSource,
} from './source.port';

export type Fetcher = (req: HttpRequest) => Promise<{ status: number; body: string }>;

export interface ResolveAttempt {
  sourceId: string;
  ok: boolean;
  status?: FetchFailure;
  message?: string;
}

export interface ResolveResult {
  rate: ReferenceRate | null;
  /** Qaysi yo'l bilan topilgani — ilovada ko'rsatish uchun. */
  path: 'DIRECT' | 'INVERTED' | 'PIVOT' | 'NONE';
  attempts: ResolveAttempt[];
  /** Topilmasa nega topilmagani. */
  reason?: string;
}

/**
 * O'tish valyutalari, tartib bilan sinaladi.
 *
 * USD — klassik tayanch. UZS esa ataylab ikkinchi: CBU hamma valyutani
 * so'mga nisbatan beradi, shuning uchun UZ qatnashmagan yo'nalishlar ham
 * (RU→KG, RU→TJ, KZ→KG) bitta manbadan chiqadi. USD orqali bu uchtasi
 * chiqmaydi, chunki CBU USD→KGS bermaydi.
 */
export const DEFAULT_PIVOTS: CurrencyCode[] = ['USD', 'UZS'];

export class ReferenceRateResolver {
  private readonly pivots: CurrencyCode[];

  constructor(
    private readonly sources: ReferenceRateSource[],
    private readonly fetcher: Fetcher,
    pivots: CurrencyCode[] = DEFAULT_PIVOTS,
  ) {
    this.pivots = pivots;
  }

  async resolve(base: CurrencyCode, quote: CurrencyCode, now: Date): Promise<ResolveResult> {
    const attempts: ResolveAttempt[] = [];

    if (base === quote) {
      return { rate: null, path: 'NONE', attempts, reason: 'Bir xil valyuta' };
    }

    // 1) To'g'ridan-to'g'ri
    for (const s of this.sources.filter((s) => s.supports(base, quote))) {
      const got = await this.tryOne(s, base, quote, now, attempts);
      if (got) return { rate: got, path: 'DIRECT', attempts };
    }

    // 2) Teskari yo'nalishni so'rab, burab olish
    for (const s of this.sources.filter((s) => s.supports(quote, base))) {
      const got = await this.tryOne(s, quote, base, now, attempts);
      if (got) {
        const inv = invertRate(got);
        if (!('error' in inv)) return { rate: inv, path: 'INVERTED', attempts };
      }
    }

    // 3) O'tish valyutalari orqali — har birini navbat bilan sinaydi.
    const pivotNotes: string[] = [];
    for (const pivot of this.pivots) {
      if (base === pivot || quote === pivot) continue;

      // Oyoqlarni o'tish valyutasisiz izlaymiz, aks holda cheksiz aylanadi.
      const legResolver = new ReferenceRateResolver(this.sources, this.fetcher, []);

      const left = await legResolver.resolve(base, pivot, now);
      attempts.push(...left.attempts);
      if (!left.rate) {
        pivotNotes.push(`${base}→${pivot}: ${left.reason ?? 'topilmadi'}`);
        continue;
      }

      const right = await legResolver.resolve(pivot, quote, now);
      attempts.push(...right.attempts);
      if (!right.rate) {
        pivotNotes.push(`${pivot}→${quote}: ${right.reason ?? 'topilmadi'}`);
        continue;
      }

      const crossed = crossRate(left.rate, right.rate, now);
      if (!('error' in crossed)) {
        return { rate: crossed.rate, path: 'PIVOT', attempts };
      }
      pivotNotes.push(`${pivot}: ${crossed.error}`);
    }

    return {
      rate: null,
      path: 'NONE',
      attempts,
      reason:
        pivotNotes.length > 0
          ? `${base}→${quote} topilmadi. ${pivotNotes.join('; ')}`
          : `${base}→${quote} uchun manba yo'q`,
    };
  }

  private async tryOne(
    s: ReferenceRateSource,
    base: CurrencyCode,
    quote: CurrencyCode,
    now: Date,
    attempts: ResolveAttempt[],
  ): Promise<ReferenceRate | null> {
    let res: { status: number; body: string };
    try {
      res = await this.fetcher(s.buildRequest(base, quote, now));
    } catch (e) {
      attempts.push({
        sourceId: s.id,
        ok: false,
        status: 'NETWORK',
        message: e instanceof Error ? e.message : String(e),
      });
      return null;
    }

    if (res.status === 401 || res.status === 403) {
      attempts.push({ sourceId: s.id, ok: false, status: 'AUTH', message: `HTTP ${res.status}` });
      return null;
    }
    if (res.status === 429) {
      attempts.push({ sourceId: s.id, ok: false, status: 'RATE_LIMITED', message: 'HTTP 429' });
      return null;
    }
    if (res.status < 200 || res.status >= 300) {
      attempts.push({ sourceId: s.id, ok: false, status: 'NETWORK', message: `HTTP ${res.status}` });
      return null;
    }

    const parsed = s.parse(res.body, base, quote, now);
    if (!parsed.ok) {
      attempts.push({
        sourceId: s.id,
        ok: false,
        status: parsed.status,
        message: parsed.message,
      });
      return null;
    }

    attempts.push({ sourceId: s.id, ok: true });
    return parsed.data;
  }
}
