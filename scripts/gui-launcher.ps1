<#
.SYNOPSIS
  해봄로그(haebom-log.github.io) 원클릭 상품 등록·수정 GUI 앱 (v2, Windows Forms 무설치)
  - 기존 상품 불러오기 (가격·확인일·텍스트 10초 갱신 + 기존 썸네일 유지)
  - 새 상품 등록 (1080x1080 스펙 카드 자동 생성 또는 직접 만든 이미지 변환)
  - 자동 검수 · 스레드 초안 · GitHub Pages 원클릭 배포
#>
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$RepoRoot      = Split-Path -Parent $PSScriptRoot
$ItemsJsonPath = Join-Path $RepoRoot "items.json"
$AddScriptPath = Join-Path $PSScriptRoot "add-item.ps1"
$DraftsDir     = Join-Path $RepoRoot "threads-drafts"
$AssetsDir     = Join-Path $RepoRoot "assets\items"

$script:LoadedItems = @()
$script:CurrentExistingImage = ""

function Load-ItemsData {
  try {
    $raw = [System.IO.File]::ReadAllText($ItemsJsonPath, [System.Text.Encoding]::UTF8)
    $data = $raw | ConvertFrom-Json
    return $data.items
  } catch {
    return @()
  }
}

function Get-NextSuggestedId {
  $items = Load-ItemsData
  foreach ($it in $items) {
    $isSample = ($it.sample -eq $true) -or ($it.title -like "[샘플]*") -or ($it.url -like "*#replace-with-*")
    if ($isSample) { return [string]$it.id }
  }
  $maxNum = 0
  foreach ($it in $items) {
    $n = 0
    if ([int]::TryParse([string]$it.id, [ref]$n) -and $n -gt $maxNum) { $maxNum = $n }
  }
  return "{0:D2}" -f ($maxNum + 1)
}

# Colors (해봄로그 패밀리 룩)
$colBg     = [System.Drawing.ColorTranslator]::FromHtml('#FAF8F3')
$colCard   = [System.Drawing.Color]::White
$colGreen  = [System.Drawing.ColorTranslator]::FromHtml('#1E4637')
$colSoft   = [System.Drawing.ColorTranslator]::FromHtml('#F1ECE1')
$colInk    = [System.Drawing.ColorTranslator]::FromHtml('#17231D')

$fontTitle = New-Object System.Drawing.Font('맑은 고딕', 14, [System.Drawing.FontStyle]::Bold)
$fontSub   = New-Object System.Drawing.Font('맑은 고딕', 9, [System.Drawing.FontStyle]::Regular)
$fontLbl   = New-Object System.Drawing.Font('맑은 고딕', 9, [System.Drawing.FontStyle]::Bold)
$fontIn    = New-Object System.Drawing.Font('맑은 고딕', 9.5, [System.Drawing.FontStyle]::Regular)
$fontBtn   = New-Object System.Drawing.Font('맑은 고딕', 9.5, [System.Drawing.FontStyle]::Bold)
$fontLog   = New-Object System.Drawing.Font('Consolas', 9, [System.Drawing.FontStyle]::Regular)

# Main Form
$form = New-Object System.Windows.Forms.Form
$form.Text = "해봄로그 원클릭 상품 등록 · 수정기 (v2)"
$form.Size = New-Object System.Drawing.Size(760, 880)
$form.MinimumSize = New-Object System.Drawing.Size(760, 800)
$form.StartPosition = "CenterScreen"
$form.BackColor = $colBg
$form.ForeColor = $colInk
$form.AutoScroll = $true

# Header Panel
$hdr = New-Object System.Windows.Forms.Panel
$hdr.Location = New-Object System.Drawing.Point(0, 0)
$hdr.Size = New-Object System.Drawing.Size(744, 68)
$hdr.BackColor = $colGreen
$form.Controls.Add($hdr)

