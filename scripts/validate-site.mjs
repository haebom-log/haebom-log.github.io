#!/usr/bin/env node
/**
 * 해봄로그(haebom-log.github.io) 자동 검수 스크립트 (v3)
 * - items.json 문법 및 필수 필드 검사
 * - 중복 ID / 중복 URL / 중복 제목 감지
 * - 로컬 이미지 파일 존재 여부(404 방지)
 * - priceInfo "변동 가능" 중복 방지
 * - 플랫폼 ↔ URL 도메인 일치 검사 (coupang / toss / naver)
 * - widgetHtml 무결성: <script>·이벤트 핸들러 차단, sandbox 금지, 허용 도메인·referrerpolicy="unsafe-url" 유지
 * - status(active / hidden / soldout) 유효성 검증
 * - 14일 이상 경과 상품 재확인 큐(오래된 순 정렬 출력)
 */

import fs from "node:fs";
import path from "node:path";
import process from "node:process";

const ROOT = process.cwd();
const itemsArgIdx = process.argv.indexOf("--items");
const ITEMS_PATH =
  itemsArgIdx >= 0 && process.argv[itemsArgIdx + 1]
    ? path.resolve(process.argv[itemsArgIdx + 1])
    : path.join(ROOT, "items.json");

const PLATFORM_RULES = {
  coupang: {
    urlDomains: /(coupang\.com|coupa\.ng)/i,
    widgetSrcAllowlist: /^https:\/\/(coupa\.ng|ads-partners\.coupang\.com)\//i,
  },
  toss: {
    urlDomains: /(toss\.shopping|toss\.im|toss\.me|tosspayments\.com)/i,
    widgetSrcAllowlist: null,
  },
  naver: {
    urlDomains: /(naver\.com|naver\.me)/i,
    widgetSrcAllowlist: null,
  },
};

const ALLOWED_STATUS = new Set(["active", "hidden", "soldout"]);
const FOURTEEN_DAYS_MS = 14 * 24 * 60 * 60 * 1000;

const errors = [];
const warnings = [];
const staleQueue = [];

function isSample(item) {
  if (!item) return true;
  if (item.sample === true) return true;
  const title = String(item.title || "").trim();
  if (title.startsWith("[샘플]")) return true;
  const url = String(item.url || "").trim();
  return !url || url.includes("#replace-with-");
}

if (!fs.existsSync(ITEMS_PATH)) {
  console.error("FAIL: items.json 파일이 없습니다.");
  process.exit(1);
}

let data;
try {
  const raw = fs.readFileSync(ITEMS_PATH, "utf8");
  data = JSON.parse(raw);
} catch (err) {
  console.error(`FAIL: items.json JSON 파싱 오류 -> ${err.message}`);
  process.exit(1);
}

if (!data.site || typeof data.site !== "object") {
  errors.push("site 객체가 누락되었습니다.");
} else {
  if (!String(data.site.bio || "").trim()) {
    errors.push("site.bio가 비어 있습니다.");
  }
  if (!String(data.site.affiliateNotice || "").trim()) {
    warnings.push("site.affiliateNotice가 비어 있습니다.");
  }
}

