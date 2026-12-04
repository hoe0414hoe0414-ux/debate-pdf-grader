# 채점 도우미: 이 폴더의 채점요청을 지켜보다가 Claude Code(구독 로그인)로 채점합니다.
# 바탕화면 ‘토론 PDF 채점기’ 바로가기로 프로그램을 열면 창 없이(백그라운드) 같이 켜집니다. (설정: ‘채점 도우미 켜기.bat’ 한 번)
# 프로그램 창을 닫으면 같이 꺼집니다(채점 중이면 끝난 뒤). 바로 끄기: ‘채점 도우미 끄기.bat’
$ErrorActionPreference = 'Continue'
# 이미 켜져 있으면 하나만 돌도록
$mutex = New-Object Threading.Mutex($false, 'Local\DebatePdfGraderHelper')
if (-not $mutex.WaitOne(0)) { exit }
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $root '채점요청'))) { $root = $PSScriptRoot }
$req = Join-Path $root '채점요청'
New-Item -ItemType Directory -Force -Path $req | Out-Null
# 구글 드라이브 백업: PC용 Google Drive가 설치돼 있으면 ‘내 드라이브\토론 PDF 채점기 백업’에 설정·결과 파일(JSON)을 복사한다.
#  (학생 답안 PDF·이미지는 올리지 않음. 날짜별 결과 백업도 하루 하나씩 남김)
function Find-GDrive {
  $cands = @()
  foreach ($dr in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) { $cands += (Join-Path $dr.Root 'My Drive'); $cands += (Join-Path $dr.Root '내 드라이브') }
  $cands += (Join-Path $env:USERPROFILE 'My Drive'); $cands += (Join-Path $env:USERPROFILE '내 드라이브')
  foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
  return $null
}
function Copy-IfNewer($src, $dst) {
  if (-not (Test-Path -LiteralPath $src)) { return }
  if ((Test-Path -LiteralPath $dst) -and ((Get-Item -LiteralPath $dst).LastWriteTime -ge (Get-Item -LiteralPath $src).LastWriteTime)) { return }
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
  Copy-Item -LiteralPath $src -Destination $dst -Force
}
$gdrive = $null; $lastCloud = [datetime]::MinValue
function Sync-Cloud {
  $script:lastCloud = Get-Date
  $g = Find-GDrive
  $script:gdrive = $g
  if (-not $g) { return }
  try {
    $dest = Join-Path $g '토론 PDF 채점기 백업'
    foreach ($n in @('설정백업.json', '결과백업.json')) { Copy-IfNewer (Join-Path $req $n) (Join-Path $dest $n) }
    $rb = Join-Path $req '결과백업.json'
    if (Test-Path -LiteralPath $rb) { Copy-IfNewer $rb (Join-Path $dest ('날짜별\결과백업-' + (Get-Item -LiteralPath $rb).LastWriteTime.ToString('yyyyMMdd') + '.json')) }
    foreach ($d in (Get-ChildItem -LiteralPath $req -Directory -ErrorAction SilentlyContinue)) {
      foreach ($f in (Get-ChildItem -LiteralPath $d.FullName -File -Filter '*.json' -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'result*.json' -or $_.Name -eq 'request.json' })) {
        Copy-IfNewer $f.FullName (Join-Path $dest ('채점요청\' + $d.Name + '\' + $f.Name))
      }
    }
  } catch { Write-Host ('구글 드라이브 백업 실패: ' + $_.Exception.Message) -ForegroundColor Yellow }
}

# Claude Code(claude) 찾기: PATH → 공식 설치 위치 → npm → Claude 데스크톱 앱에 들어 있는 Claude Code
function Find-Claude {
  $c = Get-Command claude -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  $fixed = @(
    (Join-Path $env:USERPROFILE '.local\bin\claude.exe'),
    (Join-Path $env:APPDATA 'npm\claude.cmd'),
    (Join-Path $env:LOCALAPPDATA 'Programs\claude\claude.exe')
  )
  foreach ($f in $fixed) { if ($f -and (Test-Path $f)) { return $f } }
  $dirs = @((Join-Path $env:APPDATA 'Claude'), (Join-Path $env:LOCALAPPDATA 'AnthropicClaude'), (Join-Path $env:LOCALAPPDATA 'Claude'), (Join-Path $env:LOCALAPPDATA 'Programs')) | Where-Object { $_ -and (Test-Path $_) }
  foreach ($d in $dirs) {
    $hit = Get-ChildItem -LiteralPath $d -Recurse -Depth 5 -File -Filter 'claude.exe' -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match 'claude-code|\\bin\\' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($hit) { return $hit.FullName }
  }
  return $null
}
$claude = Find-Claude
$lastFind = Get-Date
function Write-Json($path, $obj) { [IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth 5 -Compress), (New-Object Text.UTF8Encoding $false)) }
Write-Host "채점 도우미 시작: $req"
if ($claude) { Write-Host "Claude Code: $claude" } else { Write-Host "Claude Code(claude 명령)를 찾지 못했어요. 설치하면 자동으로 찾아요." -ForegroundColor Yellow }
# 도우미는 하나만 도므로, 예전에 꺼지며 남은 ‘채점 중’ 표시는 지운다 (그 요청을 끝낸 학급부터 이어서 채점)
Get-ChildItem -Path $req -Directory -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "$($_.FullName)\.running" -ErrorAction SilentlyContinue }
# Claude는 따로 띄우고, 채점하는 동안에도 5초마다 ‘도우미 켜짐’ 신호를 남긴다 (채점이 길어도 프로그램에 ‘꺼짐’으로 보이지 않게)
function Invoke-Grade($d, $prompt, $log) {
  $argLine = '-p "' + $prompt + '" --permission-mode acceptEdits --allowedTools Read Write Edit Glob Grep "Bash(python:*)" "Bash(py:*)"'
  $t0 = Get-Date
  $name = Split-Path -Leaf $d
  try {
    $proc = Start-Process -FilePath $claude -ArgumentList $argLine -WorkingDirectory $d -WindowStyle Hidden -PassThru -RedirectStandardOutput "$d\$log.log" -RedirectStandardError "$d\$log.err.log"
    while (-not $proc.HasExited) {
      Write-Json (Join-Path $req 'helper.json') @{ at = (Get-Date).ToString('o'); claude = $true; claudePath = $claude; busy = $name; minutes = [int]((Get-Date) - $t0).TotalMinutes; gdrive = $gdrive }
      Start-Sleep -Seconds 5
    }
  } catch { Add-Content -Path "$d\$log.err.log" -Value ("도우미가 Claude를 실행하지 못함: " + $_.Exception.Message) -Encoding UTF8 }
}
$started = (Get-Date).AddSeconds(-5)
while ($true) {
  # 프로그램(브라우저)이 열려 있는 동안 채점요청/app.json 을 자주 고친다.
  #  창을 닫으면 closed=true 를 남기거나(새로고침은 곧 다시 신호가 오므로 25초 기다림) 소식이 3분 끊김 → 도우미도 끈다.
  #  처음 켤 때는 프로그램이 폴더를 다시 허용받을 때까지 10분 기다려 준다.
  $af = Join-Path $req 'app.json'
  $appAt = $null; $closed = $false
  if (Test-Path $af) {
    $appAt = (Get-Item $af).LastWriteTime
    try { $closed = [bool]((Get-Content $af -Raw -Encoding UTF8 | ConvertFrom-Json).closed) } catch {}
  }
  $now = Get-Date
  $gone = if ($appAt -and $appAt -gt $started) { ($closed -and ($now - $appAt).TotalSeconds -gt 25) -or (($now - $appAt).TotalMinutes -gt 3) } else { ($now - $started).TotalMinutes -gt 10 }
  if (((Get-Date) - $lastCloud).TotalSeconds -gt 60) { Sync-Cloud }
  if ($gone) { Sync-Cloud; Write-Host '프로그램이 닫혀 도우미도 끕니다.'; Remove-Item (Join-Path $req 'helper.json') -ErrorAction SilentlyContinue; break }
  # 아직 못 찾았으면 30초마다 다시 찾는다 (도우미를 다시 켜지 않아도 설치 후 바로 쓰임)
  if (-not $claude -and ((Get-Date) - $lastFind).TotalSeconds -gt 30) { $claude = Find-Claude; $lastFind = Get-Date; if ($claude) { Write-Host "Claude Code 찾음: $claude" } }
  Write-Json (Join-Path $req 'helper.json') @{ at = (Get-Date).ToString('o'); claude = [bool]$claude; claudePath = $claude; error = $(if ($claude) { $null } else { 'nocli' }); gdrive = $gdrive }
  if ($claude) {
    # 기다리는 요청 중 가장 최근 것만 채점하고, 그보다 오래된 것은 건너뜀 (같은 PDF를 여러 번 보낸 경우)
    $waiting = @(Get-ChildItem -Path $req -Directory | Sort-Object Name -Descending | Where-Object { $d = $_.FullName; (Test-Path "$d\request.json") -and -not (Test-Path "$d\result.json") -and -not (Test-Path "$d\.done") -and -not (Test-Path "$d\.running") -and -not (Test-Path "$d\.failed") -and -not (Test-Path "$d\.skipped") })
    foreach ($old in ($waiting | Select-Object -Skip 1)) { New-Item -ItemType File -Path "$($old.FullName)\.skipped" | Out-Null; Write-Json "$($old.FullName)\status.json" @{ state = 'skipped'; message = '더 최근 요청을 채점해서 건너뜀' } }
    $waiting | Select-Object -First 1 | ForEach-Object {
      $d = $_.FullName
      $reqName = $_.Name
      New-Item -ItemType File -Path "$d\.running" | Out-Null
      Write-Host "[$(Get-Date -Format HH:mm:ss)] 채점 시작: $reqName"
      $rq = $null
      try { $rq = Get-Content -LiteralPath "$d\request.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
      $files = @(); if ($rq -and $rq.files) { $files = @($rq.files) }
      $ids = @($files | ForEach-Object { [string]$_.fileId } | Where-Object { $_ -match '^[A-Za-z0-9_-]+$' })
      $failed = @()
      if ($files.Count -gt 0 -and $ids.Count -eq $files.Count) {
        # 학급(PDF)마다 Claude를 새로 띄운다: 앞 학급의 답안 이미지가 대화에 쌓이지 않아 토큰을 크게 아끼고,
        # 긴 대화가 요약(압축)되며 기준을 놓치는 일도 없다. 끝난 학급은 result.<fileId>.json 으로 바로 프로그램에 반영된다.
        $i = 0
        foreach ($f in $files) {
          $i++
          $id = [string]$f.fileId
          $out = "result.$id.json"
          if (Test-Path "$d\$out") { continue } # 도우미가 중간에 꺼졌다 켜져도 끝낸 학급은 다시 하지 않음
          Write-Json "$d\status.json" @{ state = 'grading'; done = ($i - 1); total = $files.Count; message = ('지금: ' + [string]$f.name) }
          $prompt = "이 폴더의 GRADING.md 지침을 따라 request.json 의 files 중 fileId 가 $id 인 PDF 하나만 채점하고 결과를 $out 에 쓰세요. 다른 PDF는 열지 말고, status.json 은 쓰지 마세요. 이 폴더 밖의 파일은 건드리지 마세요."
          Invoke-Grade $d $prompt "claude.$id"
          if (Test-Path "$d\$out") { Write-Host "  → $($f.name) 완료" -ForegroundColor Green } else { $failed += [string]$f.name; Write-Host "  → $($f.name) 실패" -ForegroundColor Red }
        }
        $ok = $failed.Count -eq 0
      } else {
        # 예전 방식(요청 전체를 한 번에): request.json 을 못 읽었을 때만
        Write-Json "$d\status.json" @{ state = 'grading'; message = 'Claude가 채점을 시작했어요' }
        Invoke-Grade $d '이 폴더의 GRADING.md 지침을 정확히 따라 request.json 의 PDF를 채점하고 result.json 을 쓰세요. 진행 상황은 status.json 에 쓰세요. 이 폴더 밖의 파일은 건드리지 마세요.' 'claude'
        $ok = Test-Path "$d\result.json"
      }
      Remove-Item "$d\.running" -ErrorAction SilentlyContinue
      if ($ok) { New-Item -ItemType File -Path "$d\.done" -ErrorAction SilentlyContinue | Out-Null; Write-Json "$d\status.json" @{ state = 'done' }; Write-Host "  → 모두 완료" -ForegroundColor Green }
      else {
        New-Item -ItemType File -Path "$d\.failed" | Out-Null
        # 실패 이유를 프로그램 화면에 보이도록 로그 끝부분을 함께 남긴다
        $tail = ''
        $logs = @(Get-ChildItem -LiteralPath $d -File -Filter 'claude*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | ForEach-Object { $_.FullName })
        foreach ($lf in $logs) { $t = (Get-Content $lf -Encoding UTF8 -Tail 3 -ErrorAction SilentlyContinue) -join ' '; if ($t.Trim()) { $tail = $t.Trim(); break } }
        if ($tail.Length -gt 200) { $tail = $tail.Substring($tail.Length - 200) }
        $what = if ($failed.Count) { "학급 $($failed.Count)개를 채점하지 못했어요($($failed -join ', ')) — 다시 ‘Claude 채점 시작’을 누르면 그 학급만 보내요" } else { 'result.json 이 만들어지지 않았어요' }
        Write-Json "$d\status.json" @{ state = 'error'; message = ($what + $(if ($tail) { ' · ' + $tail } else { '' })) }
        Write-Host "  → 실패 (claude*.log 확인)" -ForegroundColor Red
      }
    }
  }
  Start-Sleep -Seconds 3
}
