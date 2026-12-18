# 사람인 + 잡코리아 + 인크루트 공고를 수집·통합해 jobs.js 로 저장합니다. (개인 열람용, 소량 요청)
# 실행: powershell -ExecutionPolicy Bypass -File collect.ps1
$ErrorActionPreference = "Continue"
$dir = $PSScriptRoot
$kws = Get-Content (Join-Path $dir "keywords.txt") -Encoding UTF8 | Where-Object { $_.Trim() }
$hdr = @{ "User-Agent" = "Mozilla/5.0" }
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Get-Html($url, $enc) {
  try {
    $r = Invoke-WebRequest $url -Headers $hdr -UseBasicParsing -TimeoutSec 30
    $b = $r.RawContentStream.ToArray()
    $t = [System.Text.Encoding]::UTF8.GetString($b)
    if ($enc -eq "auto" -and ([regex]::Matches($t, [string][char]0xFFFD)).Count -gt 5) { $t = [System.Text.Encoding]::GetEncoding(949).GetString($b) }
    return $t
  } catch { Write-Host "  실패: $url"; return "" }
}
function Clean-Text($s) { [System.Net.WebUtility]::HtmlDecode(([regex]::Replace($s, '<[^>]+>', ' ') -replace '\s+', ' ').Trim()) }
function Norm($s) { ([regex]::Replace($s, '\(주\)|㈜|주식회사|\(유\)|유한회사|\(재\)|\(사\)|\s|[^\p{L}\p{N}]', '')).ToLower() }

$jobs = New-Object System.Collections.ArrayList
$csnOf = @{}   # 정규화한 회사명 -> 사람인 csn

# ---------- 사람인 ----------
function Collect-Saramin {
  $queries = @()
  foreach ($k in $kws) { $queries += ,@($k, "1"); $queries += ,@("$k 인턴", "") }
  foreach ($q in $queries) {
    for ($p = 1; $p -le 3; $p++) {
      $u = "https://www.saramin.co.kr/zf_user/search/recruit?searchword=$([uri]::EscapeDataString($q[0]))&recruitPageCount=40&recruitPage=$p"
      if ($q[1]) { $u += "&exp_cd=$($q[1])" }
      Write-Host "사람인: $($q[0]) p$p"
      $html = Get-Html $u "utf8"
      foreach ($b in ($html -split 'class="item_recruit"' | Select-Object -Skip 1)) {
        $id = [regex]::Match($b, '^\s*value="(\d+)"').Groups[1].Value
        $title = Clean-Text ([regex]::Match($b, 'class="job_tit">\s*<a[^>]*title="([^"]*)"').Groups[1].Value)
        if (-not $id -or -not $title) { continue }
        $corp = Clean-Text ([regex]::Match($b, 'class="corp_name">(.*?)</strong>', 'Singleline').Groups[1].Value)
        $csn = [regex]::Match($b, 'company-info/view\?csn=([^"&]+)').Groups[1].Value
        if ($csn) { $csnOf[(Norm $corp)] = $csn }
        $cond = [regex]::Match($b, 'class="job_condition">(.*?)</div>', 'Singleline').Groups[1].Value
        $sp = @([regex]::Matches($cond, '<span>(.*?)</span>', 'Singleline') | ForEach-Object { Clean-Text $_.Groups[1].Value })
        $sm = [regex]::Match($b, 'class="job_sector">(.*?)(?:<span class="job_day"|</div>)', 'Singleline')
        [void]$jobs.Add([ordered]@{
          id = "sr$id"; site = "사람인"; title = $title; company = $corp; group = ""
          location = $sp[0]; career = $sp[1]; edu = $sp[2]; type = $sp[3]; pay = $(if ($sp.Count -gt 4) { $sp[4] } else { "" })
          deadline = (Clean-Text ([regex]::Match($b, 'class="date">(.*?)</span>', 'Singleline').Groups[1].Value))
          tags = (Clean-Text $sm.Groups[1].Value)
          url = "https://www.saramin.co.kr/zf_user/jobs/relay/view?rec_idx=$id"
        })
      }
      Start-Sleep -Seconds 2
    }
  }
}