if (!Array.isArray(data.items)) {
  errors.push("items 배열이 누락되었습니다.");
} else {
  const seenIds = new Set();
  const seenUrls = new Map();
  const seenTitles = new Map();
  const now = Date.now();

  data.items.forEach((item, idx) => {
    const label = `items[${idx}] (id=${item?.id ?? "?"})`;
    const id = String(item?.id || "").trim();
    if (!id) {
      errors.push(`${label}: id가 비어 있습니다.`);
    } else if (seenIds.has(id)) {
      errors.push(`${label}: 중복된 id "${id}"가 있습니다.`);
    } else {
      seenIds.add(id);
    }

    if (item?.status && !ALLOWED_STATUS.has(String(item.status))) {
      errors.push(`${label}: 허용되지 않은 status "${item.status}" (active/hidden/soldout만 허용)`);
    }

    if (isSample(item)) return;

    const title = String(item.title || "").trim();
    if (!title) {
      errors.push(`${label}: title이 비어 있습니다.`);
    } else {
      const normTitle = title.toLowerCase();
      if (seenTitles.has(normTitle)) {
        warnings.push(`${label}: "${seenTitles.get(normTitle)}"번과 동일한 상품명 중복 -> "${title}"`);
      } else {
        seenTitles.set(normTitle, id);
      }
    }

    const platform = String(item.platform || "").trim().toLowerCase();
    const rule = PLATFORM_RULES[platform];
    if (!rule) {
      errors.push(`${label}: 허용되지 않은 platform "${item.platform}" (coupang/toss/naver만 허용)`);
    }

    const url = String(item.url || "").trim();
    if (!/^https?:\/\//i.test(url)) {
      errors.push(`${label}: url이 올바른 http(s) 주소가 아닙니다 -> "${url}"`);
    } else {
      if (seenUrls.has(url)) {
        errors.push(`${label}: "${seenUrls.get(url)}"번과 동일한 제휴 URL 중복 -> "${url}"`);
      } else {
        seenUrls.set(url, id);
      }
      if (rule && rule.urlDomains && !rule.urlDomains.test(url)) {
        warnings.push(`${label}: platform=${platform} 이지만 도메인이 일치하지 않습니다 -> "${url}"`);
      }
    }

    const priceInfo = String(item.priceInfo || "");
    if (priceInfo.includes("변동 가능")) {
      errors.push(`${label}: priceInfo에 "변동 가능"이 중복 포함되어 있습니다 (app.js가 자동 부착).`);
    }

    const img = String(item.image || "").trim();
    if (img && (img.startsWith("./") || !/^https?:\/\//i.test(img))) {
      const rel = img.replace(/^\.\//, "");
      const absImg = path.join(ROOT, rel);
      if (!fs.existsSync(absImg)) {
        errors.push(`${label}: 이미지 파일이 존재하지 않습니다 -> ${img}`);
      }
    }

    const widgetHtml = String(item.widgetHtml || "").trim();
    if (widgetHtml) {
      if (/<script\b/i.test(widgetHtml) || /javascript:/i.test(widgetHtml) || /\bon[a-z]+\s*=/i.test(widgetHtml)) {
        errors.push(`${label}: widgetHtml에 금지된 script 또는 이벤트 핸들러가 포함되어 있습니다.`);
      }
      if (!/<iframe\b/i.test(widgetHtml) || !/<\/iframe>/i.test(widgetHtml)) {
        errors.push(`${label}: widgetHtml에 완전한 <iframe>...</iframe> 태그가 없습니다.`);
      }
      if (/\bsandbox\b/i.test(widgetHtml)) {
        errors.push(`${label}: widgetHtml에 금지된 sandbox 속성이 포함되어 있습니다.`);
      }
      const srcMatch = widgetHtml.match(/\bsrc\s*=\s*"([^"]+)"/i);
      const iframeSrc = srcMatch ? srcMatch[1].trim() : "";
      if (rule && rule.widgetSrcAllowlist) {
        if (!rule.widgetSrcAllowlist.test(iframeSrc)) {
          errors.push(`${label}: ${platform} widgetHtml iframe src가 허용 도메인 목록에 없습니다 -> "${iframeSrc}"`);
        }
      }
      if (platform === "coupang" && !/referrerpolicy="unsafe-url"/i.test(widgetHtml)) {
        errors.push(`${label}: 쿠팡 widgetHtml에 referrerpolicy="unsafe-url"이 누락되었습니다.`);
      }
    }

    const checkDateStr = String(item.lastCheckedAt || item.updatedAt || "").trim();
    if (checkDateStr && /^\d{4}-\d{2}-\d{2}$/.test(checkDateStr) && item.status !== "hidden" && !item.hidden) {
      const checkedMs = Date.parse(`${checkDateStr}T00:00:00+09:00`);
      if (!Number.isNaN(checkedMs)) {
        const ageDays = Math.floor((now - checkedMs) / (24 * 60 * 60 * 1000));
        if (now - checkedMs > FOURTEEN_DAYS_MS) {
          staleQueue.push({ id, title, checkDateStr, ageDays });
        }
      }
    }
  });
}

for (const reqFile of ["index.html", "app.js", "styles.css", "goal-grid-2027/index.html", "goal-grid-2027/og-image.png"]) {
  if (!fs.existsSync(path.join(ROOT, reqFile))) {
    errors.push(`필수 파일 누락: ${reqFile}`);
  }
}

if (staleQueue.length > 0) {
  staleQueue.sort((a, b) => b.ageDays - a.ageDays);
  console.log("🕒 14일 경과 재확인 큐 (오래된 순):");
  staleQueue.forEach((s) => {
    console.log(`  - #${s.id} "${s.title}" (마지막 확인: ${s.checkDateStr}, ${s.ageDays}일 경과)`);
  });
}

if (warnings.length > 0) {
  console.log("⚠️ 경고 (배포 차단 아님):");
  warnings.forEach((w) => console.log(`  - ${w}`));
}

if (errors.length > 0) {
  console.error("❌ 검수 실패:");
  errors.forEach((e) => console.error(`  - ${e}`));
  process.exit(1);
}

const realCount = data.items.filter((it) => !isSample(it)).length;
console.log(`✅ 해봄로그 자동 검수 통과! (실상품 ${realCount}개 / 전체 ${data.items.length}개, 오류 0건, 재확인 필요 ${staleQueue.length}건)`);
