<#
.SYNOPSIS
  해봄로그(haebom-log.github.io) 원클릭 상품 등록 · 수정 · 미리보기 안전 배포 GUI (v3)
  - 저장 -> [배포 전 미리보기 창(이미지 + 변경 파일 + items.json diff)] -> 확정 안전 푸시
  - 기존 상품 불러오기 + 14일 경과 재확인 큐(오래된 순 목록)
  - 삭제 대신 status(active / hidden / soldout) 관리
  - 작업트리 오염·원격 선행 감지 시 안전 중단 + 명시적 스테이징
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
    return @($data.items)
  } catch {
    return @()
  }
}

function Is-SampleItem($it) {
  if (-not $it) { return $true }
  return ($it.sample -eq $true) -or ($it.title -like "[샘플]*") -or ($it.url -like "*#replace-with-*")
}

function Get-NextSuggestedId {
  $items = Load-ItemsData
  foreach ($it in $items) {
    if (Is-SampleItem $it) { return [string]$it.id }
  }
  $maxNum = 0
  foreach ($it in $items) {
    $n = 0
    if ([int]::TryParse([string]$it.id, [ref]$n) -and $n -gt $maxNum) { $maxNum = $n }
  }
  return "{0:D2}" -f ($maxNum + 1)
}

function Invoke-GitStrict([string[]]$GitArgs) {
  $out = (& git -C $RepoRoot @GitArgs 2>&1) | Out-String
  if ($LASTEXITCODE -ne 0) {
    throw "git 명령 실패 (exit $LASTEXITCODE): git $($GitArgs -join ' ')`n$out"
  }
  return $out.Trim()
}

# Colors
$colBg     = [System.Drawing.ColorTranslator]::FromHtml('#FAF8F3')
$colCard   = [System.Drawing.Color]::White
$colGreen  = [System.Drawing.ColorTranslator]::FromHtml('#1E4637')
$colSoft   = [System.Drawing.ColorTranslator]::FromHtml('#F1ECE1')
$colAmber  = [System.Drawing.ColorTranslator]::FromHtml('#FBF3DD')
$colInk    = [System.Drawing.ColorTranslator]::FromHtml('#17231D')

$fontTitle = New-Object System.Drawing.Font('맑은 고딕', 14, [System.Drawing.FontStyle]::Bold)
$fontSub   = New-Object System.Drawing.Font('맑은 고딕', 9, [System.Drawing.FontStyle]::Regular)
$fontLbl   = New-Object System.Drawing.Font('맑은 고딕', 9, [System.Drawing.FontStyle]::Bold)
$fontIn    = New-Object System.Drawing.Font('맑은 고딕', 9.5, [System.Drawing.FontStyle]::Regular)
$fontBtn   = New-Object System.Drawing.Font('맑은 고딕', 9.5, [System.Drawing.FontStyle]::Bold)
$fontLog   = New-Object System.Drawing.Font('Consolas', 9, [System.Drawing.FontStyle]::Regular)

# Main Form
$form = New-Object System.Windows.Forms.Form
$form.Text = "해봄로그 원클릭 상품 관리기 (v3 · 미리보기 안전 배포)"
$form.Size = New-Object System.Drawing.Size(768, 880)
$form.MinimumSize = New-Object System.Drawing.Size(768, 800)
$form.StartPosition = "CenterScreen"
$form.BackColor = $colBg
$form.ForeColor = $colInk
$form.AutoScroll = $true

# Header Panel
$hdr = New-Object System.Windows.Forms.Panel
$hdr.Location = New-Object System.Drawing.Point(0, 0)
$hdr.Size = New-Object System.Drawing.Size(752, 68)
$hdr.BackColor = $colGreen
$form.Controls.Add($hdr)

$lblHdr = New-Object System.Windows.Forms.Label
$lblHdr.Text = "해봄로그 상품 관리 · 미리보기 안전 배포"
$lblHdr.Font = $fontTitle
$lblHdr.ForeColor = [System.Drawing.Color]::White
$lblHdr.AutoSize = $true
$lblHdr.Location = New-Object System.Drawing.Point(20, 12)
$hdr.Controls.Add($lblHdr)