# ---------- 잡코리아 ----------
function Collect-JobKorea {
  $regionRx = '^(서울|경기|인천|부산|대구|광주|대전|울산|세종|강원|충북|충남|전북|전남|경북|경남|제주|전국|전남광주|대구경북|충청)'
  foreach ($k in $kws) {
    foreach ($reg in @("", "부산", "경남")) {
      for ($p = 1; $p -le $(if ($reg) { 2 } else { 3 }); $p++) {
        $u = "https://www.jobkorea.co.kr/Search/?stext=$([uri]::EscapeDataString("$k $reg".Trim()))&Page_No=$p"
        Write-Host "잡코리아: $k $reg p$p"
        $html = Get-Html $u "utf8"
        foreach ($part in ($html -split 'data-sentry-component="CardJob"' | Select-Object -Skip 1)) {
          $id = [regex]::Match($part, 'GI_Read/(\d+)').Groups[1].Value
          if (-not $id) { continue }
          $t = [regex]::Replace($part, '<(script|style)[^>]*>.*?</\1>', '', 'Singleline')
          $segs = @(([regex]::Replace($t, '<[^>]+>', '|') -split '\|') | ForEach-Object { [System.Net.WebUtility]::HtmlDecode($_).Trim() } | Where-Object { $_ })
          $si = [Array]::IndexOf($segs, "스크랩")
          if ($si -lt 0 -or $segs.Count -lt $si + 3) { continue }
          $title = $segs[$si + 1]; $corp = $segs[$si + 2]
          $grp = ""; $loc = ""; $car = ""; $pay = ""; $tags = ""; $dl = ""
          foreach ($s in ($segs | Select-Object -Skip ($si + 3) -First 14)) {
            if (-not $loc -and $s -match $regionRx) { $loc = $s; continue }
            if (-not $grp -and -not $loc -and $s -match '그룹$') { $grp = $s; continue }
            if (-not $car -and $s -match '^(신입|경력|인턴)') { $car = $s; continue }
            if (-not $pay -and $s -match '^연봉') { $pay = $s; continue }
            if (-not $dl -and $s -match '~\s*\d{1,2}[/.]\d{1,2}|^D-\d+|상시|채용시') { $dl = $s; continue }
            if (-not $tags -and $s -match ',') { $tags = $s }
          }
          [void]$jobs.Add([ordered]@{
            id = "jk$id"; site = "잡코리아"; title = $title; company = $corp; group = $grp
            location = $loc; career = $car; edu = ""; type = ""; pay = $pay; deadline = $dl; tags = $tags
            url = "https://www.jobkorea.co.kr/Recruit/GI_Read/$id"
          })
        }
        Start-Sleep -Seconds 2
      }
    }
  }
}

# ---------- 인크루트 ----------
function Collect-Incruit {
  foreach ($k in $kws) {
    foreach ($reg in @("", "부산", "경남")) {
      $u = "https://search.incruit.com/list/search.asp?col=job&kw=$([uri]::EscapeDataString("$k $reg".Trim()))"
      Write-Host "인크루트: $k $reg"
      $html = Get-Html $u "auto"
      foreach ($b in ($html -split '<ul class="c_row"' | Select-Object -Skip 1)) {
        $id = [regex]::Match($b, 'jobno="(\d+)"').Groups[1].Value
        if (-not $id) { continue }
        $corp = Clean-Text ([regex]::Match($b, 'class="cpname">(.*?)</a>', 'Singleline').Groups[1].Value)
        $title = Clean-Text ([regex]::Match($b, 'jobpost\.asp[^>]*>(.*?)</a>', 'Singleline').Groups[1].Value)
        $mid = [regex]::Match($b, 'class="cl_md">(.*?)</div>', 'Singleline').Groups[1].Value
        $sp = @([regex]::Matches($mid, '<span>(.*?)</span>', 'Singleline') | ForEach-Object { Clean-Text $_.Groups[1].Value })
        $tags = Clean-Text ([regex]::Match($b, 'class="cell_mid">.*?class="cl_btm">(.*?)</div>', 'Singleline').Groups[1].Value)
        $dl = Clean-Text ([regex]::Match($b, 'class="cell_last">.*?<span>(.*?)</span>', 'Singleline').Groups[1].Value)
        [void]$jobs.Add([ordered]@{
          id = "ic$id"; site = "인크루트"; title = $title; company = $corp; group = ""
          location = $sp[0]; career = $sp[1]; edu = $sp[2]; type = $sp[3]; pay = ""; deadline = $dl; tags = $tags
          url = "https://job.incruit.com/jobdb_info/jobpost.asp?job=$id"
        })
      }
      Start-Sleep -Seconds 2
    }
  }
}

