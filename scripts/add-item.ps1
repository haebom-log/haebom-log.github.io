<#
.SYNOPSIS
  해봄로그(haebom-log.github.io) 원클릭 상품 등록 자동화 스크립트
  1) 1080x1080 해봄로그 톤 스펙 요약 카드 PNG 자동 생성 (assets/items/<id>-<slug>.png)
  2) items.json 자동 추가/교체 + lastUpdated 갱신 + "변동 가능" 중복 제거
  3) scripts/validate-site.mjs 자동 검수 실행
  4) 스레드(@scanner5195) 홍보 초안 + ?q=<id> 첫 댓글 파일 생성 (threads-drafts/<id>-<slug>.md)
  5) -Push 옵션 지정 시 git commit & push 자동 실행

.EXAMPLE
  .\scripts\add-item.ps1 `
    -Id "05" -Slug "monitor-bar" `
    -Title "모니터 라이트바 간접조명" `
    -Subtitle "화면 반사 없는 눈 편한 데스크 조명" `
    -Summary "야간 작업 시 모니터 빛 반사 없이 책상만 밝혀 주는 LED 라이트바" `
    -CheckNote "비대칭 광학 설계 · 색온도 3단계 조절 (USB-C 전원)" `
    -BenefitBadge "로켓배송" -PriceInfo "약 29,900원" `
    -Platform "coupang" -Tags @("책상장비","IT기기","추천템") -Badge "야간 작업템" `
    -Url "https://link.coupang.com/a/XXXX" `
    -WidgetHtml '<iframe src="https://coupa.ng/XXXX" width="120" height="240" frameborder="0" scrolling="no" referrerpolicy="unsafe-url"></iframe>' `
    -BrandTag "DESK LIGHTING" -HighlightPill "비대칭 광학 · 눈부심 ZERO" `
    -Spec1Title "비대칭" -Spec1Sub "화면 반사 없음" `
    -Spec2Title "3단계" -Spec2Sub "색온도·밝기" `
    -Spec3Title "USB-C" -Spec3Sub "간편 전원" `
    -Push
#>