$lblHdr = New-Object System.Windows.Forms.Label
$lblHdr.Text = "해봄로그 상품 등록 · 수정 · 자동 배포"
$lblHdr.Font = $fontTitle
$lblHdr.ForeColor = [System.Drawing.Color]::White
$lblHdr.AutoSize = $true
$lblHdr.Location = New-Object System.Drawing.Point(20, 12)
$hdr.Controls.Add($lblHdr)

$lblHdrSub = New-Object System.Windows.Forms.Label
$lblHdrSub.Text = "새 상품 등록 · 기존 상품 가격/확인일 10초 갱신 · 자동 검수 · 롤백 보호 · GitHub Pages 배포"
$lblHdrSub.Font = $fontSub
$lblHdrSub.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#D8E5DF')
$lblHdrSub.AutoSize = $true
$lblHdrSub.Location = New-Object System.Drawing.Point(22, 41)
$hdr.Controls.Add($lblHdrSub)

function New-Lbl([string]$text, [int]$x, [int]$y) {
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $text
  $l.Font = $fontLbl
  $l.ForeColor = $colInk
  $l.AutoSize = $true
  $l.Location = New-Object System.Drawing.Point($x, $y)
  $form.Controls.Add($l)
  return $l
}

function New-Box([int]$x, [int]$y, [int]$w, [string]$default = "", [bool]$multiline = $false, [int]$h = 26) {
  $tb = New-Object System.Windows.Forms.TextBox
  $tb.Font = $fontIn
  $tb.Location = New-Object System.Drawing.Point($x, $y)
  $tb.Size = New-Object System.Drawing.Size($w, $h)
  $tb.Text = $default
  $tb.Multiline = $multiline
  $tb.BackColor = $colCard
  $form.Controls.Add($tb)
  return $tb
}

# Row 0: Existing Item Loader Bar (10-second price/date update)
$y = 80
New-Lbl "기존 상품 불러오기 (가격 · 확인일 · 문구만 10초 수정)" 20 $y
$cbExisting = New-Object System.Windows.Forms.ComboBox
$cbExisting.Font = $fontIn
$cbExisting.DropDownStyle = "DropDownList"
$cbExisting.Location = New-Object System.Drawing.Point(20, ($y + 22))
$cbExisting.Size = New-Object System.Drawing.Size(570, 26)
$form.Controls.Add($cbExisting)

$btnLoadItem = New-Object System.Windows.Forms.Button
$btnLoadItem.Text = "불러오기"
$btnLoadItem.Font = $fontBtn
$btnLoadItem.Location = New-Object System.Drawing.Point(600, ($y + 20))
$btnLoadItem.Size = New-Object System.Drawing.Size(120, 28)
$btnLoadItem.BackColor = $colSoft
$btnLoadItem.FlatStyle = "Flat"
$form.Controls.Add($btnLoadItem)

$y += 58
# Row 1: ID / Slug / Platform / Price / Benefit
New-Lbl "번호 (ID)" 20 $y
$tbId = New-Box 20 ($y + 20) 70 (Get-NextSuggestedId)

New-Lbl "영문 슬러그 (파일명)" 104 $y
$tbSlug = New-Box 104 ($y + 20) 150 ("item-" + $tbId.Text)

New-Lbl "플랫폼" 268 $y
$cbPlatform = New-Object System.Windows.Forms.ComboBox
$cbPlatform.Font = $fontIn
$cbPlatform.DropDownStyle = "DropDownList"
$cbPlatform.Location = New-Object System.Drawing.Point(268, ($y + 20))
$cbPlatform.Size = New-Object System.Drawing.Size(120, 26)
[void]$cbPlatform.Items.AddRange(@("coupang", "toss", "naver"))
$cbPlatform.SelectedIndex = 0
$form.Controls.Add($cbPlatform)

New-Lbl "가격 (변동 가능 자동 부착)" 402 $y
$tbPrice = New-Box 402 ($y + 20) 155 "약 29,900원"

New-Lbl "배송/혜택 배지" 570 $y
$tbBenefit = New-Box 570 ($y + 20) 150 "로켓배송"