$lblHdrSub = New-Object System.Windows.Forms.Label
$lblHdrSub.Text = "저장 -> 이미지·diff 미리보기 확인 -> 명시적 안전 푸시 · 재확인 큐 · status 숨김 관리"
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

# Row 0: Existing Item Loader + Recheck Queue Button
$y = 80
New-Lbl "기존 상품 불러오기 / 14일 경과 재확인 큐" 20 $y
$cbExisting = New-Object System.Windows.Forms.ComboBox
$cbExisting.Font = $fontIn
$cbExisting.DropDownStyle = "DropDownList"
$cbExisting.Location = New-Object System.Drawing.Point(20, ($y + 22))
$cbExisting.Size = New-Object System.Drawing.Size(446, 26)
$form.Controls.Add($cbExisting)

$btnLoadItem = New-Object System.Windows.Forms.Button
$btnLoadItem.Text = "불러오기"
$btnLoadItem.Font = $fontBtn
$btnLoadItem.Location = New-Object System.Drawing.Point(474, ($y + 20))
$btnLoadItem.Size = New-Object System.Drawing.Size(102, 28)
$btnLoadItem.BackColor = $colSoft
$btnLoadItem.FlatStyle = "Flat"
$form.Controls.Add($btnLoadItem)

$btnRecheckQueue = New-Object System.Windows.Forms.Button
$btnRecheckQueue.Text = "재확인 큐 (오래된 순)"
$btnRecheckQueue.Font = $fontBtn
$btnRecheckQueue.Location = New-Object System.Drawing.Point(584, ($y + 20))
$btnRecheckQueue.Size = New-Object System.Drawing.Size(144, 28)
$btnRecheckQueue.BackColor = $colAmber
$btnRecheckQueue.FlatStyle = "Flat"
$form.Controls.Add($btnRecheckQueue)

$y += 58
# Row 1: ID / Slug / Platform / Status / Price
New-Lbl "번호" 20 $y
$tbId = New-Box 20 ($y + 20) 58 (Get-NextSuggestedId)

New-Lbl "영문 슬러그" 88 $y
$tbSlug = New-Box 88 ($y + 20) 130 ("item-" + $tbId.Text)

New-Lbl "플랫폼" 228 $y
$cbPlatform = New-Object System.Windows.Forms.ComboBox
$cbPlatform.Font = $fontIn
$cbPlatform.DropDownStyle = "DropDownList"
$cbPlatform.Location = New-Object System.Drawing.Point(228, ($y + 20))
$cbPlatform.Size = New-Object System.Drawing.Size(105, 26)
[void]$cbPlatform.Items.AddRange(@("coupang", "toss", "naver"))
$cbPlatform.SelectedIndex = 0
$form.Controls.Add($cbPlatform)

New-Lbl "상태 (삭제 대신 숨김)" 343 $y
$cbStatus = New-Object System.Windows.Forms.ComboBox
$cbStatus.Font = $fontIn
$cbStatus.DropDownStyle = "DropDownList"
$cbStatus.Location = New-Object System.Drawing.Point(343, ($y + 20))
$cbStatus.Size = New-Object System.Drawing.Size(105, 26)
[void]$cbStatus.Items.AddRange(@("active", "hidden", "soldout"))
$cbStatus.SelectedIndex = 0
$form.Controls.Add($cbStatus)

New-Lbl "가격 (변동 가능 자동)" 458 $y
$tbPrice = New-Box 458 ($y + 20) 135 "약 29,900원"

New-Lbl "배송 배지" 603 $y
$tbBenefit = New-Box 603 ($y + 20) 125 "로켓배송"

$y += 56
# Row 2: Title & Badge
New-Lbl "상품명 (필수)" 20 $y
$tbTitle = New-Box 20 ($y + 20) 572 ""

New-Lbl "상품 배지" 603 $y
$tbBadge = New-Box 603 ($y + 20) 125 "추천 픽"

