/**
 * Kurs arifmetikasi uchun fiksirlangan nuqtali o'nlik son.
 *
 * NEGA KERAK: KRW→UZS kursini USD orqali chiqarish ikki ko'paytirish va bitta
 * bo'lish degani. `number` bilan qilinsa 1 UZS'gacha xato chiqadi, million
 * so'mda esa bu sezilarli. `effectiveRate` satr qaytaradi, lekin uni qaytib
 * o'qib ko'paytirish kerak bo'ladi — shuning uchun satr emas, aniq tur.
 *
 * Qiymat = v / 10^s. Hamma amal bigint ustida, float hech qayerda yo'q.
 */

export interface Dec {
  readonly v: bigint;
  readonly s: number;
}

const POW10: bigint[] = [];
function pow10(n: number): bigint {
  if (n < 0) throw new Error(`Manfiy kasr: ${n}`);
  for (let i = POW10.length; i <= n; i++) {
    POW10[i] = i === 0 ? 1n : POW10[i - 1] * 10n;
  }
  return POW10[n];
}

export function dec(v: bigint, s: number): Dec {
  if (!Number.isInteger(s) || s < 0) throw new Error(`Yaroqsiz kasr: ${s}`);
  return { v, s };
}

/**
 * Manbalardan kelgan satrni o'qiydi. Faqat `-?raqamlar[.raqamlar]` shakli;
 * API bergan "1,234.56" kabi ming ajratgichi bo'lsa chaqiruvchi tozalashi
 * kerak, chunki vergul qaysi roldaligi valyutaga qarab o'zgaradi va bu
 * yerda taxmin qilish xato manbai bo'ladi.
 */
export function parseDec(raw: string | number | null | undefined): Dec | null {
  if (raw === null || raw === undefined) return null;
  const t = String(raw).trim();
  if (!/^-?\d+(\.\d+)?$/.test(t)) return null;

  const neg = t.startsWith('-');
  const body = neg ? t.slice(1) : t;
  const [intPart, fracPart = ''] = body.split('.');
  const digits = intPart + fracPart;
  if (digits.length === 0) return null;

  const v = BigInt(digits);
  return { v: neg ? -v : v, s: fracPart.length };
}

export function parseDecOrThrow(raw: string | number | null | undefined, what: string): Dec {
  const d = parseDec(raw);
  if (d === null) throw new Error(`${what}: son o'qilmadi (${String(raw)})`);
  return d;
}

/** Ikkalasini bir xil kasrga keltiradi — faqat oshirish, ya'ni yo'qotishsiz. */
function align(a: Dec, b: Dec): [bigint, bigint, number] {
  const s = Math.max(a.s, b.s);
  return [a.v * pow10(s - a.s), b.v * pow10(s - b.s), s];
}

export const addDec = (a: Dec, b: Dec): Dec => {
  const [x, y, s] = align(a, b);
  return { v: x + y, s };
};

export const subDec = (a: Dec, b: Dec): Dec => {
  const [x, y, s] = align(a, b);
  return { v: x - y, s };
};

/** Aniq ko'paytirish — kasrlar qo'shiladi, hech narsa yo'qolmaydi. */
export const mulDec = (a: Dec, b: Dec): Dec => ({ v: a.v * b.v, s: a.s + b.s });

/**
 * Bo'lish — natija kasri berilishi SHART, chunki aniq bo'lmasligi mumkin.
 * Yarimdan yuqorisi uzoqlashtirib yumalatiladi (half away from zero), ya'ni
 * 0.5 → 1 va -0.5 → -1. Bankir yumalatishi emas: kurs ko'rsatishda
 * foydalanuvchi uchun tushunarliroq va teng taqsimlanadi.
 */
export function divDec(a: Dec, b: Dec, scale: number): Dec {
  if (b.v === 0n) throw new Error("Nolga bo'lish");
  if (!Number.isInteger(scale) || scale < 0) throw new Error(`Yaroqsiz kasr: ${scale}`);

  // a/b ni scale kasr bilan: (a.v * 10^(scale + b.s - a.s)) / b.v
  const shift = scale + b.s - a.s;
  let num = a.v;
  let den = b.v;
  if (shift >= 0) num *= pow10(shift);
  else den *= pow10(-shift);

  const neg = (num < 0n) !== (den < 0n);
  const an = num < 0n ? -num : num;
  const ad = den < 0n ? -den : den;

  const q = an / ad;
  const r = an % ad;
  const rounded = r * 2n >= ad ? q + 1n : q;
  return { v: neg ? -rounded : rounded, s: scale };
}

export function rescale(d: Dec, scale: number): Dec {
  if (scale === d.s) return d;
  if (scale > d.s) return { v: d.v * pow10(scale - d.s), s: scale };
  return divDec(d, { v: 1n, s: 0 }, scale);
}

export function decToString(d: Dec): string {
  const neg = d.v < 0n;
  const abs = (neg ? -d.v : d.v).toString().padStart(d.s + 1, '0');
  const body =
    d.s === 0 ? abs : `${abs.slice(0, abs.length - d.s)}.${abs.slice(abs.length - d.s)}`;
  return neg ? `-${body}` : body;
}

/** Faqat ko'rsatish va solishtirish chegaralari uchun. Pul hisobida ishlatilmaydi. */
export const decToNumber = (d: Dec): number => Number(decToString(d));

export function cmpDec(a: Dec, b: Dec): number {
  const [x, y] = align(a, b);
  return x < y ? -1 : x > y ? 1 : 0;
}

export const isPositiveDec = (d: Dec): boolean => d.v > 0n;