$y += 56
# Row 2: Title & Badge
New-Lbl "상품명 (필수)" 20 $y
$tbTitle = New-Box 20 ($y + 20) 535 ""

New-Lbl "상품 배지" 570 $y
$tbBadge = New-Box 570 ($y + 20) 150 "추천 픽"

$y += 56
# Row 3: Summary
New-Lbl "한 줄 요약 (필수)" 20 $y
$tbSummary = New-Box 20 ($y + 20) 700 ""

$y += 56
# Row 4: CheckNote
New-Lbl "체크 포인트 · 주의사항 (무게/전원/호불호 등)" 20 $y
$tbCheck = New-Box 20 ($y + 20) 700 ""

$y += 56
# Row 5: Tags & BrandTag
New-Lbl "태그 (쉼표로 구분)" 20 $y
$tbTags = New-Box 20 ($y + 20) 340 "책상장비,IT기기,추천템"

New-Lbl "카드 상단 영문 라벨" 376 $y
$tbBrandTag = New-Box 376 ($y + 20) 344 "HAEBOM PICK"

$y += 56
# Row 6: Affiliate URL
New-Lbl "제휴 단축 링크 URL (필수, https://...)" 20 $y
$tbUrl = New-Box 20 ($y + 20) 700 ""

$y += 56
# Row 7: Coupang Widget iframe
New-Lbl "쿠팡 공식 120×240 <iframe> 위젯 코드 (없으면 비워두기)" 20 $y
$tbWidget = New-Box 20 ($y + 20) 700 "" $true 44

$y += 74
# Row 8: 3 Spec Boxes
New-Lbl "스펙 카드 3칸 (자동 PNG 생성 시 사용)" 20 $y
$tbS1T = New-Box 20  ($y + 20) 105 "핵심 1"
$tbS1S = New-Box 130 ($y + 20) 115 "실사용 추천"
$tbS2T = New-Box 258 ($y + 20) 105 "핵심 2"
$tbS2S = New-Box 368 ($y + 20) 115 "편의성"
$tbS3T = New-Box 496 ($y + 20) 105 "핵심 3"
$tbS3S = New-Box 606 ($y + 20) 114 "가성비"

$y += 56
# Row 9: Image Mode Checkboxes (Keep existing OR Custom image OR Auto-generate)
$chkKeepExistingImg = New-Object System.Windows.Forms.CheckBox
$chkKeepExistingImg.Text = "기존 이미지 유지 (가격 · 확인일 · 문구만 빠르게 수정할 때 체크)"
$chkKeepExistingImg.Font = $fontLbl
$chkKeepExistingImg.AutoSize = $true
$chkKeepExistingImg.Location = New-Object System.Drawing.Point(20, $y)
$form.Controls.Add($chkKeepExistingImg)

$y += 26
$chkCustomImg = New-Object System.Windows.Forms.CheckBox
$chkCustomImg.Text = "직접 만든 새 이미지 파일 선택 (둘 다 해제 시 1080×1080 PNG 자동 생성)"
$chkCustomImg.Font = $fontLbl
$chkCustomImg.AutoSize = $true
$chkCustomImg.Location = New-Object System.Drawing.Point(20, $y)
$form.Controls.Add($chkCustomImg)

$tbCustomImg = New-Box 20 ($y + 22) 580 ""
$tbCustomImg.Enabled = $false

$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Text = "파일 선택..."
$btnBrowse.Font = $fontBtn
$btnBrowse.Location = New-Object System.Drawing.Point(610, ($y + 20))
$btnBrowse.Size = New-Object System.Drawing.Size(110, 28)
$btnBrowse.BackColor = $colSoft
$btnBrowse.FlatStyle = "Flat"
$btnBrowse.Enabled = $false
$form.Controls.Add($btnBrowse)

$chkKeepExistingImg.Add_CheckedChanged({
  if ($chkKeepExistingImg.Checked) { $chkCustomImg.Checked = $false }
})

