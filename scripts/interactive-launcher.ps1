<#
.SYNOPSIS
  바탕화면 원클릭 실행파일(해봄로그_상품등록.bat)에서 호출되는 대화형 메뉴 스크립트
#>
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ItemsJsonPath = Join-Path $RepoRoot "items.json"

function Read-WithDefault([string]$Prompt, [string]$DefaultValue = "") {
  if ($DefaultValue) {
    $val = Read-Host "$Prompt [기본값: $DefaultValue]"
    if ([string]::IsNullOrWhiteSpace($val)) { return $DefaultValue }
    return $val.Trim()
  } else {
    $val = Read-Host $Prompt
    return $val.Trim()
  }
}

function Get-NextSuggestedId {
  try {
    $data = Get-Content -Raw -Encoding UTF8 $ItemsJsonPath | ConvertFrom-Json
    # 첫 번째 샘플 항목 ID 우선 추천 (05, 06 등), 없으면 최대 번호 + 1
    foreach ($it in $data.items) {
      $isSample = ($it.sample -eq $true) -or ($it.title -like "[샘플]*") -or ($it.url -like "*#replace-with-*")
      if ($isSample) { return [string]$it.id }
    }
    $maxNum = 0
    foreach ($it in $data.items) {
      $n = 0
      if ([int]::TryParse([string]$it.id, [ref]$n) -and $n -gt $maxNum) { $maxNum = $n }
    }
    return "{0:D2}" -f ($maxNum + 1)
  } catch {
    return "05"
  }
}

Clear-Host
Write-Host "==================================================" -ForegroundColor Green
Write-Host "   해봄로그 (haebom-log.github.io) 원클릭 자동화" -ForegroundColor Green
Write-Host "==================================================" -ForegroundColor Green
Write-Host ""
Write-Host "  [1] 새 상품 등록 (스펙카드 PNG + items.json + 스레드 초안 + 배포)"
Write-Host "  [2] 전체 사이트 자동 검수만 실행 (items.json · 이미지 · 위젯 점검)"
Write-Host "  [3] 스레드 초안 폴더 열기 (threads-drafts)"
Write-Host "  [0] 종료"
Write-Host ""
$choice = Read-Host "원하는 번호를 입력하고 Enter를 누르세요 (1/2/3/0)"

if ($choice -eq "0" -or [string]::IsNullOrWhiteSpace($choice)) {
  exit 0
}

if ($choice -eq "2") {
  Write-Host ""
  Push-Location $RepoRoot
  node scripts/validate-site.mjs
  Pop-Location
  exit 0
}

if ($choice -eq "3") {
  $draftsDir = Join-Path $RepoRoot "threads-drafts"
  New-Item -ItemType Directory -Force -Path $draftsDir | Out-Null
  Start-Process explorer.exe $draftsDir
  Write-Host "✅ 스레드 초안 폴더를 열었습니다: $draftsDir" -ForegroundColor Green
  exit 0
}

if ($choice -ne "1") {
  Write-Host "올바른 번호(1/2/3/0)를 선택해 주세요." -ForegroundColor Yellow
  exit 1
}

Write-Host ""
Write-Host "--- 새 상품 정보를 순서대로 입력해 주세요 (괄호 안 기본값은 그냥 Enter) ---" -ForegroundColor Cyan
Write-Host ""

$suggestedId = Get-NextSuggestedId
$id = Read-WithDefault "1) 상품 번호 (예: 05)" $suggestedId
$slug = Read-WithDefault "2) 영문 파일명 슬러그 (예: monitor-bar)" "item-$id"
$title = Read-WithDefault "3) 상품명 (필수)"
if (-not $title) { throw "상품명은 필수입니다." }

$summary = Read-WithDefault "4) 한 줄 요약 (필수)"
if (-not $summary) { $summary = $title }

$checkNote = Read-WithDefault "5) 체크 포인트·주의사항 (예: 무게/전원/호불호)" $summary
$priceInfo = Read-WithDefault "6) 가격 표기 (예: 약 29,900원 — '변동 가능'은 자동 부착)"
if (-not $priceInfo) { throw "가격 표기는 필수입니다." }

$platform = Read-WithDefault "7) 플랫폼 (coupang / toss / naver)" "coupang"
$defaultBenefit = if ($platform -eq "coupang") { "로켓배송" } else { "무료배송" }
$benefitBadge = Read-WithDefault "8) 배송/혜택 배지" $defaultBenefit
$badge = Read-WithDefault "9) 상품 배지 (예: 추천 픽, 가성비 픽)" "추천 픽"
$tagsRaw = Read-WithDefault "10) 태그 쉼표 구분 (예: 책상장비,IT기기,추천템)" "책상장비,IT기기,추천템"
$tags = $tagsRaw.Split(",") | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }

$url = Read-WithDefault "11) 제휴 단축 링크 URL (필수, https://...)"
if (-not $url) { throw "제휴 단축 링크 URL은 필수입니다." }

Write-Host "12) 쿠팡 공식 120x240 <iframe> 위젯 코드 (없으면 그냥 Enter):" -ForegroundColor Yellow
$widgetHtml = (Read-Host).Trim()

Write-Host ""
Write-Host "--- 스펙 카드(1080x1080 PNG) 핵심 3칸 입력 (그냥 Enter 시 기본값) ---" -ForegroundColor Cyan
$brandTag = Read-WithDefault "  상단 영문 라벨 (예: LOGITECH · DESK)" "HAEBOM PICK"
$spec1T = Read-WithDefault "  스펙1 큰글씨 (예: 415g)" "핵심 1"
$spec1S = Read-WithDefault "  스펙1 설명   (예: 초경량)" "실사용 추천"
$spec2T = Read-WithDefault "  스펙2 큰글씨 (예: 3대 전환)" "핵심 2"
$spec2S = Read-WithDefault "  스펙2 설명   (예: 블루투스)" "편의성"
$spec3T = Read-WithDefault "  스펙3 큰글씨 (예: 저소음)" "핵심 3"
$spec3S = Read-WithDefault "  스펙3 설명   (예: 작업 추천)" "가성비"

Write-Host ""
$doPushInput = Read-WithDefault "지금 바로 GitHub Pages에 커밋·푸시할까요? (y / n)" "y"
$doPush = ($doPushInput -match '^(y|Y|yes|YES|ㅇ)$')

Write-Host ""
Write-Host "🚀 자동 등록을 시작합니다..." -ForegroundColor Green

$addScript = Join-Path $PSScriptRoot "add-item.ps1"
$params = @{
  Id           = $id
  Slug         = $slug
  Title        = $title
  Summary      = $summary
  CheckNote    = $checkNote
  BenefitBadge = $benefitBadge
  PriceInfo    = $priceInfo
  Platform     = $platform
  Tags         = $tags
  Badge        = $badge
  Url          = $url
  WidgetHtml   = $widgetHtml
  BrandTag     = $brandTag
  Spec1Title   = $spec1T
  Spec1Sub     = $spec1S
  Spec2Title   = $spec2T
  Spec2Sub     = $spec2S
  Spec3Title   = $spec3T
  Spec3Sub     = $spec3S
}
if ($doPush) { $params.Push = $true }

& $addScript @params

Write-Host ""
Write-Host "🎉 모든 작업이 완료되었습니다!" -ForegroundColor Green
Write-Host "  - 해봄로그: https://haebom-log.github.io/"
Write-Host "  - 딥링크  : https://haebom-log.github.io/?q=$id"
Write-Host "  - 스레드 초안: threads-drafts\$id-$slug.md"
