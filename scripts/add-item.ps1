<#
.SYNOPSIS
  해봄로그(haebom-log.github.io) 원클릭 상품 등록 자동화 스크립트 (v2)
  - 임시 UTF-8 JSON 파일 경유(따옴표 깨짐 0%)
  - 검수 실패 시 items.json 및 이미지 자동 롤백
  - git pull --rebase 및 모든 git 명령 $LASTEXITCODE 엄격 검증
  - 스레드 첫 댓글 대가성 문구 맨 앞 배치 (공지 #160 준수)
  - 기존 상품 수정 시 -SkipImage + -ExistingImage로 원본 썸네일 보존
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
  [ValidateSet("active", "hidden", "soldout")][string]$Status = "active",
  [string]$ExistingImage = "",
  [switch]$SkipImage,
  [switch]$Push
)

$ErrorActionPreference = "Stop"
$RepoRoot      = Split-Path -Parent $PSScriptRoot
$ItemsJsonPath = Join-Path $RepoRoot "items.json"
$AssetsDir     = Join-Path $RepoRoot "assets\items"
$DraftsDir     = Join-Path $RepoRoot "threads-drafts"
$LogsDir       = Join-Path $RepoRoot "logs"
$RunLogPath    = Join-Path $LogsDir "run-history.jsonl"

New-Item -ItemType Directory -Force -Path $AssetsDir, $DraftsDir, $LogsDir | Out-Null

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$runOk     = $false
$runError  = ""