# ---------- 잡알리오 (공공기관, NCS 기계 / 진행중 / 신입 / 정규직·인턴) ----------
function Collect-Alio {
  $body = "ing=2&career=R2010&career=R2030&work_type=R1010&work_type=R1060&work_type=R1070&detail_code=R600015"
  for ($p = 1; $p -le 5; $p++) {
    Write-Host "잡알리오: page $p"
    $html = ""
    try { $html = (Invoke-WebRequest "https://job.alio.go.kr/recruit.do" -Method Post -Body "pageNo=$p&$body" -ContentType "application/x-www-form-urlencoded" -UseBasicParsing -TimeoutSec 30).Content } catch { Write-Host "  실패: $($_.Exception.Message)"; break }
    $ms = [regex]::Matches($html, '(?s)idx=(\d+)" target="_blank"/>([^<]+)</a>\s*</td>\s*<td>([^<]*)</td>\s*<td>\s*([^<]*?)\s*</td>\s*<td>\s*([^<]*?)\s*</td>\s*<td>[^<]*</td>\s*<td>\s*([^<]*?)<')
    foreach ($m in $ms) {
      $id = $m.Groups[1].Value
      $dl = Clean-Text $m.Groups[6].Value
      $dd = [regex]::Match($dl, '(\d{2})\.(\d{2})\.(\d{2})')
      if ($dd.Success) { $dl = "~ $($dd.Groups[2].Value)/$($dd.Groups[3].Value)" }
      $loc = Clean-Text $m.Groups[4].Value
      $typ = Clean-Text $m.Groups[5].Value
      $j = [ordered]@{
        id = "al$id"; site = "잡알리오"; title = (Clean-Text $m.Groups[2].Value); company = (Clean-Text $m.Groups[3].Value); group = ""
        location = $loc; career = "신입"; edu = ""; type = $typ; pay = ""; deadline = $dl; tags = "공공기관 · NCS 기계"
        url = "https://job.alio.go.kr/recruitview.do?idx=$id"; pre = $true
      }
      # 상세 페이지: 응시자격 / 우대
      $v = Get-Html $j.url "auto"
      if ($v) {
        $t = [regex]::Replace($v, '<(script|style)[^>]*>.*?</\1>', '', 'Singleline')
        $t = [regex]::Replace($t, '(?i)<br\s*/?>|</(p|div|li|tr|h\d|ul|table|dd|dt)>', "`n")
        $t = [System.Net.WebUtility]::HtmlDecode([regex]::Replace($t, '<[^>]+>', ' ')) -replace [string][char]0xA0, ' '
        $lines = @($t -split "`n" | ForEach-Object { ($_ -replace '\s+', ' ').Trim() } | Where-Object { $_ })
        $f = @{}
        for ($i = 0; $i -lt $lines.Count - 1; $i++) {
          if ($lines[$i] -match '^(표준직무\(NCS\)|학력정보|근무분야|채용구분|고용형태|근무지|급여정보|채용인원|우대조건)$' -and -not $f.ContainsKey($lines[$i])) { $f[$lines[$i]] = $lines[$i + 1] }
        }
        if ($f['학력정보']) { $j.edu = $f['학력정보'] }
        $req = @(); $cur = $null
        foreach ($ln in $lines) {
          if ($ln -eq '응시자격') { $cur = 'req'; continue }
          if ($ln -match '^(결격사유|우대내용|전형절차/방법)') { $cur = $null; continue }
          if ($cur -and $req.Count -lt 14 -and $ln.Length -gt 1) { $req += $(if ($ln.Length -gt 220) { $ln.Substring(0, 220) + "…" } else { $ln }) }
        }
        $j.duty = @(@($f['표준직무(NCS)'], $f['근무분야']) | Where-Object { $_ } | ForEach-Object { "NCS/분야: $_" })
        $j.req = $req
        $j.pref = @(@($f['우대조건']) | Where-Object { $_ })
        $j.cond = @(@("채용구분: $($f['채용구분'])", "고용형태: $($f['고용형태'])", "근무지: $($f['근무지'])", "채용인원: $($f['채용인원'])") | Where-Object { $_ -notmatch ': $' })
      }
      [void]$jobs.Add($j)
      Start-Sleep -Milliseconds 700
    }
    if ($ms.Count -lt 10) { break }
    Start-Sleep -Seconds 1
  }
}

