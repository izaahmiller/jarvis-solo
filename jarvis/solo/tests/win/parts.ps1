# the v9 parts (identity, spending, night loop and training, store worker, tools, restore, laptop guard, command center, tuning and locked keys)
# on real Windows: the real engine and helpers in Windows PowerShell 5.1, with a stand-in brain, Kaggle and store on this machine
$ErrorActionPreference='Continue'; $script:bad=0; tzutil /s 'Eastern Standard Time'
$J=Join-Path $env:USERPROFILE 'Documents\Jarvis'; $S=Join-Path $J 'solo'; New-Item -ItemType Directory -Force $S,(Join-Path $J 'solo-db\bridge'),(Join-Path $J 'brain\mouth') | Out-Null
$T='jarvis\solo\tests'; Copy-Item jarvis\solo\server.ps1,jarvis\solo\index.html,jarvis\learner\hands.ps1,jarvis\learner\mind.ps1,jarvis\learner\store.ps1 $S -Force; Copy-Item jarvis\train\jarvis-train.ipynb (Join-Path $S 'train.ipynb') -Force; Copy-Item jarvis\learner\ears.ps1,jarvis\learner\mouth.ps1 (Join-Path $J 'brain') -Force
function Put($n,$t){ [IO.File]::WriteAllText((Join-Path $S $n),$t) }
Put 'version.json' '{"v":13}'; Put 'mind-test.json' '{"base":"http://127.0.0.1:8097/kg"}'; Put 'store-test.json' '{"base":"http://127.0.0.1:8097/gr"}'; Put 'web-test.json' '{"base":"http://127.0.0.1:8098"}'
$env:EXPORT=Join-Path $env:TEMP 'export.json'; node "$T\fixture.js" $env:EXPORT; $env:MODELS=Join-Path $env:TEMP 'models.txt'
$bin=Join-Path $env:TEMP 'fakebin'; New-Item -ItemType Directory -Force $bin | Out-Null; [IO.File]::WriteAllText((Join-Path $bin 'ollama.cmd'),"@node `"$((Resolve-Path "$T\fakeollama.js").Path)`" %*`r`n"); $env:PATH="$bin;$env:PATH"; $env:JARVIS_TEST='1'
$td=Join-Path $env:TEMP 'pw'; New-Item -ItemType Directory -Force $td | Out-Null; Push-Location $td; cmd /c "npm init -y >nul 2>&1 & npm i playwright-core@1.56 --silent >nul 2>&1"; Pop-Location; $env:NODE_PATH=Join-Path $td 'node_modules'; $env:PW_CHANNEL='msedge'
foreach($f in 'mockollama.js','mockweb.js','mocksvc.js'){ Start-Process node -ArgumentList "$T\$f" -WindowStyle Hidden }
Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+(Join-Path $S 'server.ps1')+'"') -WindowStyle Hidden -RedirectStandardError (Join-Path $env:TEMP 'srv.txt')
$t0=Get-Date; $up=$false; while(-not $up -and ((Get-Date)-$t0).TotalSeconds -lt 180){ try{ $c=New-Object Net.Sockets.TcpClient; $c.Connect('127.0.0.1',7777); $c.Close(); $up=$true }catch{ Start-Sleep -Milliseconds 300 } }; "engine up $up after $([math]::Round(((Get-Date)-$t0).TotalSeconds,1)) s"
if(-not $up){ Get-Content (Join-Path $env:TEMP 'srv.txt'),(Join-Path $S 'server.json') -ErrorAction SilentlyContinue; Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ForEach-Object { $_.CommandLine }; exit 1 }
foreach($s in 'I','S','C','G','U','T','R','W','N'){ Set-Content $env:MODELS '' ; $o=node "$T\v9.test.js" $env:USERPROFILE 7777 $s 2>&1 | ForEach-Object { "$_" }; $o; if($LASTEXITCODE){ $script:bad++ } }
# the big brain: a small program that only passes everything to the stand-in, put where Anthropic's installer puts the real one
$cb=Join-Path $env:USERPROFILE '.local\bin'; New-Item -ItemType Directory -Force $cb | Out-Null; $ce=Join-Path $cb 'claude.exe'
Add-Type -OutputType ConsoleApplication -OutputAssembly $ce -TypeDefinition ('using System;using System.Diagnostics;class P{static int Main(){string c=Environment.CommandLine;int i=c.StartsWith("\"")?c.IndexOf((char)34,1)+1:c.IndexOf(" ");string r=i>0&&i<c.Length?c.Substring(i):"";var p=new ProcessStartInfo("node","\"'+((Resolve-Path "$T\fakeclaude.js").Path -replace '\\','\\')+'\""+r);p.UseShellExecute=false;var q=Process.Start(p);q.WaitForExit();return q.ExitCode;}}')
$env:PHONE_REAL='1'; foreach($f in 'big','call','chat','phone'){ $o=node "$T\$f.test.js" $env:USERPROFILE 7777 2>&1 | ForEach-Object { "$_" }; $o; if($LASTEXITCODE){ $script:bad++ } }; Remove-Item $ce -Force -ErrorAction SilentlyContinue
# the real program from Windows' own installer: it lands where the engine looks, starts, and says nobody is signed in
if(Get-Command winget -CommandType Application -ErrorAction SilentlyContinue){ $o=node "$T\install.test.js" $env:USERPROFILE 7777 2>&1 | ForEach-Object { "$_" }; $o; if($LASTEXITCODE){ $script:bad++ }; $rc=@((Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\claude.exe'),(Join-Path $cb 'claude.exe')) | Where-Object { Test-Path $_ } | Select-Object -First 1; "real program at: $rc"; if($rc){ & $rc --version; & $rc auth status } else { 'REAL CLAUDE NOT FOUND WHERE THE ENGINE LOOKS'; $script:bad++ } } else { 'no winget on this machine, real install not tested' }
$o=node "$T\update.test.js" $env:USERPROFILE 7777 2>&1 | ForEach-Object { "$_" }; $o; if($LASTEXITCODE){ $script:bad++ }
Get-Content (Join-Path $env:TEMP 'srv.txt') -ErrorAction SilentlyContinue | Select-Object -Last 15
'slow moments:'; Get-Content (Join-Path $J 'solo-db\slow.log') -ErrorAction SilentlyContinue
'=== what the antivirus caught'; $h=@(Get-MpThreatDetection | ForEach-Object { $_.Resources }); $h; if($h.Count){ $script:bad++ }
"RESULT bad=$script:bad"; if($script:bad){ exit 1 }