$y += 56
# Row 3: Summary
New-Lbl "한 줄 요약 (필수)" 20 $y
$tbSummary = New-Box 20 ($y + 20) 708 ""

$y += 56
# Row 4: CheckNote
New-Lbl "체크 포인트 · 주의사항 (무게/전원/호불호 등)" 20 $y
$tbCheck = New-Box 20 ($y + 20) 708 ""

$y += 56
# Row 5: Tags & BrandTag
New-Lbl "태그 (쉼표로 구분)" 20 $y
$tbTags = New-Box 20 ($y + 20) 346 "책상장비,IT기기,추천템"

New-Lbl "카드 상단 영문 라벨" 380 $y
$tbBrandTag = New-Box 380 ($y + 20) 348 "HAEBOM PICK"

$y += 56
# Row 6: Affiliate URL + Clipboard Auto-Classifier Button
New-Lbl "제휴 단축 링크 URL (필수, https://...)" 20 $y
$btnClipClassify = New-Object System.Windows.Forms.Button
$btnClipClassify.Text = "클립보드 자동 분류"
$btnClipClassify.Font = $fontBtn
$btnClipClassify.Location = New-Object System.Drawing.Point(568, ($y - 4))
$btnClipClassify.Size = New-Object System.Drawing.Size(160, 24)
$btnClipClassify.BackColor = $colAmber
$btnClipClassify.FlatStyle = "Flat"
$form.Controls.Add($btnClipClassify)
$tbUrl = New-Box 20 ($y + 22) 708 ""

$y += 56
# Row 7: Coupang Widget iframe
New-Lbl "쿠팡 공식 120×240 <iframe> 위젯 코드 (없으면 비워두기)" 20 $y
$tbWidget = New-Box 20 ($y + 20) 708 "" $true 44

$y += 74
# Row 8: 3 Spec Boxes
New-Lbl "스펙 카드 3칸 (자동 PNG 생성 시 사용)" 20 $y
$tbS1T = New-Box 20  ($y + 20) 106 "핵심 1"
$tbS1S = New-Box 131 ($y + 20) 118 "실사용 추천"
$tbS2T = New-Box 260 ($y + 20) 106 "핵심 2"
$tbS2S = New-Box 371 ($y + 20) 118 "편의성"
$tbS3T = New-Box 500 ($y + 20) 106 "핵심 3"
$tbS3S = New-Box 611 ($y + 20) 117 "가성비"

$y += 56
# Row 9: Image Mode Checkboxes
$chkKeepExistingImg = New-Object System.Windows.Forms.CheckBox
$chkKeepExistingImg.Text = "기존 이미지 유지 (가격 · 확인일 · 상태만 빠르게 수정할 때 체크)"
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

$tbCustomImg = New-Box 20 ($y + 22) 586 ""
$tbCustomImg.Enabled = $false

$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Text = "파일 선택..."
$btnBrowse.Font = $fontBtn
$btnBrowse.Location = New-Object System.Drawing.Point(616, ($y + 20))
$btnBrowse.Size = New-Object System.Drawing.Size(112, 28)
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

$y += 62
# Action Buttons Row (Preview -> Confirm -> Safe Push)
$btnRun = New-Object System.Windows.Forms.Button
$btnRun.Text = "저장 후 배포 미리보기 →"
$btnRun.Font = $fontBtn
$btnRun.Location = New-Object System.Drawing.Point(20, $y)
$btnRun.Size = New-Object System.Drawing.Size(230, 42)
$btnRun.BackColor = $colGreen
$btnRun.ForeColor = [System.Drawing.Color]::White
$btnRun.FlatStyle = "Flat"
$form.Controls.Add($btnRun)

$btnValidate = New-Object System.Windows.Forms.Button
$btnValidate.Text = "전체 자동 검수"
$btnValidate.Font = $fontBtn
$btnValidate.Location = New-Object System.Drawing.Point(262, $y)
$btnValidate.Size = New-Object System.Drawing.Size(145, 42)
$btnValidate.BackColor = $colCard
$btnValidate.FlatStyle = "Flat"
$form.Controls.Add($btnValidate)

