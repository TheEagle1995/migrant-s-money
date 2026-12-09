/**
 * Davlatlar bo'yicha mahalliy ma'lumotnoma: o'sha yurtda odamlar qaysi
 * raqamga qaraydi va uni kim e'lon qiladi.
 *
 * NEGA BU RO'YXAT ALOHIDA: ilovaning ishlashi uchun u SHART EMAS. CBU 74
 * valyutani so'mga nisbatan beradi, shuning uchun ma'lumotnoma kursi hamma
 * yo'nalish uchun chiqadi — bir tomoni O'zbekiston bo'lganlar to'g'ridan,
 * qolgan uchtasi (RU→KG, RU→TJ, KZ→KG) esa UZS orqali ko'paytirib.
 * Bu ro'yxat faqat "mahalliy ko'rinish" qo'shadi: koreyslik Naverdagi 매매기준율 ni
 * ko'rgan bo'ladi, shuning uchun ilovada o'sha raqam ham turishi kerak,
 * aks holda foydalanuvchi ikki xil son ko'rib ishonchini yo'qotadi.
 *
 * `status` HALOL belgilanadi:
 *   WIRED        — adapter yozilgan va javob shakli test bilan qotirilgan
 *   DOCUMENTED   — rasmiy hujjat bor, adapter hali yozilmagan
 *   UNKNOWN      — tekshirilmagan, taxmin qilinmaydi
 *
 * UNKNOWN turgan joyga raqam o'ylab qo'yilmaydi: ilova o'sha davlat uchun
 * faqat CBU kursini ko'rsatadi va shuni aytadi.
 */

import { CountryCode } from '../../domain/corridor';
import { CurrencyCode } from '../../domain/currency';

export type CbStatus = 'WIRED' | 'DOCUMENTED' | 'UNKNOWN';

export interface LocalReference {
  country: CountryCode;
  currency: CurrencyCode;
  /** Kim e'lon qiladi. */
  publisher: string;
  /** O'sha davlatda odamlar odatda qayerda ko'radi. */
  peopleCheck: string;
  status: CbStatus;
  needsApiKey: boolean;
  /** Adapter id — WIRED bo'lsa. */
  sourceId?: string;
  note?: string;
}

/**
 * Faqat WIRED bo'lganlar koddan ishlatiladi. Qolganlari — ish rejasi,
 * va ularning holati ilovada ham ko'rinadi (ichki sahifada).
 */
export const LOCAL_REFERENCES: LocalReference[] = [
  {
    country: 'UZ',
    currency: 'UZS',
    publisher: "O'zbekiston Respublikasi Markaziy banki",
    peopleCheck: 'cbu.uz, bank ilovalari',
    status: 'WIRED',
    needsApiKey: false,
    sourceId: 'cbu',
    note: "74 valyuta, kalitsiz. Barcha yo'nalishlarning asosi.",
  },
  {
    country: 'KR',
    currency: 'KRW',
    publisher: 'Koreya Eksport-Import banki (한국수출입은행)',
    peopleCheck: 'Naver 환율 (매매기준율)',
    status: 'WIRED',
    needsApiKey: true,
    sourceId: 'koreaexim:deal_bas_r',
    note: "Ish kunlari ~11:00 KST, kuniga bir marta. 23 valyuta, UZS yo'q.",
  },
  {
    country: 'RU',
    currency: 'RUB',
    publisher: 'Rossiya Markaziy banki (ЦБ РФ)',
    peopleCheck: 'cbr.ru, Yandex, bank ilovalari',
    status: 'DOCUMENTED',
    needsApiKey: false,
    note: 'cbr.ru XML kundalik kurs e\'lon qiladi; adapter yozilishi kerak.',
  },
  {
    country: 'KZ',
    currency: 'KZT',
    publisher: 'Qozoqiston Milliy banki',
    peopleCheck: 'nationalbank.kz',
    status: 'DOCUMENTED',
    needsApiKey: false,
  },
  {
    country: 'TR',
    currency: 'TRY',
    publisher: 'Turkiya Markaziy banki (TCMB)',
    peopleCheck: 'tcmb.gov.tr',
    status: 'DOCUMENTED',
    needsApiKey: false,
  },
  {
    country: 'KG',
    currency: 'KGS',
    publisher: "Qirg'iziston Milliy banki",
    peopleCheck: 'nbkr.kg',
    status: 'DOCUMENTED',
    needsApiKey: false,
  },
];

export function localReference(country: CountryCode): LocalReference | undefined {
  return LOCAL_REFERENCES.find((r) => r.country === country);
}

export function wiredReferences(): LocalReference[] {
  return LOCAL_REFERENCES.filter((r) => r.status === 'WIRED');
}

/**
 * Ma'lumotnoma kursi bu davlat uchun bormi. CBU barchasini qoplagani uchun
 * javob "ha" — lekin mahalliy ko'rinish bo'lmasa shuni ham aytadi.
 */
export function referenceCoverage(country: CountryCode): {
  hasReference: boolean;
  hasLocalView: boolean;
  via: string;
} {
  const local = localReference(country);
  const hasLocalView = local?.status === 'WIRED';
  return {
    hasReference: true,
    hasLocalView,
    via: hasLocalView ? (local as LocalReference).sourceId ?? 'cbu' : 'cbu',
  };
}
