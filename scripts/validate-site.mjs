#!/usr/bin/env node
/**
 * 해봄로그(haebom-log.github.io) 자동 검수 스크립트
 * - items.json 문법 및 필수 필드 검사
 * - 로컬 이미지 파일 존재 여부(404 방지)
 * - priceInfo "변동 가능" 중복 방지
 * - Coupang 공식 widgetHtml 무결성(sandbox 금지, referrerpolicy="unsafe-url" 유지)
 * - 14일 이상 경과한 실상품 가격·재고 재확인 알림(경고)
 */

import fs from "node:fs";
import path from "node:path";
import process from "node:process";

const ROOT = process.cwd();
const ITEMS_PATH = path.join(ROOT, "items.json");
const ALLOWED_PLATFORMS = new Set(["coupang", "toss", "naver"]);

const errors = [];
const warnings = [];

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
  const now = Date.now();
  const FOURTEEN_DAYS_MS = 14 * 24 * 60 * 60 * 1000;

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

    if (isSample(item)) return;

    if (!String(item.title || "").trim()) {
      errors.push(`${label}: title이 비어 있습니다.`);
    }

    const platform = String(item.platform || "").trim().toLowerCase();
    if (!ALLOWED_PLATFORMS.has(platform)) {
      errors.push(`${label}: 허용되지 않은 platform "${item.platform}" (coupang/toss/naver만 허용)`);
    }

    const url = String(item.url || "").trim();
    if (!/^https?:\/\//i.test(url)) {
      errors.push(`${label}: url이 올바른 http(s) 주소가 아닙니다 -> "${url}"`);
    } else {
      if (platform === "coupang" && !/(coupang\.com|coupa\.ng)/i.test(url)) {
        warnings.push(`${label}: platform=coupang 이지만 쿠팡 도메인이 아닙니다 -> "${url}"`);
      } else if (platform === "toss" && !/(toss\.im|toss\.me|tosspayments\.com)/i.test(url)) {
        warnings.push(`${label}: platform=toss 이지만 토스 도메인이 아닙니다 -> "${url}"`);
      } else if (platform === "naver" && !/(naver\.com|naver\.me)/i.test(url)) {
        warnings.push(`${label}: platform=naver 이지만 네이버 도메인이 아닙니다 -> "${url}"`);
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
      if (!/<iframe\b/i.test(widgetHtml) || !/<\/iframe>/i.test(widgetHtml)) {
        errors.push(`${label}: widgetHtml에 완전한 <iframe>...</iframe> 태그가 없습니다.`);
      }
      if (/\bsandbox\b/i.test(widgetHtml)) {
        errors.push(`${label}: widgetHtml에 금지된 sandbox 속성이 포함되어 있습니다.`);
      }
      if (platform === "coupang") {
        if (!/src="https:\/\/(coupa\.ng|ads-partners\.coupang\.com)\//i.test(widgetHtml)) {
          errors.push(`${label}: 쿠팡 widgetHtml src가 공식 도메인(coupa.ng / ads-partners.coupang.com)이 아닙니다.`);
        }
        if (!/referrerpolicy="unsafe-url"/i.test(widgetHtml)) {
          errors.push(`${label}: 쿠팡 widgetHtml에 referrerpolicy="unsafe-url"이 누락되었습니다.`);
        }
      }
    }

    if (item.updatedAt && /^\d{4}-\d{2}-\d{2}$/.test(item.updatedAt)) {
      const updatedMs = Date.parse(`${item.updatedAt}T00:00:00+09:00`);
      if (!Number.isNaN(updatedMs) && now - updatedMs > FOURTEEN_DAYS_MS) {
        warnings.push(`${label} "${item.title}": 마지막 확인일(${item.updatedAt})이 14일 이상 경과 — 가격·재고 재확인 권장`);
      }
    }
  });
}

// 필수 핵심 파일 존재 확인
for (const reqFile of ["index.html", "app.js", "styles.css", "goal-grid-2027/index.html", "goal-grid-2027/og-image.png"]) {
  if (!fs.existsSync(path.join(ROOT, reqFile))) {
    errors.push(`필수 파일 누락: ${reqFile}`);
  }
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
console.log(`✅ 해봄로그 자동 검수 통과! (실상품 ${realCount}개 / 전체 ${data.items.length}개, 오류 0건)`);
