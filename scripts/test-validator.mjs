#!/usr/bin/env node
/**
 * 해봄로그 자동 검수기(validate-site.mjs) 3케이스 회귀 테스트 (dry-run, 푸시 없음)
 * 1) 정상 등록 케이스 -> 통과(exit 0)
 * 2) 중복 ID / 중복 URL 케이스 -> 차단(exit != 0)
 * 3) 깨진 위젯(<script> / sandbox / 미허용 도메인) 케이스 -> 차단(exit != 0)
 */

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import process from "node:process";
import { spawnSync } from "node:child_process";

const ROOT = process.cwd();
const LIVE_ITEMS_PATH = path.join(ROOT, "items.json");
const VALIDATOR_PATH = path.join(ROOT, "scripts", "validate-site.mjs");

const baseData = JSON.parse(fs.readFileSync(LIVE_ITEMS_PATH, "utf8"));
const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "haebom-regress-"));

function runCase(name, mutator, expectPass) {
  const copy = JSON.parse(JSON.stringify(baseData));
  mutator(copy);
  const tmpFile = path.join(tmpDir, `${name}.json`);
  fs.writeFileSync(tmpFile, JSON.stringify(copy, null, 2), "utf8");

  const res = spawnSync(process.execPath, [VALIDATOR_PATH, "--items", tmpFile], {
    cwd: ROOT,
    encoding: "utf8",
  });
  const passed = res.status === 0;
  const ok = passed === expectPass;

  console.log(
    `${ok ? "✅ PASS" : "❌ FAIL"} [${name}] expected=${expectPass ? "PASS" : "BLOCK"} actual=${passed ? "PASS" : "BLOCK"}`
  );
  if (!ok) {
    console.error("stdout:", res.stdout);
    console.error("stderr:", res.stderr);
  }
  return ok;
}

let allOk = true;
try {
  // 1) 정상 등록 케이스 (기존 존재하는 이미지 재사용, 신규 ID/URL, 정상 쿠팡 위젯)
  allOk =
    runCase(
      "valid-new-item",
      (d) => {
        d.items.push({
          id: "99",
          title: "회귀 테스트 정상 상품",
          summary: "테스트 요약",
          checkNote: "테스트 체크",
          benefitBadge: "로켓배송",
          priceInfo: "약 15,000원",
          checkedAt: "12/30",
          lastCheckedAt: "2026-12-30",
          image: "./assets/items/01-k380s.png",
          imageAlt: "테스트 이미지",
          category: "pick",
          platform: "coupang",
          tags: ["책상장비"],
          badge: "테스트",
          status: "active",
          hidden: false,
          updatedAt: "2026-12-30",
          isAffiliate: true,
          pinned: false,
          ctaLabel: "쿠팡에서 보기",
          url: "https://link.coupang.com/a/testRegressOk99",
          widgetHtml:
            '<iframe src="https://coupa.ng/testOk99" width="120" height="240" frameborder="0" scrolling="no" referrerpolicy="unsafe-url"></iframe>',
        });
      },
      true
    ) && allOk;

  // 2) 중복 ID + 중복 URL 케이스
  allOk =
    runCase(
      "duplicate-id-and-url",
      (d) => {
        const dup = JSON.parse(JSON.stringify(d.items[0]));
        d.items.push(dup);
      },
      false
    ) && allOk;

  // 3) 깨진 위젯 (<script>, sandbox, 미허용 src)
  allOk =
    runCase(
      "broken-widget-script-sandbox",
      (d) => {
        d.items[0].widgetHtml =
          '<iframe src="https://evil.example.com/x" sandbox="allow-scripts"></iframe><script>alert(1)</script>';
      },
      false
    ) && allOk;
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}

if (!allOk) {
  console.error("❌ 회귀 테스트 실패");
  process.exit(1);
}
console.log("🎉 회귀 테스트 3/3 모두 통과!");