Collect-Saramin
Collect-JobKorea
Collect-Incruit
Collect-Alio
Write-Host "원본 수집: $($jobs.Count)건"

# ---------- 필터: 부산/경남 + 신입/인턴/경력무관 ----------
$kept = New-Object System.Collections.ArrayList
foreach ($j in $jobs) {
  if (-not $j.location) { continue }
  if ($j.pre) { [void]$kept.Add($j); continue }
  if (("$($j.title) $($j.tags)") -notmatch '기계|기구|설계|CAD|캐드|설비|제품|SolidWorks|CATIA|3D|엔지니어|금형|도면') { continue }
  $txt = "$($j.career) $($j.type) $($j.title)"
  $isIntern = $txt -match '인턴'
  $okCareer = ($j.career -match '신입|무관') -or $isIntern
  if (-not $okCareer) { continue }
  if ($isIntern -and $j.career -notmatch '인턴') { $j.career = "인턴" }
  [void]$kept.Add($j)
}

# ---------- 중복 제거 (같은 회사+공고명) ----------
$byKey = [ordered]@{}
foreach ($j in $kept) {
  $key = (Norm $j.company) + "|" + (Norm $j.title)
  if ($byKey.Contains($key)) {
    $byKey[$key].alts += @(@{ site = $j.site; url = $j.url })
    if (-not $byKey[$key].group -and $j.group) { $byKey[$key].group = $j.group }
  } else { $j.alts = @(@{ site = $j.site; url = $j.url }); $byKey[$key] = $j }
}
$list = @($byKey.Values)
Write-Host "필터·중복제거 후: $($list.Count)건"

# ---------- 기업 유형 (사람인 기업정보 기준, 캐시 사용) ----------
$cachePath = Join-Path $dir "company_cache.json"
$cache = @{}
if (Test-Path $cachePath) {
  $o = Get-Content $cachePath -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach ($pr in $o.PSObject.Properties) { $cache[$pr.Name] = $pr.Value }
}
function Map-Kind($info) {
  if ($info -match '대기업') { return "대기업" }
  if ($info -match '공공기관|공기업|공사|공단') { return "공기업" }
  if ($info -match '중견기업') { return "중견기업" }
  if ($info -match '중소기업|스타트업|벤처') { return "중소기업" }
  return "미확인"
}
$n = 0
foreach ($j in $list) {
  if ($j.site -eq "잡알리오") { $j.kind = "공기업"; continue }
  $key = Norm $j.company
  if (-not $cache.ContainsKey($key)) {
    $csn = $csnOf[$key]
    if (-not $csn) {
      $h = Get-Html "https://www.saramin.co.kr/zf_user/search/company?searchword=$([uri]::EscapeDataString($j.company))" "utf8"
      foreach ($m in [regex]::Matches($h, 'class="corp_name"><a href="/zf_user/company-info/view\?csn=([^"&]+)" title="([^"]*)"')) {
        if ((Norm $m.Groups[2].Value) -eq $key) { $csn = $m.Groups[1].Value; break }
      }
      Start-Sleep -Milliseconds 700
    }
    $kind = "미확인"
    if ($csn) {
      $h = Get-Html "https://www.saramin.co.kr/zf_user/company-info/view?csn=$csn" "utf8"
      $info = [regex]::Match($h, '기업형태 : ([^|]*?)(?:, 업종|\s*\|)').Groups[1].Value
      if (-not $info) { $info = [regex]::Match($h, '기업형태:\s*([^<]{0,60})').Groups[1].Value }
      $kind = Map-Kind $info
      Start-Sleep -Milliseconds 700
    }
    $cache[$key] = $kind
    $n++
    if ($n % 15 -eq 0) { Write-Host "기업유형 조회 $n 건..." ; [IO.File]::WriteAllText($cachePath, (ConvertTo-Json $cache), $utf8) }
  }
  $k = $cache[$key]
  if ($k -eq "미확인" -and $j.company -match '공사$|공단$|진흥원|한국전력|발전|수력원자력|도시공사|테크노파크') { $k = "공기업" }
  $j.kind = $k
}
[IO.File]::WriteAllText($cachePath, (ConvertTo-Json $cache), $utf8)