# KST 날짜 계산
$kstNow    = [System.TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, "Korea Standard Time")
$isoDate   = $kstNow.ToString("yyyy-MM-dd")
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
$imgRelPath  = if ($SkipImage -and $ExistingImage) { $ExistingImage } else { "./assets/items/$imgFileName" }
$imgAbsPath  = Join-Path $RepoRoot ($imgRelPath -replace '^\./', '' -replace '/', '\')

# 롤백용 백업 스냅샷 저장 (UTF-8 without BOM 원본 바이트 보존)
$backupItemsBytes = [System.IO.File]::ReadAllBytes($ItemsJsonPath)
$imgExistedBefore = Test-Path $imgAbsPath
$backupImgBytes   = if ($imgExistedBefore) { [System.IO.File]::ReadAllBytes($imgAbsPath) } else { $null }
$tempJsonPath     = $null

function Restore-Rollback {
  Write-Host "↩️ 오류로 인해 items.json 및 이미지를 이전 상태로 복구합니다..." -ForegroundColor Yellow
  [System.IO.File]::WriteAllBytes($ItemsJsonPath, $backupItemsBytes)
  if (-not $SkipImage) {
    if ($imgExistedBefore -and $null -ne $backupImgBytes) {
      [System.IO.File]::WriteAllBytes($imgAbsPath, $backupImgBytes)
    } elseif (Test-Path $imgAbsPath) {
      Remove-Item $imgAbsPath -Force -ErrorAction SilentlyContinue
    }
  }
}

function Invoke-GitStrict([string[]]$GitArgs) {
  & git -C $RepoRoot @GitArgs
  if ($LASTEXITCODE -ne 0) {
    throw "git 명령 실패 (exit $LASTEXITCODE): git $($GitArgs -join ' ')"
  }
}

try {
  # 1. 1080x1080 스펙 요약 카드 PNG 생성 (-SkipImage 미지정 시)
  if (-not $SkipImage) {
    Add-Type -AssemblyName System.Drawing
    $size = 1080
    $bmp  = New-Object System.Drawing.Bitmap($size, $size)
    $g    = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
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

    $bSz = $g.MeasureString($BrandTag, $fBrand)
    $bW  = [math]::Min(680, [math]::Ceiling($bSz.Width) + 52)
    Fill-RR $g $amberBg ($cx - $bW / 2) 210 $bW 50 25
    $g.DrawString($BrandTag, $fBrand, $amberInk, $cx, 222, $sfC)

    $hlText = if ($HighlightPill) { $HighlightPill } else { "#$Id · $Badge" }
    $hSz    = $g.MeasureString($hlText, $fPill)
    $hW     = [math]::Min(720, [math]::Ceiling($hSz.Width) + 48)
    Fill-RR $g $greenPill ($cx - $hW / 2) 286 $hW 46 23
    $g.DrawString($hlText, $fPill, $greenBr, $cx, 297, $sfC)

    $shortTitle = ($Title -replace '\s*\([^)]*\)\s*', ' ').Trim()
    if ($shortTitle.Length -gt 18) {
      $fTitle = New-Object System.Drawing.Font('Malgun Gothic', 34, [System.Drawing.FontStyle]::Bold)
    }
    $g.DrawString($shortTitle, $fTitle, $greenBr, $cx, 385, $sfC)

    $subLine = if ($Subtitle) { $Subtitle } else { $Summary }
    if ($subLine.Length -gt 32) { $subLine = $subLine.Substring(0, 31) + "…" }
    $g.DrawString($subLine, $fSub, $inkBr, $cx, 476, $sfC)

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

    $g.DrawLine($linePen, 128, 782, 952, 782)
    $noteLine = $CheckNote
    if ($noteLine.Length -gt 44) { $noteLine = $noteLine.Substring(0, 43) + "…" }
    $g.DrawString($noteLine, $fFoot, $inkBr, $cx, 822, $sfC)
    $g.DrawString("※ 스펙 요약 카드 (실제 제품 사진 아님 · $($platformLabelMap[$Platform]) 연동)", $fDisc, $mutedBr, $cx, 874, $sfC)

    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $imgAbsPath) | Out-Null
    $bmp.Save($imgAbsPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Write-Host "✅ 스펙 카드 PNG 생성 완료: $imgRelPath"
  }

  # 2. items.json 안전 업데이트 (임시 UTF-8 JSON 파일 경유 -> 따옴표 깨짐 0%, UTF-8 no-BOM 유지)
  $newItemObj = [ordered]@{
    id            = $Id
    title         = $Title
    summary       = $Summary
    checkNote     = $CheckNote
    benefitBadge  = $BenefitBadge
    priceInfo     = $cleanPrice
    checkedAt     = $shortDate
    lastCheckedAt = $isoDate
    image         = $imgRelPath
    imageAlt      = "$Title 스펙 요약 카드"
    category      = "pick"
    platform      = $Platform
    tags          = $Tags
    badge         = $Badge
    status        = $Status
    hidden        = ($Status -eq "hidden")
    updatedAt     = $isoDate
    isAffiliate   = $true
    pinned        = $Pinned
    ctaLabel      = $ctaMap[$Platform]
    url           = $Url
    widgetHtml    = $WidgetHtml
  }
  $tempJsonPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "haebom-item-$([Guid]::NewGuid().ToString('N')).json")
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($tempJsonPath, ($newItemObj | ConvertTo-Json -Depth 5), $utf8NoBom)

  $nodeScript = @'
const fs = require('fs');
const itemsPath = process.argv[2];
const tempPath = process.argv[3];
const isoDate = process.argv[4];

const newItem = JSON.parse(fs.readFileSync(tempPath, 'utf8'));
const data = JSON.parse(fs.readFileSync(itemsPath, 'utf8'));
data.site.lastUpdated = isoDate;

const idx = data.items.findIndex((it) => String(it.id) === String(newItem.id));
if (idx >= 0) {
  data.items[idx] = newItem;
} else {
  data.items.push(newItem);
}

fs.writeFileSync(itemsPath, JSON.stringify(data, null, 2) + '\n', 'utf8');
console.log(idx >= 0 ? `✅ items.json id="${newItem.id}" 업데이트 완료` : `✅ items.json id="${newItem.id}" 신규 추가 완료`);
'@

  & node -e $nodeScript $ItemsJsonPath $tempJsonPath $isoDate
  if ($LASTEXITCODE -ne 0) {
    throw "items.json 업데이트 중 Node 오류 발생 (exit $LASTEXITCODE)"
  }

  # 3. 자동 검수 실행 (실패 시 catch 블록에서 자동 롤백)
  Write-Host "🔍 자동 검수 실행 중..."
  Push-Location $RepoRoot
  try {
    & node scripts/validate-site.mjs
    $valExit = $LASTEXITCODE
  } finally {
    Pop-Location
  }
  if ($valExit -ne 0) {
    throw "자동 검수 실패 (exit $valExit)! 변경 사항을 자동 롤백합니다."
  }

  # 4. 스레드(@scanner5195) 홍보 원고 초안 자동 생성 (공지 #160 준수: 첫 댓글 맨 앞 대가성 문구)
  $draftPath = Join-Path $DraftsDir "$Id-$Slug.md"
  $deepLink  = "https://haebom-log.github.io/?q=$Id"
  $draftTemplate = @'
# 스레드 홍보 초안 — #{{ID}} {{TITLE}}

- 생성일: {{DATE}}
- 딥링크: {{DEEPLINK}}
- 첨부 추천 이미지: `{{IMG_REL}}`

## [본문] (외부 링크 제외 · 해요체)
```text
{{TITLE}} 정리해 봤어요.

{{SUMMARY}}
{{CHECKNOTE}}

{{BENEFIT}} 기준 {{PRICE}} 정도(시점별 변동 가능)라
책상 세팅이나 실사용 템 찾으실 때 같이 비교해 보시면 좋아요.

자세한 스펙과 링크는 첫 댓글에 남겨둘게요!
```

## [첫 댓글] (공지 #160 준수: 대가성 문구 최상단 배치)
```text
({{PLATFORM_LABEL}} 활동의 일환으로, 이에 따른 일정액의 수수료를 제공받습니다.)
여기서 바로 보실 수 있어요 👇
{{DEEPLINK}}
```
'@
  $draftContent = $draftTemplate.
    Replace('{{ID}}', $Id).
    Replace('{{TITLE}}', $Title).
    Replace('{{DATE}}', $isoDate).
    Replace('{{DEEPLINK}}', $deepLink).
    Replace('{{IMG_REL}}', ($imgRelPath -replace '^\./', '')).
    Replace('{{SUMMARY}}', $Summary).
    Replace('{{CHECKNOTE}}', $CheckNote).
    Replace('{{BENEFIT}}', $BenefitBadge).
    Replace('{{PRICE}}', $cleanPrice).
    Replace('{{PLATFORM_LABEL}}', $platformLabelMap[$Platform])
  [System.IO.File]::WriteAllText($draftPath, $draftContent, $utf8NoBom)
  Write-Host "✅ 스레드 홍보 초안 생성 완료: threads-drafts/$Id-$Slug.md"

  # 5. -Push 옵션 시: 작업트리 오염·원격 선행 검사 + 명시적 스테이징 + 안전 푸시
  if ($Push) {
    Write-Host "🔒 안전 푸시 사전 점검 중..."
    $gitImgRel = ($imgRelPath -replace '^\./', '')
    $allowedSet = @("items.json", $gitImgRel)

    $porcelain = @(& git -C $RepoRoot status --porcelain)
    if ($LASTEXITCODE -ne 0) { throw "git status 실패" }
    $unexpected = @()
    foreach ($line in $porcelain) {
      if ([string]::IsNullOrWhiteSpace($line)) { continue }
      $fPath = $line.Substring(3).Trim().Trim('"')
      if ($allowedSet -notcontains $fPath) {
        $unexpected += $fPath
      }
    }
    if ($unexpected.Count -gt 0) {
      throw "작업 트리에 관련 없는 변경 파일이 있어 푸시를 중단합니다: $($unexpected -join ', ')"
    }

    Invoke-GitStrict @("fetch", "origin", "main")
    $aheadRaw = (& git -C $RepoRoot rev-list --count "HEAD..origin/main").Trim()
    if ($LASTEXITCODE -ne 0) { throw "원격 커밋 비교 실패" }
    if ([int]$aheadRaw -gt 0) {
      throw "원격 저장소(origin/main)가 $aheadRaw 건 앞서 있습니다. 먼저 동기화 후 다시 시도해 주세요."
    }

    Invoke-GitStrict @("add", "--", "items.json")
    if ($gitImgRel -and (Test-Path $imgAbsPath)) {
      Invoke-GitStrict @("add", "--", $gitImgRel)
    }

    & git -C $RepoRoot diff --cached --quiet
    if ($LASTEXITCODE -eq 0) {
      Write-Host "ℹ️ 변경된 파일이 없어 커밋을 건너뜁니다."
    } else {
      Invoke-GitStrict @("commit", "-m", "Update item #$Id ($Slug) [$Status] - $isoDate")
      Invoke-GitStrict @("push", "origin", "main")
      $hash = (& git -C $RepoRoot rev-parse --short HEAD).Trim()
      Write-Host "🚀 GitHub Pages 안전 배포 완료! (커밋 $hash)"
    }
  }
  $runOk = $true
} catch {
  $runError = $_.Exception.Message
  Restore-Rollback
  throw
} finally {
  $stopwatch.Stop()
  try {
    $logEntry = [ordered]@{
      ts     = ([System.TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, "Korea Standard Time")).ToString("yyyy-MM-ddTHH:mm:ss+09:00")
      id     = $Id
      slug   = $Slug
      status = $Status
      push   = [bool]$Push
      ok     = $runOk
      ms     = $stopwatch.ElapsedMilliseconds
      error  = $runError
    } | ConvertTo-Json -Compress
    $utf8NoBomLog = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::AppendAllText($RunLogPath, $logEntry + "`n", $utf8NoBomLog)
  } catch { }
  if ($tempJsonPath -and (Test-Path $tempJsonPath)) {
    Remove-Item $tempJsonPath -Force -ErrorAction SilentlyContinue
  }
}
