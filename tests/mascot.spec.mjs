// Phase 1 마스코트 배치 테스트 (docs/sdd-phase1-mascot-hero.v1.md §8, T1–T8)
// - 실제 site/mascot.png 에 의존하지 않는다: 요청을 가로채 테스트용 PNG 나 404 로 응답한다.
// - Supabase 에는 요청을 보내지 않는다: config.js 요청을 가로채 빈 설정으로 응답해 미리보기 모드를 강제한다 (Phase 2 C2).
import { test as base, expect } from '@playwright/test';
import { deflateSync } from 'node:zlib';

// ── 테스트용 단색 PNG (RGBA, 의존성 없이 생성) ────────────────────────
const CRC = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
const crc32 = buf => { let c = 0xffffffff; for (const b of buf) c = CRC[(c ^ b) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
function chunk(type, data) {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const td = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(td));
  return Buffer.concat([len, td, crc]);
}
function solidPng(w, h, [r, g, b, a = 255]) {
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 6;
  const row = Buffer.alloc(1 + w * 4); for (let x = 0; x < w; x++) row.set([r, g, b, a], 1 + x * 4);
  const raw = Buffer.concat(Array.from({ length: h }, () => row));
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}
const MAGENTA = [255, 0, 255];
const SPEC_BOX = { x: 706, y: 50, w: 300, h: 270 };

// ── 공통 준비: 미리보기 모드 강제, 마스코트 요청 가로채기, 외부 요청 차단 ──────
const test = base.extend({
  site: async ({ page }, use) => {
    const st = { errors: [], outside: [], config: 0 };
    page.on('pageerror', e => st.errors.push(e.message));
    page.on('console', m => { if (m.type() === 'error' && !m.text().startsWith('Failed to load resource')) st.errors.push(m.text()); });

    async function open({ width = 390, mascot = solidPng(600, 600, MAGENTA), fonts = false, delayScript = false } = {}) {
      await page.setViewportSize({ width, height: 800 });
      await page.route(url => url.hostname !== 'localhost', route => {
        const u = new URL(route.request().url());
        if (fonts && /^fonts\.(googleapis|gstatic)\.com$/.test(u.hostname)) return route.continue();
        st.outside.push(u.href);
        return route.abort();
      });
      await page.route(url => url.pathname === '/mascot.png', route => mascot
        ? route.fulfill({ status: 200, contentType: 'image/png', body: mascot })
        : route.fulfill({ status: 404, contentType: 'text/plain', body: 'not found' }));
      await page.route(url => url.pathname === '/config.js', route => (st.config++,
        route.fulfill({ status: 200, contentType: 'text/javascript', body: 'window.NIGHT_CONFIG={"url":"","key":""};' })));
      // 마스코트가 메인 스크립트보다 먼저 실패하도록, 메인 스크립트 앞에 늦게 오는 외부 스크립트를 끼운다
      if (delayScript) await page.route(url => url.pathname === '/' || url.pathname === '/index.html', async route => {
        const html = (await (await route.fetch()).text()).replace(/<script>(?![\s\S]*<script>)/, '<script src="/__delay.js"></script><script>');
        await route.fulfill({ status: 200, contentType: 'text/html; charset=utf-8', body: html });
      });
      if (delayScript) await page.route(url => url.pathname === '/__delay.js', async route => {
        await new Promise(r => setTimeout(r, 600));
        await route.fulfill({ contentType: 'text/javascript', body: 'window.__preFailed=(m=>m.complete&&m.naturalWidth===0)(document.getElementById("mascot"))' });
      });

      await page.goto('/');
      expect(st.config, 'config.js 를 가로채 빈 설정으로 응답해야 한다').toBe(1);
      await expect(page.locator('#demo')).toBeVisible();
      await expect(page.locator('#list li').first()).toBeVisible();
      if (mascot) await page.waitForFunction(() => document.getElementById('mascot').naturalWidth > 0);
      await page.evaluate(() => document.fonts.ready);
      return st;
    }

    await use({ open, st });
    expect(st.outside.filter(u => /supabase/i.test(u)), 'Supabase 로 요청이 나가면 안 된다').toEqual([]);
  },
});

async function makeCard(page) {
  await page.fill('#nick', '테스트');
  await page.fill('#msg', '카드 테스트');
  await page.click('#go');
  await expect(page.locator('#status')).toContainText('방명록에 남겼어요');
  await page.click('#card');
  await expect(page.locator('#dlg')).toBeVisible();
  await page.waitForFunction(() => { const i = document.getElementById('cardimg'); return i.src.startsWith('data:image/png') && i.complete && i.naturalWidth > 0; });
}

// ── T1, T2: 12개 너비 × (대체 폰트, 손글씨 폰트) ─────────────────────────
const WIDTHS = [320, 359, 360, 390, 430, 768, 879, 880, 1024, 1199, 1200, 1280];
const clamp = (lo, v, hi) => Math.min(hi, Math.max(lo, v));
const specFor = w => w <= 359 ? [34, 84] : w <= 879 ? [clamp(40, w * 0.115, 76), clamp(84, w * 0.24, 132)] : w <= 1199 ? [56, 120] : [68, 200];

for (const fonts of [false, true]) {
  for (const width of WIDTHS) {
    test(`T1·T2 ${width}px ${fonts ? '손글씨 폰트' : '대체 폰트'}: 겹침 없음, 2줄, 가로 스크롤 없음`, async ({ page, site }) => {
      await site.open({ width, fonts });
      if (fonts) {
        const loaded = await page.evaluate(() => document.fonts.load('700 40px Gaegu', '우리 여기서 밤새웠다').then(f => f.length > 0, () => false));
        test.skip(!loaded, 'Gaegu 폰트를 불러오지 못함 (네트워크 필요)');
      }
      await expect(page.locator('#mascot')).toBeVisible();
      const r = await page.evaluate(() => {
        const h1 = document.querySelector('.hero h1');
        const range = document.createRange(); range.selectNodeContents(h1);
        const rects = [...range.getClientRects()].filter(x => x.width > 0 && x.height > 0).map(x => ({ l: x.left, r: x.right, t: x.top, b: x.bottom }));
        const m = document.getElementById('mascot').getBoundingClientRect();
        return { rects, m: { l: m.left, r: m.right, t: m.top, b: m.bottom, w: m.width }, fs: parseFloat(getComputedStyle(h1).fontSize),
          sw: document.documentElement.scrollWidth, cw: document.documentElement.clientWidth };
      });

      // T1: 제목 글자 영역과 #mascot 이 겹치지 않는다
      const hit = r.rects.filter(t => t.l < r.m.r && t.r > r.m.l && t.t < r.m.b && t.b > r.m.t);
      expect(hit, `제목 글자 상자 ${JSON.stringify(r.rects)} / 마스코트 ${JSON.stringify(r.m)}`).toEqual([]);

      // T2: 제목 2줄, 가로 스크롤 없음
      const tops = [...new Set(r.rects.map(t => t.t))].sort((a, b) => a - b).filter((t, i, a) => i === 0 || t - a[i - 1] > r.fs / 2);
      expect(tops.length, '제목 줄 수').toBe(2);
      expect(r.sw, '가로 스크롤').toBeLessThanOrEqual(r.cw);

      // §5 표: 제목 글자 크기와 마스코트 너비
      const [fs, mw] = specFor(width);
      expect(r.fs).toBeCloseTo(fs, 0);
      expect(r.m.w).toBeCloseTo(mw, 0);
    });
  }
}

// ── T3: 404 일 때 ────────────────────────────────────────────────────
test('T3 mascot.png 404: #mascot 이 보이지 않고 페이지 오류 0건', async ({ page, site }) => {
  const st = await site.open({ mascot: null });
  await expect(page.locator('#mascot')).toBeHidden();
  await expect(page.locator('#mascot')).toHaveAttribute('hidden', '');
  expect(st.errors).toEqual([]);
});

test('T3 mascot.png 404가 스크립트보다 먼저 일어나도 #mascot 이 숨는다', async ({ page, site }) => {
  const st = await site.open({ mascot: null, delayScript: true });
  expect(await page.evaluate(() => window.__preFailed), '스크립트 실행 전에 이미 실패한 상태여야 한다').toBe(true);
  await expect(page.locator('#mascot')).toBeHidden();
  expect(st.errors).toEqual([]);
});

// ── T4: containBox ──────────────────────────────────────────────────
test('T4 containBox: 비율 유지, 상자 안, 오른쪽 아래 맞춤', async ({ page, site }) => {
  await site.open();
  const out = await page.evaluate(() => ({ box: CARD_MASCOT, rs: [[400, 400], [300, 900], [900, 300]].map(([iw, ih]) => ({ iw, ih, b: containBox(iw, ih, CARD_MASCOT) })) }));
  expect(out.box).toEqual(SPEC_BOX);
  const e = 1e-6, B = SPEC_BOX;
  for (const { iw, ih, b } of out.rs) {
    expect(b.w / b.h, `${iw}×${ih} 비율`).toBeCloseTo(iw / ih, 6);
    expect(b.x).toBeGreaterThanOrEqual(B.x - e);
    expect(b.y).toBeGreaterThanOrEqual(B.y - e);
    expect(b.x + b.w).toBeCloseTo(B.x + B.w, 6);
    expect(b.y + b.h).toBeCloseTo(B.y + B.h, 6);
    expect(Math.abs(b.w - B.w) < e || Math.abs(b.h - B.h) < e, `${iw}×${ih} 은 한 변이 상자에 꽉 차야 한다`).toBe(true);
  }
});

// ── T5, T6: 추억 카드 ────────────────────────────────────────────────
test('T5 단색 테스트 이미지가 추억 카드의 마스코트 상자 안에 그려진다', async ({ page, site }) => {
  await site.open({ mascot: solidPng(600, 600, MAGENTA) });
  await makeCard(page);
  const s = await page.evaluate(([R, G, B]) => {
    const i = document.getElementById('cardimg'), c = document.createElement('canvas');
    c.width = i.naturalWidth; c.height = i.naturalHeight;
    const g = c.getContext('2d'); g.drawImage(i, 0, 0);
    const d = g.getImageData(0, 0, c.width, c.height).data, box = CARD_MASCOT, near = (a, b) => Math.abs(a - b) <= 2;
    let inside = 0, outside = 0, x0 = 1e9, y0 = 1e9, x1 = -1, y1 = -1;
    for (let y = 0; y < c.height; y++) for (let x = 0; x < c.width; x++) {
      const k = (y * c.width + x) * 4;
      if (!(near(d[k], R) && near(d[k + 1], G) && near(d[k + 2], B))) continue;
      if (x >= box.x && x < box.x + box.w && y >= box.y && y < box.y + box.h) inside++; else outside++;
      x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x + 1); y1 = Math.max(y1, y + 1);
    }
    return { inside, outside, bbox: [x0, y0, x1, y1] };
  }, MAGENTA);
  expect(s.inside).toBeGreaterThan(0);
  expect(s.outside).toBe(0);
  // 600×600 → 270×270, 상자 오른쪽 아래 맞춤: (736,50)–(1006,320)
  expect(s.bbox).toEqual([736, 50, 1006, 320]);
});