$chkCustomImg.Add_CheckedChanged({
  if ($chkCustomImg.Checked) { $chkKeepExistingImg.Checked = $false }
  $tbCustomImg.Enabled = $chkCustomImg.Checked
  $btnBrowse.Enabled   = $chkCustomImg.Checked
})

$btnBrowse.Add_Click({
  $ofd = New-Object System.Windows.Forms.OpenFileDialog
  $ofd.Filter = "이미지 파일 (*.png;*.jpg;*.jpeg;*.webp)|*.png;*.jpg;*.jpeg;*.webp"
  if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
    $tbCustomImg.Text = $ofd.FileName
  }
})

$y += 58
$chkPush = New-Object System.Windows.Forms.CheckBox
$chkPush.Text = "저장 후 바로 GitHub Pages에 커밋 · 푸시 (즉시 배포)"
$chkPush.Font = $fontLbl
$chkPush.AutoSize = $true
$chkPush.Checked = $true
$chkPush.Location = New-Object System.Drawing.Point(20, $y)
$form.Controls.Add($chkPush)

$y += 32
# Action Buttons Row
$btnRun = New-Object System.Windows.Forms.Button
$btnRun.Text = "저장 + 배포 실행"
$btnRun.Font = $fontBtn
$btnRun.Location = New-Object System.Drawing.Point(20, $y)
$btnRun.Size = New-Object System.Drawing.Size(220, 40)
$btnRun.BackColor = $colGreen
$btnRun.ForeColor = [System.Drawing.Color]::White
$btnRun.FlatStyle = "Flat"
$form.Controls.Add($btnRun)

$btnValidate = New-Object System.Windows.Forms.Button
$btnValidate.Text = "전체 자동 검수"
$btnValidate.Font = $fontBtn
$btnValidate.Location = New-Object System.Drawing.Point(252, $y)
$btnValidate.Size = New-Object System.Drawing.Size(145, 40)
$btnValidate.BackColor = $colCard
$btnValidate.FlatStyle = "Flat"
$form.Controls.Add($btnValidate)

$btnDrafts = New-Object System.Windows.Forms.Button
$btnDrafts.Text = "스레드 초안 폴더"
$btnDrafts.Font = $fontBtn
$btnDrafts.Location = New-Object System.Drawing.Point(409, $y)
$btnDrafts.Size = New-Object System.Drawing.Size(150, 40)
$btnDrafts.BackColor = $colCard
$btnDrafts.FlatStyle = "Flat"
$form.Controls.Add($btnDrafts)

$btnSite = New-Object System.Windows.Forms.Button
$btnSite.Text = "해봄로그 열기"
$btnSite.Font = $fontBtn
$btnSite.Location = New-Object System.Drawing.Point(571, $y)
$btnSite.Size = New-Object System.Drawing.Size(149, 40)
$btnSite.BackColor = $colCard
$btnSite.FlatStyle = "Flat"
$form.Controls.Add($btnSite)

$y += 50
# Live Output Log Box
New-Lbl "실행 결과 로그" 20 $y
$tbLog = New-Box 20 ($y + 20) 700 "준비 완료. 새 상품을 입력하거나 상단에서 기존 상품을 불러와 10초 만에 가격·확인일을 갱신할 수 있습니다." $true 88
$tbLog.Font = $fontLog
$tbLog.ReadOnly = $true
$tbLog.ScrollBars = "Vertical"
$tbLog.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#17231D')
$tbLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#EAF4EE')

function Append-Log([string]$msg) {
  $tbLog.AppendText("`r`n" + $msg)
  $tbLog.SelectionStart = $tbLog.Text.Length
  $tbLog.ScrollToCaret()
  [System.Windows.Forms.Application]::DoEvents()
}

function Refresh-ExistingDropdown {
  $script:LoadedItems = @(Load-ItemsData)
  $cbExisting.Items.Clear()
  [void]$cbExisting.Items.Add("[새 상품 입력 모드]")
  foreach ($it in $script:LoadedItems) {
    $tag = if (($it.title -like "[샘플]*") -or ($it.url -like "*#replace-with-*")) { "샘플" } else { $it.updatedAt }
    [void]$cbExisting.Items.Add("$($it.id) · $($it.title) [$tag]")
  }
  $cbExisting.SelectedIndex = 0
}