param(
  [Parameter(Mandatory = $true)][string]$Id,
  [Parameter(Mandatory = $true)][string]$Slug,
  [Parameter(Mandatory = $true)][string]$Title,
  [string]$Subtitle = "",
  [Parameter(Mandatory = $true)][string]$Summary,
  [Parameter(Mandatory = $true)][string]$CheckNote,
  [string]$BenefitBadge = "로켓배송",
  [Parameter(Mandatory = $true)][string]$PriceInfo,
  [ValidateSet("coupang", "toss", "naver")][string]$Platform = "coupang",
  [string[]]$Tags = @("책상장비", "추천템"),
  [string]$Badge = "추천 픽",
  [Parameter(Mandatory = $true)][string]$Url,
  [string]$WidgetHtml = "",
  [string]$BrandTag = "HAEBOM PICK",
  [string]$HighlightPill = "",
  [string]$Spec1Title = "핵심 1",
  [string]$Spec1Sub = "포인트",
  [string]$Spec2Title = "핵심 2",
  [string]$Spec2Sub = "포인트",
  [string]$Spec3Title = "핵심 3",
  [string]$Spec3Sub = "포인트",
  [bool]$Pinned = $true,
  [switch]$SkipImage,
  [switch]$Push
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$ItemsJsonPath = Join-Path $RepoRoot "items.json"
$AssetsDir = Join-Path $RepoRoot "assets\items"
$DraftsDir = Join-Path $RepoRoot "threads-drafts"

New-Item -ItemType Directory -Force -Path $AssetsDir, $DraftsDir | Out-Null

# KST 날짜 계산
$kstNow = [System.TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, "Korea Standard Time")
$isoDate = $kstNow.ToString("yyyy-MM-dd")
$shortDate = $kstNow.ToString("MM/dd")

# "변동 가능" 중복 자동 제거
$cleanPrice = ($PriceInfo -replace '\s*\(?변동\s*가능\)?\s*', '').Trim()

$ctaMap = @{
  coupang = "쿠팡에서 보기"
  toss    = "토스쇼핑에서 보기"
  naver   = "네이버에서 보기"
}
$platformLabelMap = @{
  coupang = "쿠팡 파트너스"
  toss    = "토스쇼핑 쉐어링크"
  naver   = "네이버 쇼핑 커넥트"
}

$imgFileName = "$Id-$Slug.png"
$imgRelPath = "./assets/items/$imgFileName"
$imgAbsPath = Join-Path $AssetsDir $imgFileName

# 1. 1080x1080 스펙 요약 카드 PNG 생성
if (-not $SkipImage) {
  Add-Type -AssemblyName System.Drawing
  $size = 1080
  $bmp = New-Object System.Drawing.Bitmap($size, $size)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit

  function Add-RR($p, [float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
  }
  function Fill-RR($g, $br, [float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    Add-RR $p $x $y $w $h $r; $g.FillPath($br, $p); $p.Dispose()
  }
  function Draw-RR($g, $pen, [float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    Add-RR $p $x $y $w $h $r; $g.DrawPath($pen, $p); $p.Dispose()
  }

  $bgOuter   = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#EFECE1'))
  $cardBg    = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#FAF8F3'))
  $boxBg     = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#F3EFE5'))
  $amberBg   = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#F7ECCE'))
  $greenPill = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#EAEFE9'))
  $inkBr     = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#17231D'))
  $greenBr   = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#1E4637'))
  $amberInk  = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#8A5D0A'))
  $mutedBr   = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#5F6B63'))
  $linePen   = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#DED6C6'), 2)

  $g.FillRectangle($bgOuter, 0, 0, $size, $size)
  Fill-RR $g $cardBg 68 118 944 892 34
  Draw-RR $g $linePen 68 118 944 892 34

  $sfC = New-Object System.Drawing.StringFormat
  $sfC.Alignment = [System.Drawing.StringAlignment]::Center
  $cx = $size / 2

  $fBrand = New-Object System.Drawing.Font('Malgun Gothic', 18, [System.Drawing.FontStyle]::Bold)
  $fTitle = New-Object System.Drawing.Font('Malgun Gothic', 44, [System.Drawing.FontStyle]::Bold)
  $fSub   = New-Object System.Drawing.Font('Malgun Gothic', 23, [System.Drawing.FontStyle]::Regular)
  $fPill  = New-Object System.Drawing.Font('Malgun Gothic', 18, [System.Drawing.FontStyle]::Bold)
  $fSpT   = New-Object System.Drawing.Font('Malgun Gothic', 28, [System.Drawing.FontStyle]::Bold)
  $fSpS   = New-Object System.Drawing.Font('Malgun Gothic', 17, [System.Drawing.FontStyle]::Regular)
  $fFoot  = New-Object System.Drawing.Font('Malgun Gothic', 17, [System.Drawing.FontStyle]::Regular)
  $fDisc  = New-Object System.Drawing.Font('Malgun Gothic', 15, [System.Drawing.FontStyle]::Regular)

  # Top brand badge
  $bSz = $g.MeasureString($BrandTag, $fBrand)
  $bW = [math]::Min(680, [math]::Ceiling($bSz.Width) + 52)
  Fill-RR $g $amberBg ($cx - $bW / 2) 210 $bW 50 25
  $g.DrawString($BrandTag, $fBrand, $amberInk, $cx, 222, $sfC)

  # Highlight pill (optional)
  $hlText = if ($HighlightPill) { $HighlightPill } else { "#$Id · $Badge" }
  $hSz = $g.MeasureString($hlText, $fPill)
  $hW = [math]::Min(720, [math]::Ceiling($hSz.Width) + 48)
  Fill-RR $g $greenPill ($cx - $hW / 2) 286 $hW 46 23
  $g.DrawString($hlText, $fPill, $greenBr, $cx, 297, $sfC)

  # Main title & subtitle
  $shortTitle = ($Title -replace '\s*\([^)]*\)\s*', ' ').Trim()
  if ($shortTitle.Length -gt 18) {
    $fTitle = New-Object System.Drawing.Font('Malgun Gothic', 34, [System.Drawing.FontStyle]::Bold)
  }
  $g.DrawString($shortTitle, $fTitle, $greenBr, $cx, 385, $sfC)

  $subLine = if ($Subtitle) { $Subtitle } else { $Summary }
  if ($subLine.Length -gt 32) { $subLine = $subLine.Substring(0, 31) + "…" }
  $g.DrawString($subLine, $fSub, $inkBr, $cx, 476, $sfC)

  # 3 Spec boxes
  $specs = @(
    @{ T = $Spec1Title; S = $Spec1Sub },
    @{ T = $Spec2Title; S = $Spec2Sub },
    @{ T = $Spec3Title; S = $Spec3Sub }
  )
  $boxW = 266; $boxH = 148; $gap = 22
  $startX = $cx - (($boxW * 3 + $gap * 2) / 2)
  for ($i = 0; $i -lt 3; $i++) {
    $bx = $startX + $i * ($boxW + $gap)
    Fill-RR $g $boxBg $bx 576 $boxW $boxH 22
    Draw-RR $g $linePen $bx 576 $boxW $boxH 22
    $g.DrawString($specs[$i].T, $fSpT, $inkBr, ($bx + $boxW / 2), 610, $sfC)
    $g.DrawString($specs[$i].S, $fSpS, $mutedBr, ($bx + $boxW / 2), 668, $sfC)
  }

  # Divider & footer note
  $g.DrawLine($linePen, 128, 782, 952, 782)
  $noteLine = $CheckNote
  if ($noteLine.Length -gt 44) { $noteLine = $noteLine.Substring(0, 43) + "…" }
  $g.DrawString($noteLine, $fFoot, $inkBr, $cx, 822, $sfC)
  $g.DrawString("※ 스펙 요약 카드 (실제 제품 사진 아님 · $($platformLabelMap[$Platform]) 연동)", $fDisc, $mutedBr, $cx, 874, $sfC)

  $bmp.Save($imgAbsPath, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Write-Host "✅ 스펙 카드 PNG 생성 완료: $imgRelPath"
}

# 2. items.json 안전 업데이트 (Node로 UTF-8 들여쓰기 깔끔하게 보존)
$nodeScript = @'
const fs = require('fs');
const path = process.argv[2];
const newItem = JSON.parse(process.argv[3]);
const isoDate = process.argv[4];

const data = JSON.parse(fs.readFileSync(path, 'utf8'));
data.site.lastUpdated = isoDate;

const idx = data.items.findIndex((it) => String(it.id) === String(newItem.id));
if (idx >= 0) {
  data.items[idx] = newItem;
} else {
  data.items.push(newItem);
}

fs.writeFileSync(path, JSON.stringify(data, null, 2) + '\n', 'utf8');
console.log(idx >= 0 ? `✅ items.json id="${newItem.id}" 교체 완료` : `✅ items.json id="${newItem.id}" 신규 추가 완료`);
'@

$newItemObj = [ordered]@{
  id           = $Id
  title        = $Title
  summary      = $Summary
  checkNote    = $CheckNote
  benefitBadge = $BenefitBadge
  priceInfo    = $cleanPrice
  checkedAt    = $shortDate
  image        = $imgRelPath
  imageAlt     = "$Title 스펙 요약 카드"
  category     = "pick"
  platform     = $Platform
  tags         = $Tags
  badge        = $Badge
  updatedAt    = $isoDate
  isAffiliate  = $true
  pinned       = $Pinned
  ctaLabel     = $ctaMap[$Platform]
  url          = $Url
  widgetHtml   = $WidgetHtml
}
$newItemJson = $newItemObj | ConvertTo-Json -Compress -Depth 5

node -e $nodeScript $ItemsJsonPath $newItemJson $isoDate

# 3. 자동 검수 실행
Write-Host "🔍 자동 검수 실행 중..."
Push-Location $RepoRoot
node scripts/validate-site.mjs
$valExit = $LASTEXITCODE
Pop-Location
if ($valExit -ne 0) {
  throw "자동 검수 실패! 커밋을 중단합니다."
}

# 4. 스레드(@scanner5195) 홍보 원고 초안 자동 생성
$draftPath = Join-Path $DraftsDir "$Id-$Slug.md"
$deepLink = "https://haebom-log.github.io/?q=$Id"
$draftTemplate = @'
# 스레드 홍보 초안 — #{{ID}} {{TITLE}}

- 생성일: {{DATE}}
- 딥링크: {{DEEPLINK}}
- 첨부 추천 이미지: `assets/items/{{IMG}}`

## [본문] (외부 링크 제외 · 해요체)
```text
{{TITLE}} 정리해 봤어요.

{{SUMMARY}}
{{CHECKNOTE}}

{{BENEFIT}} 기준 {{PRICE}} 정도(시점별 변동 가능)라
책상 세팅이나 실사용 템 찾으실 때 같이 비교해 보시면 좋아요.

자세한 스펙과 링크는 첫 댓글에 남겨둘게요!
```

## [첫 댓글]
```text
여기서 바로 보실 수 있어요 👇 ({{PLATFORM_LABEL}} 활동의 일환으로 일정액의 수수료를 제공받습니다)
{{DEEPLINK}}
```
'@
$draftContent = $draftTemplate.
  Replace('{{ID}}', $Id).
  Replace('{{TITLE}}', $Title).
  Replace('{{DATE}}', $isoDate).
  Replace('{{DEEPLINK}}', $deepLink).
  Replace('{{IMG}}', $imgFileName).
  Replace('{{SUMMARY}}', $Summary).
  Replace('{{CHECKNOTE}}', $CheckNote).
  Replace('{{BENEFIT}}', $BenefitBadge).
  Replace('{{PRICE}}', $cleanPrice).
  Replace('{{PLATFORM_LABEL}}', $platformLabelMap[$Platform])
Set-Content -Path $draftPath -Value $draftContent -Encoding UTF8
Write-Host "✅ 스레드 홍보 초안 생성 완료: threads-drafts/$Id-$Slug.md"

# 5. -Push 옵션 시 자동 커밋 & 푸시
if ($Push) {
  git -C $RepoRoot add items.json
  if (Test-Path $imgAbsPath) {
    git -C $RepoRoot add "assets/items/$imgFileName"
  }
  git -C $RepoRoot commit -m "Add item $Id $Slug ($isoDate)"
  git -C $RepoRoot push origin main
  $hash = git -C $RepoRoot rev-parse --short HEAD
  Write-Host "🚀 GitHub Pages 배포 완료! (커밋 $hash)"
}