test('T6 404일 때도 추억 카드가 1080×1350 PNG로 만들어진다', async ({ page, site }) => {
  const st = await site.open({ mascot: null });
  await expect(page.locator('#mascot')).toBeHidden();
  await makeCard(page);
  const img = await page.evaluate(() => { const i = document.getElementById('cardimg'); return { head: i.src.slice(0, 22), w: i.naturalWidth, h: i.naturalHeight }; });
  expect(img).toEqual({ head: 'data:image/png;base64,', w: 1080, h: 1350 });
  expect(st.errors).toEqual([]);
});

// ── T7: 방명록 스크립트 삽입 ─────────────────────────────────────────
test('T7 한마디의 HTML 은 글자 그대로 보이고 #list 안에 img 가 생기지 않는다', async ({ page, site }) => {
  await site.open();
  const payload = '<img src=x onerror="window.__xss=1">';
  await page.fill('#nick', '테스트');
  await page.fill('#msg', payload);
  await page.click('#go');
  await expect(page.locator('#status')).toContainText('방명록에 남겼어요');
  await expect(page.locator('#list li p').first()).toHaveText(payload);
  await expect(page.locator('#list img')).toHaveCount(0);
  expect(await page.evaluate(() => window.__xss)).toBeUndefined();
});

// ── T8: 문구 ────────────────────────────────────────────────────────
test('T8 .note 에 "학생들이 만든"과 "공식 정족수 집계가 아니에요"가 모두 있다', async ({ page, site }) => {
  await site.open();
  const note = page.locator('.note');
  await expect(note).toContainText('학생들이 만든');
  await expect(note).toContainText('공식 정족수 집계가 아니에요');
});