function Load-SelectedItem {
  $idx = $cbExisting.SelectedIndex
  if ($idx -le 0) {
    $nextId = Get-NextSuggestedId
    $tbId.Text = $nextId
    $tbSlug.Text = "item-$nextId"
    $cbPlatform.SelectedIndex = 0
    $tbPrice.Text = "약 29,900원"
    $tbBenefit.Text = "로켓배송"
    $tbTitle.Text = ""
    $tbBadge.Text = "추천 픽"
    $tbSummary.Text = ""
    $tbCheck.Text = ""
    $tbTags.Text = "책상장비,IT기기,추천템"
    $tbUrl.Text = ""
    $tbWidget.Text = ""
    $script:CurrentExistingImage = ""
    $chkKeepExistingImg.Checked = $false
    Append-Log "🆕 새 상품 입력 모드로 전환했습니다. (추천 번호: $nextId)"
    return
  }

  $item = $script:LoadedItems[$idx - 1]
  if (-not $item) { return }

  $tbId.Text = [string]$item.id
  $imgStr = [string]$item.image
  $script:CurrentExistingImage = $imgStr
  if ($imgStr -match '/([^/]+)\.png$') {
    $fn = $Matches[1]
    $tbSlug.Text = ($fn -replace "^$([regex]::Escape([string]$item.id))-", "")
  } else {
    $tbSlug.Text = "item-$($item.id)"
  }

  $pIdx = $cbPlatform.Items.IndexOf([string]$item.platform)
  $cbPlatform.SelectedIndex = if ($pIdx -ge 0) { $pIdx } else { 0 }

  $tbPrice.Text   = [string]$item.priceInfo
  $tbBenefit.Text = [string]$item.benefitBadge
  $tbTitle.Text   = [string]$item.title
  $tbBadge.Text   = [string]$item.badge
  $tbSummary.Text = [string]$item.summary
  $tbCheck.Text   = [string]$item.checkNote
  $tbTags.Text    = if ($item.tags) { ($item.tags -join ",") } else { "" }
  $tbUrl.Text     = [string]$item.url
  $tbWidget.Text  = [string]$item.widgetHtml

  $chkKeepExistingImg.Checked = [bool]($imgStr.Trim())
  $chkCustomImg.Checked = $false
  Append-Log "📥 #$($item.id) '$($item.title)' 불러오기 완료! (기존 이미지 유지 자동 체크됨)"
}

Refresh-ExistingDropdown
$btnLoadItem.Add_Click({ Load-SelectedItem })

# Button Handlers
$btnDrafts.Add_Click({
  New-Item -ItemType Directory -Force -Path $DraftsDir | Out-Null
  Start-Process explorer.exe $DraftsDir
  Append-Log "📂 스레드 초안 폴더 열기: $DraftsDir"
})

$btnSite.Add_Click({
  Start-Process "https://haebom-log.github.io/"
})

$btnValidate.Add_Click({
  $tbLog.Text = "🔍 전체 자동 검수 실행 중..."
  [System.Windows.Forms.Application]::DoEvents()
  try {
    Push-Location $RepoRoot
    $out = (& node scripts/validate-site.mjs 2>&1) | Out-String
    Pop-Location
    Append-Log $out.Trim()
  } catch {
    Append-Log "❌ 오류: $($_.Exception.Message)"
  }
})

