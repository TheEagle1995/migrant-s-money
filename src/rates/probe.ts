/**
 * Kurs manbalarini JONLI tekshirish.
 *
 * NEGA ALOHIDA VOSITA: bu loyiha qurilgan muhitda tarmoq yopiq — cbu.uz ham,
 * koreaexim.go.kr ham chiqmaydi. Ya'ni adapterlar yozib olingan javob shakli
 * bilan test qilingan, lekin HAQIQIY javob bilan hech kim tekshirmagan.
 * Shuni siz o'z mashinangizda bir buyruq bilan qilasiz:
 *
 *   npx ts-node src/rates/probe.ts
 *   KOREAEXIM_API_KEY=xxxx npx ts-node src/rates/probe.ts
 *
 * Har bir yo'nalish uchun qaysi manbadan, qaysi yo'l bilan, qanday kurs
 * chiqqanini jadval qilib bosadi. Xato bo'lsa sababini ko'rsatadi.
 * Chiqish kodi: hamma yo'nalish topilsa 0, aks holda 1.
 */

import { CurrencyCode } from '../domain/currency';
import { decToString } from '../domain/decimal';
import { COUNTRIES, Corridor, corridorLabel, liveCorridors } from '../domain/corridor';
import { CbuSource } from './sources/cbu.source';
import { KoreaEximSource } from './sources/koreaexim.source';
import { Fetcher, ReferenceRateResolver } from './sources/resolver';
import { ageMinutes, ReferenceRateSource, SOURCE_LABEL_UZ } from './sources/source.port';
import { LOCAL_REFERENCES } from './sources/central-banks';

/** Node'ning o'z fetch'i — Node 18+ da bor. */
const httpFetcher: Fetcher = async (req) => {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), req.timeoutMs);
  try {
    const res = await fetch(req.url, {
      method: req.method,
      headers: { 'User-Agent': 'chiroq-rate-probe/1.0', ...(req.headers ?? {}) },
      body: req.body,
      signal: ctrl.signal,
    });
    return { status: res.status, body: await res.text() };
  } finally {
    clearTimeout(timer);
  }
};

function buildSources(): { sources: ReferenceRateSource[]; skipped: string[] } {
  const sources: ReferenceRateSource[] = [new CbuSource()];
  const skipped: string[] = [];

  const eximKey = process.env.KOREAEXIM_API_KEY;
  if (eximKey && eximKey.trim().length > 0) {
    sources.push(new KoreaEximSource(eximKey, 'deal_bas_r'));
    sources.push(new KoreaEximSource(eximKey, 'tts'));
  } else {
    skipped.push(
      "koreaexim — KOREAEXIM_API_KEY yo'q. Bepul kalit: koreaexim.go.kr yoki data.go.kr. " +
        "Kalitsiz ham ishlaydi, lekin Naver ko'rsatadigan koreys kursi bo'lmaydi.",
    );
  }
  return { sources, skipped };
}

function pad(s: string, n: number): string {
  // Kirill va lotin bir xil kenglikda emas, lekin terminal uchun yetarli
  return s.length >= n ? s.slice(0, n) : s + ' '.repeat(n - s.length);
}

async function main(): Promise<void> {
  const now = new Date();
  const { sources, skipped } = buildSources();
  const resolver = new ReferenceRateResolver(sources, httpFetcher);

  console.log(`\nChiroq — kurs manbalari tekshiruvi`);
  console.log(`Vaqt: ${now.toISOString()}`);
  console.log(`Manbalar: ${sources.map((s) => s.id).join(', ')}`);
  for (const s of skipped) console.log(`O'tkazib yuborildi: ${s}`);

  // 1) Mahalliy ma'lumotnoma holati
  console.log(`\n--- Mahalliy ko'rinish holati ---`);
  for (const r of LOCAL_REFERENCES) {
    const mark = r.status === 'WIRED' ? 'ishlaydi ' : r.status === 'DOCUMENTED' ? 'rejada  ' : 'noma0lum';
    console.log(`  ${pad(r.country, 3)} ${mark} ${pad(r.publisher, 42)} ${r.peopleCheck}`);
  }

  // 2) Har bir jonli yo'nalish
  console.log(`\n--- Yo'nalishlar ---`);
  console.log(
    `  ${pad('YO\'NALISH', 10)} ${pad('KURS', 18)} ${pad('YO\'L', 8)} ${pad('MANBA', 34)} YOSH`,
  );

  const corridors = liveCorridors();
  const failures: Array<{ c: Corridor; reason: string }> = [];
  let okCount = 0;

  for (const c of corridors) {
    const send = COUNTRIES[c.send].currency as CurrencyCode;
    const recv = COUNTRIES[c.recv].currency as CurrencyCode;
    const r = await resolver.resolve(send, recv, new Date());

    if (r.rate) {
      okCount++;
      const age = ageMinutes(r.rate, new Date());
      console.log(
        `  ${pad(c.id, 10)} ${pad(decToString(r.rate.rate), 18)} ${pad(r.path, 8)} ` +
          `${pad(r.rate.sourceId, 34)} ${age}d`,
      );
    } else {
      failures.push({ c, reason: r.reason ?? 'sabab yo\'q' });
      console.log(`  ${pad(c.id, 10)} ${pad('— TOPILMADI', 18)} ${pad(r.path, 8)}`);
    }
  }

  console.log(`\n${okCount}/${corridors.length} yo'nalishda ma'lumotnoma kursi topildi.`);

  if (failures.length > 0) {
    console.log(`\n--- Topilmaganlar ---`);
    for (const f of failures) {
      console.log(`  ${f.c.id} (${corridorLabel(f.c)})`);
      console.log(`    ${f.reason}`);
    }
  }

  // 3) Kanallar — bu qism ataylab bo'sh
  console.log(`\n--- Kanal kotirovkalari ---`);
  console.log(`  Hech bir kanal (Hanpass, Sentbe, GME, Cross, E9pay) ochiq API bermaydi.`);
  console.log(`  Ya'ni yuqoridagi kurslar MA'LUMOTNOMA — bozor o'rtasi, kanal kursi emas.`);
  console.log(`  Kanal kursini olish yo'llari: hamkorlik shartnomasi (PARTNER_API),`);
  console.log(`  kanalning ochiq sahifasi (PUBLIC_PAGE), yoki foydalanuvchilar`);
  console.log(`  tasdiqlagan haqiqiy o'tkazmalar (OBSERVED).`);
  console.log(`  Manba turlari: ${Object.values(SOURCE_LABEL_UZ).join(' / ')}`);

  process.exitCode = failures.length === 0 ? 0 : 1;
}

if (require.main === module) {
  main().catch((e) => {
    console.error('Tekshiruv yiqildi:', e);
    process.exitCode = 1;
  });
}