$btnDrafts = New-Object System.Windows.Forms.Button
$btnDrafts.Text = "스레드 초안 폴더"
$btnDrafts.Font = $fontBtn
$btnDrafts.Location = New-Object System.Drawing.Point(419, $y)
$btnDrafts.Size = New-Object System.Drawing.Size(150, 42)
$btnDrafts.BackColor = $colCard
$btnDrafts.FlatStyle = "Flat"
$form.Controls.Add($btnDrafts)

$btnSite = New-Object System.Windows.Forms.Button
$btnSite.Text = "해봄로그 열기"
$btnSite.Font = $fontBtn
$btnSite.Location = New-Object System.Drawing.Point(581, $y)
$btnSite.Size = New-Object System.Drawing.Size(147, 42)
$btnSite.BackColor = $colCard
$btnSite.FlatStyle = "Flat"
$form.Controls.Add($btnSite)

$y += 52
# Live Output Log Box
New-Lbl "실행 결과 로그" 20 $y
$tbLog = New-Box 20 ($y + 20) 708 "준비 완료. [저장 후 배포 미리보기]를 누르면 이미지와 items.json 변경 내역을 눈으로 확인한 뒤 안전 푸시합니다." $true 94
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
    $st = if ($it.status) { [string]$it.status } elseif ($it.hidden -eq $true) { "hidden" } else { "active" }
    $chk = if ($it.lastCheckedAt) { [string]$it.lastCheckedAt } else { [string]$it.updatedAt }
    $tag = if (Is-SampleItem $it) { "샘플" } else { "$st · $chk" }
    [void]$cbExisting.Items.Add("$($it.id) · $($it.title) [$tag]")
  }
  $cbExisting.SelectedIndex = 0
}

function Load-ItemIntoForm($item) {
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

  $stVal = if ($item.status) { [string]$item.status } elseif ($item.hidden -eq $true) { "hidden" } else { "active" }
  $sIdx = $cbStatus.Items.IndexOf($stVal)
  $cbStatus.SelectedIndex = if ($sIdx -ge 0) { $sIdx } else { 0 }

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
  Append-Log "📥 #$($item.id) '$($item.title)' 불러오기 완료! (상태: $stVal, 기존 이미지 유지 자동 체크됨)"
}