$btnRun.Add_Click({
  $id      = $tbId.Text.Trim()
  $slug    = $tbSlug.Text.Trim()
  $title   = $tbTitle.Text.Trim()
  $summary = $tbSummary.Text.Trim()
  $check   = $tbCheck.Text.Trim()
  $price   = $tbPrice.Text.Trim()
  $url     = $tbUrl.Text.Trim()

  if (-not $id -or -not $slug -or -not $title -or -not $price -or -not $url) {
    [System.Windows.Forms.MessageBox]::Show(
      "필수 항목(번호, 슬러그, 상품명, 가격, 제휴 URL)을 입력해 주세요.",
      "입력 확인",
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Warning
    ) | Out-Null
    return
  }
  if (-not $summary) { $summary = $title }
  if (-not $check)   { $check = $summary }

  $btnRun.Enabled = $false
  $tbLog.Text = "🚀 #$id ($title) 처리 시작..."
  [System.Windows.Forms.Application]::DoEvents()

  try {
    $skipImg = $false
    $existingImgArg = ""

    if ($chkKeepExistingImg.Checked) {
      $skipImg = $true
      $existingImgArg = $script:CurrentExistingImage
      Append-Log "🖼️ 기존 이미지 유지: $existingImgArg"
    } elseif ($chkCustomImg.Checked -and $tbCustomImg.Text.Trim()) {
      $srcImg = $tbCustomImg.Text.Trim()
      if (-not (Test-Path $srcImg)) { throw "선택한 이미지 파일을 찾을 수 없습니다: $srcImg" }
      New-Item -ItemType Directory -Force -Path $AssetsDir | Out-Null
      $destPng = Join-Path $AssetsDir "$id-$slug.png"
      Add-Type -AssemblyName PresentationCore
      $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create((New-Object System.Uri($srcImg)), [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
      $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
      $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($dec.Frames[0]))
      $fs = [System.IO.File]::Open($destPng, [System.IO.FileMode]::Create)
      $enc.Save($fs); $fs.Close()
      $skipImg = $true
      $existingImgArg = "./assets/items/$id-$slug.png"
      Append-Log "✅ 사용자 이미지 변환·저장 완료: $existingImgArg"
    }

    $tags = $tbTags.Text.Split(",") | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
    if (-not $tags) { $tags = @("책상장비", "추천템") }

    $params = @{
      Id           = $id
      Slug         = $slug
      Title        = $title
      Summary      = $summary
      CheckNote    = $check
      BenefitBadge = $tbBenefit.Text.Trim()
      PriceInfo    = $price
      Platform     = [string]$cbPlatform.SelectedItem
      Tags         = $tags
      Badge        = $tbBadge.Text.Trim()
      Url          = $url
      WidgetHtml   = $tbWidget.Text.Trim()
      BrandTag     = $tbBrandTag.Text.Trim()
      Spec1Title   = $tbS1T.Text.Trim()
      Spec1Sub     = $tbS1S.Text.Trim()
      Spec2Title   = $tbS2T.Text.Trim()
      Spec2Sub     = $tbS2S.Text.Trim()
      Spec3Title   = $tbS3T.Text.Trim()
      Spec3Sub     = $tbS3S.Text.Trim()
    }
    if ($skipImg)          { $params.SkipImage = $true }
    if ($existingImgArg)   { $params.ExistingImage = $existingImgArg }
    if ($chkPush.Checked)  { $params.Push = $true }

    $res = (& $AddScriptPath @params 2>&1) | Out-String
    Append-Log $res.Trim()
    Append-Log "🎉 완료! 딥링크: https://haebom-log.github.io/?q=$id"

    Refresh-ExistingDropdown

    [System.Windows.Forms.MessageBox]::Show(
      "#$id 상품 저장이 완료되었습니다!`n`n딥링크: https://haebom-log.github.io/?q=$id`n스레드 초안: threads-drafts\$id-$slug.md",
      "완료",
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Information
    ) | Out-Null
  } catch {
    Append-Log "❌ 오류 발생 (자동 롤백 완료): $($_.Exception.Message)"
    [System.Windows.Forms.MessageBox]::Show(
      "오류가 발생해 변경 사항을 자동 복구했습니다.`n`n$($_.Exception.Message)",
      "오류",
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
  } finally {
    $btnRun.Enabled = $true
  }
})

[void]$form.ShowDialog()
