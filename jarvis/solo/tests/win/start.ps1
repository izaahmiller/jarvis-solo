# Jarvis Solo on real Windows, antivirus fully on: the page's own install code, the desktop launcher, the self-test,
# then a person's session in Edge (tests\win\session.js). Any BAD line or antivirus hit fails the run.
param($mode='full')
$ErrorActionPreference='Continue'; $script:bad=0
function Is($n,$c,$x){ if($c){ "ok   $n $x" }else{ $script:bad++; "BAD  $n $x" } }
function Up{ try{ $c=New-Object Net.Sockets.TcpClient; $c.Connect('127.0.0.1',7777); $c.Close(); $true }catch{ $false } }
$J=Join-Path $env:USERPROFILE 'Documents\Jarvis'; $S=Join-Path $J 'solo'; $B=Join-Path $J 'brain'; New-Item -ItemType Directory -Force $S,$B,(Join-Path $J 'solo-db') | Out-Null
"MODE $mode  PowerShell $($PSVersionTable.PSVersion)"
try{ Set-MpPreference -DisableRealtimeMonitoring $false -DisableScriptScanning $false -DisableIOAVProtection $false -DisableBehaviorMonitoring $false -MAPSReporting Advanced -SubmitSamplesConsent NeverSend -ErrorAction Stop }catch{ "set: $_" }
Get-MpPreference | Select-Object -ExpandProperty ExclusionPath | ForEach-Object { Remove-MpPreference -ExclusionPath $_ }; Start-Sleep 8
Is 'antivirus is on' ((Get-MpComputerStatus).RealTimeProtectionEnabled) ''
Copy-Item jarvis\learner\ears.ps1,jarvis\learner\mouth.ps1 $B -Force
if(Test-Path jarvis\solo\tests\win\blocked7.ps1){ Copy-Item jarvis\solo\tests\win\blocked7.ps1 (Join-Path $S 'server.ps1') -Force; '{"v":7}' | Set-Content (Join-Path $S 'version.json') -Encoding ASCII   # his laptop right now: a blocked version 7
Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+(Join-Path $S 'server.ps1')+'"') -WindowStyle Hidden; Start-Sleep 6; Is 'version 7 is blocked here too (same as the laptop)' (-not (Up)) '' }
'=== the page installs version 10'; $out=node jarvis\solo\tests\win\install.js 2>&1; $code=$LASTEXITCODE; $out | ForEach-Object { "   $_" }; Is 'install' ($code -eq 0) ''; Is 'engine answers' (Up) ''
Start-Sleep 8; $ed=@(Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like '*--app=http://127.0.0.1:7777*' }).Count; Is 'the window opened by itself' ($ed -gt 0) ''
foreach($p in @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Jarvis Solo.lnk'),(Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\JarvisSolo.vbs'))){ Is 'there' (Test-Path $p) $p }
'=== his icon with everything closed (no old Jarvis, engine off)'
Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force; '1' | Set-Content (Join-Path $S 'stop-server') -Encoding ASCII; for($i=0;$i -lt 24 -and (Up);$i++){ Start-Sleep -Milliseconds 500 }; Is 'engine is off' (-not (Up)) "after $($i/2) s"
Start-Sleep 1; '1' | Set-Content (Join-Path $S 'stop-server') -Encoding ASCII; Start-Sleep 1   # an old stop note Windows never let go of
$t0=Get-Date; Invoke-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Jarvis Solo.lnk'); $w=$false; for($i=0;$i -lt 90;$i++){ if(@(Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like '*--app=http://127.0.0.1:7777*' }).Count){ $w=$true; break }; Start-Sleep -Milliseconds 500 }
$took=[math]::Round(((Get-Date)-$t0).TotalSeconds,1); Start-Sleep 3; Is 'double-clicking the star opens Solo, and an old stop note does not close it' ($w -and (Up)) "after $took s"
if($mode -eq 'soak'){ $d=0; for($k=1;$k -le 78;$k++){ Start-Sleep 10; if(-not (Up)){ $d=$k*10; break } }; Is 'still running after 13 minutes' ($d -eq 0) "$d"; Get-ChildItem (Join-Path $J 'backups') -ErrorAction SilentlyContinue | ForEach-Object { "   backup $($_.Name) $($_.Length)" }; "   clean: $(Get-Content (Join-Path $J 'solo-db\clean.json') -Raw -ErrorAction SilentlyContinue)"; "   update: $(Get-Content (Join-Path $J 'solo-db\update.json') -Raw -ErrorAction SilentlyContinue)" }
else{
 '=== a real session in Edge'; Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force
 $td=Join-Path $env:TEMP 'pw'; New-Item -ItemType Directory -Force $td | Out-Null; Push-Location $td; cmd /c "npm init -y >nul 2>&1 & npm i playwright-core@1.56 --silent >nul 2>&1"; Pop-Location
 if($mode -eq 'brain'){ $z=Join-Path $env:TEMP 'ollama.zip'; curl.exe -sL -o $z https://github.com/ollama/ollama/releases/latest/download/ollama-windows-amd64.zip; $od=Join-Path $env:LOCALAPPDATA 'Programs\Ollama'; Expand-Archive $z $od -Force; Remove-Item $z; $ox=Join-Path $od 'ollama.exe'
  # like his laptop: the old brain is there, its program is off; Solo has to start it, fetch the new brain and drop the old one by itself
  $sv=Start-Process $ox -ArgumentList 'serve' -WindowStyle Hidden -PassThru; Start-Sleep 5; cmd /c "`"$ox`" pull qwen3:4b >nul 2>&1"; & $ox list; taskkill /T /F /PID $sv.Id | Out-Null; Start-Sleep 3
  $pf=[regex]::Match([IO.File]::ReadAllText('jarvis\jarvis.html'),"(?s)const LPROFILE=(.{200,9000}?);\r?\n").Length; "   profile chars $pf" }
 node jarvis\solo\tests\fixture.js (Join-Path $J 'solo-db\export.json')
 $env:NODE_PATH=Join-Path $td 'node_modules'; node jarvis\solo\tests\win\session.js $mode 2>&1 | ForEach-Object { "$_" }; if($LASTEXITCODE){ $script:bad++ }
 if($mode -eq 'brain'){ & $ox list }
 '=== the other scripts under antivirus'
 $study=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([regex]::Match([IO.File]::ReadAllText('jarvis\jarvis.html'),"const LPS='([^']+)'").Groups[1].Value)); [IO.File]::WriteAllText((Join-Path $B 'study.ps1'),$study)
 foreach($n in 'ears.ps1','mouth.ps1','study.ps1'){ $p=Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+(Join-Path $B $n)+'"') -RedirectStandardOutput o.txt -RedirectStandardError e.txt -PassThru -NoNewWindow; Start-Sleep 7; $x=[string](Get-Content o.txt,e.txt -Raw); Is "$n is allowed" ($x -notmatch 'malicious') ($x -replace '\s+',' ').Substring(0,[math]::Min(160,($x -replace '\s+',' ').Length)); if(-not $p.HasExited){ $p.Kill() } } }
$sl=@(Get-Content (Join-Path $J 'solo-db\slow.log') -ErrorAction SilentlyContinue | ForEach-Object { if($_ -match '^\S+ (\w+) (\d+) ms' -and $matches[1] -notin 'hands','clean','selftest','brainup','app','check','start'){ [int]$matches[2] } } | Sort-Object -Descending)
Is 'the engine was never held up over 8 seconds' (-not $sl.Count -or $sl[0] -lt 8000) "worst $($sl[0]) ms, over 1 s: $($sl.Count)"
'slow moments:'; Get-Content (Join-Path $J 'solo-db\slow.log') -ErrorAction SilentlyContinue | Select-Object -Last 25; "laptop meter: $(Get-Content (Join-Path $J 'brain\gov.json') -Raw -ErrorAction SilentlyContinue)"
'=== what the antivirus caught'; $hits=@(Get-MpThreatDetection | Sort-Object InitialDetectionTime | ForEach-Object { $_.Resources }); $hits | ForEach-Object { "   $_" }
Is 'antivirus caught only the old version 7' ($hits.Count -le [int](Test-Path jarvis\solo\tests\win\blocked7.ps1)) "$($hits.Count)"
"RESULT bad=$script:bad"; if($script:bad){ exit 1 }