function Load-SelectedItem {
  $idx = $cbExisting.SelectedIndex
  if ($idx -le 0) {
    $nextId = Get-NextSuggestedId
    $tbId.Text = $nextId
    $tbSlug.Text = "item-$nextId"
    $cbPlatform.SelectedIndex = 0
    $cbStatus.SelectedIndex = 0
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
  Load-ItemIntoForm $script:LoadedItems[$idx - 1]
}

# Recheck Queue Dialog (sorted oldest lastCheckedAt first)
function Show-RecheckQueueDialog {
  $items = @(Load-ItemsData | Where-Object { -not (Is-SampleItem $_) })
  $today = [System.TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, "Korea Standard Time").Date

  $rows = @()
  foreach ($it in $items) {
    $dtStr = if ($it.lastCheckedAt) { [string]$it.lastCheckedAt } else { [string]$it.updatedAt }
    $age = 999
    if ($dtStr -match '^\d{4}-\d{2}-\d{2}$') {
      $age = [math]::Max(0, [int]($today - [DateTime]::Parse($dtStr)).TotalDays)
    }
    $st = if ($it.status) { [string]$it.status } elseif ($it.hidden -eq $true) { "hidden" } else { "active" }
    $rows += [PSCustomObject]@{ Item = $it; Id = [string]$it.id; Title = [string]$it.title; Date = $dtStr; Age = $age; Status = $st }
  }
  $sortedRows = @($rows | Sort-Object -Property @{Expression="Age";Descending=$true}, @{Expression="Id";Ascending=$true})

  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = "재확인 큐 (확인일 오래된 순)"
  $dlg.Size = New-Object System.Drawing.Size(620, 420)
  $dlg.StartPosition = "CenterParent"
  $dlg.BackColor = $colBg

  $lbl = New-Object System.Windows.Forms.Label
  $lbl.Text = "14일 이상 경과한 상품이 맨 위에 표시됩니다. 항목을 선택하고 [폼으로 불러오기]를 누르세요."
  $lbl.Font = $fontLbl
  $lbl.AutoSize = $true
  $lbl.Location = New-Object System.Drawing.Point(16, 14)
  $dlg.Controls.Add($lbl)

  $lb = New-Object System.Windows.Forms.ListBox
  $lb.Font = $fontIn
  $lb.Location = New-Object System.Drawing.Point(16, 44)
  $lb.Size = New-Object System.Drawing.Size(572, 274)
  foreach ($r in $sortedRows) {
    $flag = if ($r.Age -ge 14) { "⚠️ 14일+ 경과" } else { "정상" }
    [void]$lb.Items.Add("#$($r.Id) [$($r.Age)일 경과 · $($r.Date) · $flag · $($r.Status)] $($r.Title)")
  }
  if ($lb.Items.Count -gt 0) { $lb.SelectedIndex = 0 }
  $dlg.Controls.Add($lb)

  $btnPick = New-Object System.Windows.Forms.Button
  $btnPick.Text = "선택한 상품 불러오기"
  $btnPick.Font = $fontBtn
  $btnPick.BackColor = $colGreen
  $btnPick.ForeColor = [System.Drawing.Color]::White
  $btnPick.FlatStyle = "Flat"
  $btnPick.Location = New-Object System.Drawing.Point(346, 330)
  $btnPick.Size = New-Object System.Drawing.Size(156, 36)
  $dlg.Controls.Add($btnPick)

  $btnClose = New-Object System.Windows.Forms.Button
  $btnClose.Text = "닫기"
  $btnClose.Font = $fontBtn
  $btnClose.BackColor = $colCard
  $btnClose.FlatStyle = "Flat"
  $btnClose.Location = New-Object System.Drawing.Point(510, 330)
  $btnClose.Size = New-Object System.Drawing.Size(78, 36)
  $dlg.Controls.Add($btnClose)

  $btnPick.Add_Click({
    if ($lb.SelectedIndex -ge 0 -and $lb.SelectedIndex -lt $sortedRows.Count) {
      Load-ItemIntoForm $sortedRows[$lb.SelectedIndex].Item
      $dlg.Close()
    }
  })
  $lb.Add_DoubleClick({
    if ($lb.SelectedIndex -ge 0 -and $lb.SelectedIndex -lt $sortedRows.Count) {
      Load-ItemIntoForm $sortedRows[$lb.SelectedIndex].Item
      $dlg.Close()
    }
  })
  $btnClose.Add_Click({ $dlg.Close() })

  [void]$dlg.ShowDialog($form)
}

# Deploy Preview & Confirm Dialog (Image + Changed Files + items.json Diff -> Safe Push OR Revert)
function Show-DeployPreviewDialog([string]$Id, [string]$Slug, [string]$Status, [string]$ImgRelPath, [byte[]]$BackupItemsBytes, [bool]$ImgExistedBefore, [byte[]]$BackupImgBytes, [string]$ImgAbsPath) {
  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = "배포 전 미리보기 및 확정 (#$Id)"
  $dlg.Size = New-Object System.Drawing.Size(820, 600)
  $dlg.StartPosition = "CenterParent"
  $dlg.BackColor = $colBg

  $lblTop = New-Object System.Windows.Forms.Label
  $lblTop.Text = "아래 이미지와 변경 내역(items.json diff)을 확인한 뒤 [확정 · 안전 푸시]를 누르세요."
  $lblTop.Font = $fontLbl
  $lblTop.AutoSize = $true
  $lblTop.Location = New-Object System.Drawing.Point(16, 14)
  $dlg.Controls.Add($lblTop)

  # Left: Image Preview (loaded via MemoryStream so file is never locked)
  $pic = New-Object System.Windows.Forms.PictureBox
  $pic.Location = New-Object System.Drawing.Point(16, 44)
  $pic.Size = New-Object System.Drawing.Size(260, 260)
  $pic.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
  $pic.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
  $pic.BackColor = $colSoft
  if ($ImgAbsPath -and (Test-Path $ImgAbsPath)) {
    $imgBytes = [System.IO.File]::ReadAllBytes($ImgAbsPath)
    $ms = New-Object System.IO.MemoryStream(,$imgBytes)
    $pic.Image = [System.Drawing.Image]::FromStream($ms)
  }
  $dlg.Controls.Add($pic)

  $lblImgPath = New-Object System.Windows.Forms.Label
  $lblImgPath.Text = "이미지: $ImgRelPath"
  $lblImgPath.Font = $fontSub
  $lblImgPath.AutoSize = $true
  $lblImgPath.Location = New-Object System.Drawing.Point(16, 310)
  $dlg.Controls.Add($lblImgPath)

  # Right: Changed Files + items.json Diff
  $statusShort = (& git -C $RepoRoot status --short 2>&1) | Out-String
  $diffText    = (& git -C $RepoRoot diff -- items.json 2>&1) | Out-String
  if (-not $diffText.Trim()) { $diffText = "(items.json 변경 없음)" }

  $tbDiff = New-Object System.Windows.Forms.TextBox
  $tbDiff.Multiline = $true
  $tbDiff.ReadOnly = $true
  $tbDiff.ScrollBars = "Both"
  $tbDiff.WordWrap = $false
  $tbDiff.Font = $fontLog
  $tbDiff.Location = New-Object System.Drawing.Point(290, 44)
  $tbDiff.Size = New-Object System.Drawing.Size(500, 445)
  $tbDiff.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#17231D')
  $tbDiff.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#EAF4EE')
  $tbDiff.Text = "=== 변경 파일 목록 (git status --short) ===`r`n$($statusShort.Trim())`r`n`r`n=== items.json 변경 내용 (git diff) ===`r`n$($diffText.Trim())"
  $dlg.Controls.Add($tbDiff)

  # Bottom Buttons
  $btnConfirmPush = New-Object System.Windows.Forms.Button
  $btnConfirmPush.Text = "확정 · GitHub Pages 안전 푸시"
  $btnConfirmPush.Font = $fontBtn
  $btnConfirmPush.BackColor = $colGreen
  $btnConfirmPush.ForeColor = [System.Drawing.Color]::White
  $btnConfirmPush.FlatStyle = "Flat"
  $btnConfirmPush.Location = New-Object System.Drawing.Point(16, 504)
  $btnConfirmPush.Size = New-Object System.Drawing.Size(260, 40)
  $dlg.Controls.Add($btnConfirmPush)

  $btnLocalOnly = New-Object System.Windows.Forms.Button
  $btnLocalOnly.Text = "푸시 안 함 (로컬 저장만 유지)"
  $btnLocalOnly.Font = $fontBtn
  $btnLocalOnly.BackColor = $colCard
  $btnLocalOnly.FlatStyle = "Flat"
  $btnLocalOnly.Location = New-Object System.Drawing.Point(290, 504)
  $btnLocalOnly.Size = New-Object System.Drawing.Size(240, 40)
  $dlg.Controls.Add($btnLocalOnly)

  $btnRevert = New-Object System.Windows.Forms.Button
  $btnRevert.Text = "취소 · 변경 원복"
  $btnRevert.Font = $fontBtn
  $btnRevert.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#FDECEA')
  $btnRevert.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#B42318')
  $btnRevert.FlatStyle = "Flat"
  $btnRevert.Location = New-Object System.Drawing.Point(542, 504)
  $btnRevert.Size = New-Object System.Drawing.Size(248, 40)
  $dlg.Controls.Add($btnRevert)

  $resultAction = "local"

  $btnConfirmPush.Add_Click({
    $btnConfirmPush.Enabled = $false
    try {
      $gitImgRel = ($ImgRelPath -replace '^\./', '')
      $allowedSet = @("items.json", $gitImgRel)

      $porcelain = @(& git -C $RepoRoot status --porcelain)
      if ($LASTEXITCODE -ne 0) { throw "git status 실패" }
      $unexpected = @()
      foreach ($line in $porcelain) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $fPath = $line.Substring(3).Trim().Trim('"')
        if ($allowedSet -notcontains $fPath) { $unexpected += $fPath }
      }
      if ($unexpected.Count -gt 0) {
        throw "작업 트리에 관련 없는 변경 파일이 있어 푸시를 중단합니다:`n$($unexpected -join ', ')"
      }

      [void](Invoke-GitStrict @("fetch", "origin", "main"))
      $aheadRaw = Invoke-GitStrict @("rev-list", "--count", "HEAD..origin/main")
      if ([int]$aheadRaw -gt 0) {
        throw "원격 저장소(origin/main)가 $aheadRaw 건 앞서 있습니다. 먼저 동기화 후 다시 시도해 주세요."
      }

      [void](Invoke-GitStrict @("add", "--", "items.json"))
      if ($gitImgRel -and (Test-Path $ImgAbsPath)) {
        [void](Invoke-GitStrict @("add", "--", $gitImgRel))
      }

      & git -C $RepoRoot diff --cached --quiet
      if ($LASTEXITCODE -eq 0) {
        Append-Log "ℹ️ 변경된 파일이 없어 커밋을 건너뛰었습니다."
      } else {
        $kstNow = [System.TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, "Korea Standard Time")
        $isoDate = $kstNow.ToString("yyyy-MM-dd")
        [void](Invoke-GitStrict @("commit", "-m", "Update item #$Id ($Slug) [$Status] - $isoDate"))
        [void](Invoke-GitStrict @("push", "origin", "main"))
        $hash = Invoke-GitStrict @("rev-parse", "--short", "HEAD")
        Append-Log "🚀 GitHub Pages 안전 배포 완료! (커밋 $hash)"
        [System.Windows.Forms.MessageBox]::Show(
          "#$Id 안전 배포 완료! (커밋 $hash)`n`n딥링크: https://haebom-log.github.io/?q=$Id",
          "배포 완료",
          [System.Windows.Forms.MessageBoxButtons]::OK,
          [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
      }
      $script:PreviewOutcome = "pushed"
      $dlg.Close()
    } catch {
      Append-Log "❌ 안전 푸시 중단: $($_.Exception.Message)"
      [System.Windows.Forms.MessageBox]::Show(
        $_.Exception.Message,
        "푸시 중단",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Warning
      ) | Out-Null
      $btnConfirmPush.Enabled = $true
    }
  })

  $btnLocalOnly.Add_Click({
    Append-Log "💾 로컬 저장만 유지했습니다 (미푸시 상태)."
    $script:PreviewOutcome = "local"
    $dlg.Close()
  })

  $btnRevert.Add_Click({
    [System.IO.File]::WriteAllBytes($ItemsJsonPath, $BackupItemsBytes)
    if ($ImgAbsPath) {
      if ($ImgExistedBefore -and $null -ne $BackupImgBytes) {
        [System.IO.File]::WriteAllBytes($ImgAbsPath, $BackupImgBytes)
      } elseif (-not $ImgExistedBefore -and (Test-Path $ImgAbsPath)) {
        Remove-Item $ImgAbsPath -Force -ErrorAction SilentlyContinue
      }
    }
    Append-Log "↩️ 변경 사항을 원복했습니다."
    $script:PreviewOutcome = "reverted"
    $dlg.Close()
  })

  [void]$dlg.ShowDialog($form)
}

Refresh-ExistingDropdown
$btnLoadItem.Add_Click({ Load-SelectedItem })
$btnRecheckQueue.Add_Click({ Show-RecheckQueueDialog })

$btnClipClassify.Add_Click({
  try {
    $clip = [System.Windows.Forms.Clipboard]::GetText()
    if ([string]::IsNullOrWhiteSpace($clip)) {
      Append-Log "ℹ️ 클립보드가 비어 있습니다."
      return
    }
    $trimmed = $clip.Trim()
    if ($trimmed -match '<iframe\b' -and $trimmed -match '</iframe>') {
      $ans = [System.Windows.Forms.MessageBox]::Show(
        "클립보드에서 <iframe> 위젯 코드가 감지되었습니다.`n위젯 코드 칸에 넣을까요?`n`n$trimmed",
        "클립보드 자동 분류 제안",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
      )
      if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
        $tbWidget.Text = $trimmed
        Append-Log "📋 클립보드 → 위젯 코드 칸 반영 완료"
      }
    } elseif ($trimmed -match '^https?://') {
      $detectedPlatform = if ($trimmed -match '(coupang\.com|coupa\.ng)') { "coupang" }
        elseif ($trimmed -match '(toss\.im|toss\.me|tosspayments\.com)') { "toss" }
        elseif ($trimmed -match '(naver\.com|naver\.me)') { "naver" }
        else { [string]$cbPlatform.SelectedItem }
      $ans = [System.Windows.Forms.MessageBox]::Show(
        "클립보드에서 제휴 URL($detectedPlatform)이 감지되었습니다.`n제휴 링크 URL 칸과 플랫폼에 넣을까요?`n`n$trimmed",
        "클립보드 자동 분류 제안",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
      )
      if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
        $tbUrl.Text = $trimmed
        $pIdx = $cbPlatform.Items.IndexOf($detectedPlatform)
        if ($pIdx -ge 0) { $cbPlatform.SelectedIndex = $pIdx }
        Append-Log "📋 클립보드 → 제휴 URL($detectedPlatform) 칸 반영 완료"
      }
    } else {
      [System.Windows.Forms.MessageBox]::Show(
        "클립보드에서 http(s) URL 또는 <iframe> 코드를 찾지 못했습니다.",
        "클립보드 자동 분류",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
      ) | Out-Null
    }
  } catch {
    Append-Log "❌ 클립보드 읽기 오류: $($_.Exception.Message)"
  }
})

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
  $status  = [string]$cbStatus.SelectedItem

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
  $tbLog.Text = "🛠️ #$id ($title) 로컬 저장 및 자동 검수 중..."
  [System.Windows.Forms.Application]::DoEvents()

  # 원복 대비 사전 스냅샷
  $backupItemsBytes = [System.IO.File]::ReadAllBytes($ItemsJsonPath)
  $targetImgRel     = if ($chkKeepExistingImg.Checked -and $script:CurrentExistingImage) { $script:CurrentExistingImage } else { "./assets/items/$id-$slug.png" }
  $targetImgAbs     = Join-Path $RepoRoot ($targetImgRel -replace '^\./', '' -replace '/', '\')
  $imgExistedBefore = Test-Path $targetImgAbs
  $backupImgBytes   = if ($imgExistedBefore) { [System.IO.File]::ReadAllBytes($targetImgAbs) } else { $null }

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
      Add-Type -AssemblyName PresentationCore
      $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create((New-Object System.Uri($srcImg)), [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
      $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
      $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($dec.Frames[0]))
      $fs = [System.IO.File]::Open($targetImgAbs, [System.IO.FileMode]::Create)
      $enc.Save($fs); $fs.Close()
      $skipImg = $true
      $existingImgArg = $targetImgRel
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
      Status       = $status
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
    if ($skipImg)        { $params.SkipImage = $true }
    if ($existingImgArg) { $params.ExistingImage = $existingImgArg }

    # 푸시 없이 로컬 저장 + 자동 검수까지만 실행
    $res = (& $AddScriptPath @params 2>&1) | Out-String
    Append-Log $res.Trim()

    # 배포 전 미리보기 & 확정 창 표시
    Show-DeployPreviewDialog -Id $id -Slug $slug -Status $status -ImgRelPath $targetImgRel -BackupItemsBytes $backupItemsBytes -ImgExistedBefore $imgExistedBefore -BackupImgBytes $backupImgBytes -ImgAbsPath $targetImgAbs
    Refresh-ExistingDropdown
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