# ---------- 상세 내용 (주요업무 / 자격요건 / 우대사항 / 근무조건) : 사람인 공고만 ----------
$detPath = Join-Path $dir "detail_cache.json"
$det = @{}
if (Test-Path $detPath) {
  $o = Get-Content $detPath -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach ($pr in $o.PSObject.Properties) { $det[$pr.Name] = $pr.Value }
}
function Parse-Detail($html) {
  $t = [regex]::Replace($html, '<(script|style)[^>]*>.*?</\1>', '', 'Singleline')
  $t = [regex]::Replace($t, '(?i)<br\s*/?>|</(p|div|li|tr|h\d|ul|table|dd|dt)>', "`n")
  $t = [regex]::Replace($t, '<[^>]+>', ' ')
  $t = [System.Net.WebUtility]::HtmlDecode($t) -replace [string][char]0xA0, ' '
  $r = @{ duty = @(); req = @(); pref = @(); cond = @() }
  $cur = $null
  foreach ($raw in ($t -split "`n")) {
    $line = ($raw -replace '\s+', ' ').Trim()
    if (-not $line) { continue }
    $hd = $line -replace '[^\p{L}\p{N}]', ''
    if ($hd -match '^(주요업무|담당업무|하는일)$') { $cur = 'duty'; continue }
    if ($hd -match '^(자격요건|지원자격)$') { $cur = 'req'; continue }
    if ($hd -match '^(우대사항|우대조건)$') { $cur = 'pref'; continue }
    if ($hd -match '^근무조건$') { $cur = 'cond'; continue }
    if ($hd -match '^(복지및혜택|채용절차|유의사항|접수기간|기업정보|전형절차)') { $cur = $null; continue }
    if ($cur -and $r[$cur].Count -lt 14) {
      $line = ($line -replace '^[•·\-\*▶■□○●◆※]+\s*', '').Trim()
      if ($line.Length -gt 1) { if ($line.Length -gt 220) { $line = $line.Substring(0, 220) + "…" }; $r[$cur] += $line }
    }
  }
  return $r
}
$n2 = 0; $used = @{}
foreach ($j in $list) {
  if ($j.site -eq "잡알리오") { $j.Remove('pre'); continue }
  $j.duty = @(); $j.req = @(); $j.pref = @(); $j.cond = @()
  $a =$j.alts | Where-Object { $_.site -eq "사람인" } | Select-Object -First 1
  if (-not $a) { continue }
  $rid = [regex]::Match($a.url, 'rec_idx=(\d+)').Groups[1].Value
  if (-not $rid) { continue }
  $used[$rid] = $true
  if (-not $det.ContainsKey($rid)) {
    $h = Get-Html "https://www.saramin.co.kr/zf_user/jobs/relay/view-detail?rec_idx=$rid" "utf8"
    if (-not $h) { continue }
    $det[$rid] = Parse-Detail $h
    $n2++
    if ($n2 % 20 -eq 0) { Write-Host "상세 조회 $n2 건..."; [IO.File]::WriteAllText($detPath, (ConvertTo-Json -InputObject $det -Depth 4), $utf8) }
    Start-Sleep -Milliseconds 800
  }
  $d = $det[$rid]
  $j.duty = @($d.duty); $j.req = @($d.req); $j.pref = @($d.pref); $j.cond = @($d.cond)
}
foreach ($key in @($det.Keys)) { if (-not $used.ContainsKey($key)) { $det.Remove($key) } }
[IO.File]::WriteAllText($detPath, (ConvertTo-Json -InputObject $det -Depth 4), $utf8)
$json = ConvertTo-Json -InputObject $list -Depth 5
$out = "const JOBS = $json;`nconst UPDATED = `"$(Get-Date -Format 'yyyy-MM-dd HH:mm')`";`n"
[IO.File]::WriteAllText((Join-Path $dir "jobs.js"), $out, $utf8)
Write-Host "완료: $($list.Count)건 -> jobs.js"
