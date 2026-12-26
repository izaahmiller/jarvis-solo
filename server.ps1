# JARVIS server: runs Jarvis on this laptop. Two brains: Claude (his own plan, when he connected it) and a free one that lives here and works offline.
# Serves the app at http://127.0.0.1:7777 (this computer only, never the network), and gives the app its hands:
# open sites/apps, volume, reminders, notifications, voice (talks to ears.ps1/mouth.ps1), screen hands, and a local data store.
# Safety: every /api call needs the secret token baked into the app page, so no website can drive it.
# No passwords, no money, no deleting his files: it can only write inside Documents\Jarvis.
$SV=14
$ErrorActionPreference='Continue'; $ProgressPreference='SilentlyContinue'
$SEP=[IO.Path]::DirectorySeparatorChar
$root=Join-Path (Join-Path $env:USERPROFILE 'Documents') 'Jarvis'; $app=Join-Path $root 'solo'; $dbd=Join-Path $root 'solo-db'; $bd=Join-Path $root 'brain'
foreach($d in @($app,$dbd,$bd,(Join-Path $dbd 'rem'),(Join-Path $dbd 'mind'),(Join-Path $root 'My Files'),(Join-Path $bd 'mouth'))){ New-Item -ItemType Directory -Force -Path $d | Out-Null }
$tokF=Join-Path $app 'token.txt'
if(-not (Test-Path $tokF)){ [guid]::NewGuid().ToString('N') | Set-Content $tokF -Encoding ASCII }
$TOK=([IO.File]::ReadAllText($tokF)).Trim()
$PORT=7777
$created=$false; $mx=New-Object System.Threading.Mutex($true,'Local\JarvisSoloServer',[ref]$created)
if(-not $created){ exit }                       # already running
# a stop note left over from before this engine started is not for this engine. (Windows can hold the note for a moment, so the old engine may fail to remove it.)
$stopF=Join-Path $app 'stop-server'
function DropStop{ for($i=0;$i -lt 30 -and (Test-Path $stopF);$i++){ try{ Remove-Item -LiteralPath $stopF -Force -ErrorAction Stop }catch{ Start-Sleep -Milliseconds 100 } } }
try{ if((Test-Path $stopF) -and (Get-Item -LiteralPath $stopF).LastWriteTime -lt (Get-Process -Id $PID).StartTime){ DropStop } }catch{}
$U8=New-Object System.Text.UTF8Encoding($false)
# anything that holds this server up for over a second is written down
function Slow($n,$t){ $ms=[int]((Get-Date)-$t).TotalMilliseconds; if($ms -ge 1000){ try{ [IO.File]::AppendAllText((Join-Path $dbd 'slow.log'),((Get-Date).ToString('s')+' '+$n+' '+$ms+" ms`n"),$U8) }catch{} } }
$L1=[Text.Encoding]::GetEncoding(28591)
$stF=Join-Path $app 'server.json'
function Beat($s){ try{ @{at=(Get-Date).ToUniversalTime().ToString('o');v=$SV;state=$s;port=$PORT} | ConvertTo-Json -Compress | Set-Content $stF -Encoding UTF8 }catch{} }
Beat 'starting'; $script:procAt=(Get-Process -Id $PID).StartTime; Slow 'check' $script:procAt   # Windows checks a new version of this file before its first run, which can take a minute. This marks when that is over

# ---------- paths: only inside Documents\Jarvis ----------
function SafePath($p){
 $p=[string]$p; if(-not $p){ throw 'no path' }
 if($p -match '^[A-Za-z]:|^[\\/]'){ throw 'only paths inside Documents\Jarvis' }
 $p=$p -replace '[\\/]',[string]$SEP
 $full=[IO.Path]::GetFullPath((Join-Path $root $p))
 if(-not $full.StartsWith($root+$SEP,[StringComparison]::OrdinalIgnoreCase)){ throw 'only paths inside Documents\Jarvis' }
 return $full }

# write to a temp file first, then swap it in, so a crash or power cut never leaves half a file
function WriteSafe($f,$text){ $t=$f+'.tmp'; [IO.File]::WriteAllText($t,$text,$U8); Move-Item -LiteralPath $t -Destination $f -Force }

# ---------- volume through Windows Core Audio (no key presses) ----------
$script:volOK=$false
function Vol($op,$level){
 if(-not $script:volOK){
  Add-Type 'using System;using System.Runtime.InteropServices;[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]interface V{int a();int b();int c();int d();int SetV(float f,IntPtr g);int e();int GetV(out float f);int f();int g();int h();int i();int SetM(int m,IntPtr g);int GetM(out int m);}[Guid("D666063F-1587-4E43-81F1-B948E807363F"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]interface M{int Act(ref Guid g,int c,IntPtr p,out V v);}[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]interface E{int a();int Get(int d,int r,out M m);}[ComImport,Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]class C{}public class JSoloVol{static V G(){M m;((E)new C()).Get(0,1,out m);var g=typeof(V).GUID;V v;m.Act(ref g,23,IntPtr.Zero,out v);return v;}public static float R(){float f;G().GetV(out f);return f;}public static void S(float f,int m){var v=G();v.SetV(f,IntPtr.Zero);v.SetM(m,IntPtr.Zero);}}'
  $script:volOK=$true }
 $cur=[JSoloVol]::R()
 switch($op){ 'up'{ $n=[math]::Min(1,$cur+0.1); [JSoloVol]::S($n,0) } 'down'{ $n=[math]::Max(0,$cur-0.1); [JSoloVol]::S($n,0) }
  'mute'{ $n=$cur; [JSoloVol]::S($cur,1) } 'unmute'{ $n=$cur; [JSoloVol]::S($cur,0) }
  'probe'{ $n=$cur } 'set'{ $n=[math]::Max(0,[math]::Min(1,[double]$level/100)); [JSoloVol]::S($n,0) } default{ throw 'volume: up, down, mute, unmute or set' } }
 return @{volume=[math]::Round($n*100);muted=($op -eq 'mute')} }

# ---------- apps ----------
function OpenApp($name){
 $n=([string]$name).Trim(); if($n -notmatch '^[\w .+&''-]{1,60}$'){ throw 'bad app name' }
 # everyday names he might say for built-in apps
 $al=@{'notebook'='Notepad';'note pad'='Notepad';'notepad'='Notepad';'calc'='Calculator';'calculator'='Calculator';'word'='Word';'excel'='Excel';'powerpoint'='PowerPoint';'paint'='Paint';'camera'='Camera';'photos'='Photos';'snipping tool'='Snipping Tool';'clock'='Clock';'edge'='Microsoft Edge';'chrome'='Google Chrome';'store'='Microsoft Store';'task manager'='Task Manager';'control panel'='Control Panel'}
 $k=$n.ToLower(); if($al.ContainsKey($k)){ $n=$al[$k] }
 if($k -match '^(file explorer|files|explorer|my files|this pc)$'){ Start-Process explorer.exe; return @{opened='File Explorer'} }
 if($k -match '^(windows )?settings$'){ Start-Process 'ms-settings:'; return @{opened='Settings'} }
 $a=Get-StartApps | Where-Object { $_.Name -eq $n } | Select-Object -First 1
 if(-not $a){ $a=Get-StartApps | Where-Object { $_.Name -like ('*'+$n+'*') } | Sort-Object { $_.Name.Length } | Select-Object -First 1 }
 if(-not $a){ throw ("I can't find an app called "+$n+" on this laptop") }
 Start-Process ('shell:AppsFolder\'+$a.AppID); return @{opened=$a.Name} }
function CloseApp($name){
 $n=([string]$name).Trim(); if($n -notmatch '^[\w .+&''-]{1,60}$'){ throw 'bad app name' }
 $w=@(Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.ProcessName -notmatch '^(explorer|msedge-jarvis)$' -and $_.MainWindowTitle -notmatch '^Jarvis' })
 $p=@($w | Where-Object { $_.ProcessName -like ('*'+$n.Replace(' ','')+'*') })
 if(-not $p.Count){ $p=@($w | Where-Object { $_.MainWindowTitle -like ('*'+$n+'*') }); if($p.Count -ne 1){ throw ($n+" isn't open") } }
 foreach($x in $p){ [void]$x.CloseMainWindow() }
 # still there after a moment: it is asking about unsaved work, and that answer is his
 $ask=$false; for($i=0;$i -lt 8;$i++){ Start-Sleep -Milliseconds 200; $ask=$false; foreach($x in $p){ try{ $x.Refresh(); if(-not $x.HasExited -and $x.MainWindowHandle -ne 0){ $ask=$true } }catch{} }; if(-not $ask){ break } }
 return @{closed=$p.Count;asking=$ask} }

# ---------- notifications (a small Windows pop-up, in its own process so the server never waits) ----------
function Notify($text){
 $t=([string]$text).Replace("'","''"); if($t.Length -gt 240){ $t=$t.Substring(0,240) }
 $cmd="Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; `$n=New-Object System.Windows.Forms.NotifyIcon; `$n.Icon=[System.Drawing.SystemIcons]::Information; `$n.Visible=`$true; `$n.ShowBalloonTip(8000,'Jarvis','$t',[System.Windows.Forms.ToolTipIcon]::Info); Start-Sleep 9; `$n.Dispose()"
 Start-Process powershell -WindowStyle Hidden -ArgumentList @('-NoProfile','-Command',$cmd) | Out-Null }

# ---------- voice: the same free laptop ears/mouth as before ----------
$script:mseq=0
function Say($text){ $ms=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); if($ms -le $script:mseq){ $ms=$script:mseq+1 }; $script:mseq=$ms
 [IO.File]::WriteAllText((Join-Path (Join-Path $bd 'mouth') ([string]$ms+'.txt')),[string]$text,$U8); return @{queued=$ms} }
function Hush{ [IO.File]::WriteAllText((Join-Path $bd 'hush'),[string][DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(),$U8); return @{ok=$true} }
function Running($pat){ try{ return @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like $pat }).Count -gt 0 }catch{ return $false } }
function StartVoice{
 $su=Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'; $out=@{}
 foreach($k in @('Ears','Mouth')){ $f=Join-Path $su ('Jarvis'+$k+'.vbs'); $pat='*\'+$k.ToLower()+'.ps1*'
  if(Running $pat){ $out[$k]='running' } elseif(Test-Path $f){ Start-Process wscript -ArgumentList ('"'+$f+'"') | Out-Null; $out[$k]='started' } else { $out[$k]='not installed' } }
 # the night learner belongs to Solo: started here if it is not running
 $lf=Join-Path $bd 'study.ps1'; if(Test-Path $lf){ if(Running '*\study.ps1*'){ $out['Learner']='running' } else { Start-Process powershell -WindowStyle Hidden -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',('"'+$lf+'"')) | Out-Null; $out['Learner']='started' } }
 return $out }
# ---------- helpers that run one job each in their own process, so this server never waits: the brain trainer and his store ----------
$script:jobP=@{}
$HELPERS=@{mind=@('mind.ps1','mind','^(key|push|poll|fetch|create|rm)$');store=@('store.ps1','store','^(check|list|price|sales)$')}
function RunJob($k,$b){ $d=$HELPERS[$k]; $op=[string]$b.op; if($op -notmatch $d[2]){ throw 'bad job' }
 if($script:jobP[$k] -and -not $script:jobP[$k].HasExited){ return @{busy=$true} }
 $f=Join-Path $app $d[0]; if(-not (Test-Path $f)){ throw 'that helper is not installed yet' }; Gate $k $op ([string]$b.name)
 $od=Join-Path $dbd $d[1]; New-Item -ItemType Directory -Force -Path $od | Out-Null; Remove-Item (Join-Path $od ('op-'+$op+'.json')) -Force -ErrorAction SilentlyContinue
 $a=@('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+$f+'"'),'-op',$op); if([string]$b.name -match '^[\w.:-]{2,60}$'){ $a+=@('-name',[string]$b.name) }; if($k -eq 'mind' -and [string]$b.base -match '^[\w.:/-]{3,80}$'){ $a+=@('-base',[string]$b.base) }
 $tf=Join-Path $app ($k+'-test.json'); if(Test-Path $tf){ try{ $x=[string]([IO.File]::ReadAllText($tf) | ConvertFrom-Json).base; if($x -match '^http://127\.0\.0\.1:\d+(/[\w/]*)?$'){ $a+=@('-api',$x) } }catch{} }
 $exe=(Get-Process -Id $PID).Path; if(-not $exe){ $exe='powershell' }; $sp=@{FilePath=$exe;ArgumentList=$a;PassThru=$true}; if($env:OS -eq 'Windows_NT'){ $sp.WindowStyle='Hidden' }
 $script:jobP[$k]=Start-Process @sp; return @{started=$true} }
# ---------- the big brain: Anthropic's own Claude Code program, unchanged, signed in by him with the plan he already has ----------
# This engine only starts it, hands over the question, and passes its words and requests to the window. It never sees or stores his sign-in.
# Every request it makes (a command, a file, a click) comes back through /mcp to the window, where the rules and his on-screen yes live.
$bgd=Join-Path $dbd 'big'; $wsd=Join-Path $root 'workshop'; $MTOK=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
$script:bigP=@{}; $script:calls=New-Object System.Collections.ArrayList; $script:callN=0; $script:held=$null
# Windows' installer makes a shortcut in Links only on some laptops. On the others the program stays in its own Packages folder and only the
# saved PATH is changed, which an engine that is already running never sees. So all of those places are checked, every time.
function BigExe{ $c=@(); if($env:OS -eq 'Windows_NT'){ $c+=Join-Path $env:USERPROFILE '.local\bin\claude.exe'; if($env:LOCALAPPDATA){ $c+=Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\claude.exe'; $c+=@(Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\Anthropic.ClaudeCode_*\claude.exe') -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) }
  # the claude.exe in WindowsApps is the desktop app, not this program, so that folder is skipped
  foreach($w in 'User','Machine'){ foreach($d in ([string][Environment]::GetEnvironmentVariable('Path',$w)).Split(';')){ $d=[Environment]::ExpandEnvironmentVariables($d.Trim().Trim('"')); if($d -match '^[A-Za-z]:\\' -and $d -notmatch 'WindowsApps'){ $c+=$d.TrimEnd('\')+'\claude.exe' } } }; $g=Get-Command 'claude.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 } else { $g=Get-Command 'claude' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 }
 foreach($p in $c){ if(Test-Path -LiteralPath $p){ return $p } }; if($g -and $g.Source -notmatch 'WindowsApps'){ return $g.Source }; return $null }
# how the install is going, in the installer's own words, so the window can show it
function InstallState{ $p=$script:inst; if(-not $p){ return $null }; $t=''; foreach($f in 'install.out','install.err'){ try{ $h=New-Object IO.FileStream((Join-Path $bgd $f),[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)); try{ $r=New-Object IO.StreamReader($h,$U8); $t+=$r.ReadToEnd()+"`n" }finally{ $h.Dispose() } }catch{} }
 $x=$p.HasExited; $m=[regex]::Matches($t,'(\d{1,3})\s?%|([\d.]+) ?([KMG]B) ?/ ?([\d.]+) ?([KMG]B)'); $n=''; if($m.Count){ $n=$m[$m.Count-1].Value }
 $l=@($t -split '[\r\n]+' | ForEach-Object { ($_ -replace '[^\x20-\x7E]','').Trim() } | Where-Object { $_ -match '[A-Za-z]{3}' -and $_ -notmatch '[KMG]B ?/' }); $last=''; if($l.Count){ $last=[string]$l[-1]; if($last.Length -gt 220){ $last=$last.Substring(0,220) } }
 return @{run=(-not $x);code=$(if($x){ $p.ExitCode }else{ 0 });far=$n;last=$last} }
function BigStart($k,$al,$in){ $exe=BigExe; if(-not $exe){ throw 'Claude is not on this laptop yet' }
 foreach($d in @($bgd,$wsd)){ New-Item -ItemType Directory -Force -Path $d | Out-Null }
 $of=Join-Path $bgd ($k+'.out'); $ef=Join-Path $bgd ($k+'.err'); $if=Join-Path $bgd ($k+'.in'); foreach($f in @($of,$ef)){ Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }; [IO.File]::WriteAllText($if,[string]$in,$U8)
 # a paid API key left on this laptop would be charged per use, so it is never handed over: only his plan is used
 $old=@{}; foreach($n in @('ANTHROPIC_API_KEY','ANTHROPIC_AUTH_TOKEN','CLAUDE_CODE_USE_BEDROCK','CLAUDE_CODE_USE_VERTEX')){ $v=[Environment]::GetEnvironmentVariable($n); if($v){ $old[$n]=$v; [Environment]::SetEnvironmentVariable($n,$null) } }
 $a=@{FilePath=$exe;ArgumentList=$al;PassThru=$true;WorkingDirectory=$wsd;RedirectStandardInput=$if;RedirectStandardOutput=$of;RedirectStandardError=$ef}; if($env:OS -eq 'Windows_NT'){ $a.WindowStyle='Hidden' }
 try{ $p=Start-Process @a; $null=$p.Handle }finally{ foreach($n in $old.Keys){ [Environment]::SetEnvironmentVariable($n,$old[$n]) } }
 if($k -eq 'bg' -or $k -eq 'call'){ try{ $p.PriorityClass='BelowNormal' }catch{} }; $script:bigP[$k]=@{p=$p;at=(Get-Date);seen=(Get-Date)} }
# an update restarts the engine, so it waits while he is thinking, on a shift or getting a call ready
function BigBusy{ foreach($r in @($script:bigP.Values)){ try{ if(-not $r.p.HasExited){ return $true } }catch{} }; return $false }
function BigStop($k){ $r=$script:bigP[$k]; if($r -and -not $r.p.HasExited){ if($env:OS -eq 'Windows_NT'){ & (Join-Path $env:WINDIR 'System32\taskkill.exe') /PID $r.p.Id /T /F 2>$null | Out-Null } else { try{ $r.p.Kill($true) }catch{ try{ $r.p.Kill() }catch{} } } }
 foreach($x in @($script:calls)){ if($x.k -eq $k){ $script:calls.Remove($x); try{ $x.c.Close() }catch{} } } }
function BigTail($f,$from){ if(-not (Test-Path -LiteralPath $f)){ return @{text='';next=$from} }; $fs=New-Object IO.FileStream($f,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)); try{ $n=[math]::Min(4000000,$fs.Length-$from); if($n -le 0){ return @{text='';next=$from} }; [void]$fs.Seek($from,[IO.SeekOrigin]::Begin); $buf=New-Object byte[] $n; $g=$fs.Read($buf,0,$n) }finally{ $fs.Dispose() }
 $e=[Array]::LastIndexOf($buf,[byte]10,[math]::Max(0,$g-1)); if($e -lt 0){ return @{text='';next=$from} }; return @{text=$U8.GetString($buf,0,$e+1);next=($from+$e+1)} }
function Big($b){ $k=[string]$b.k; if($k -and $k -notmatch '^(fg|bg|call|auth|quick)$'){ throw 'bad run' }
 switch([string]$b.op){
  'find' { foreach($d in @($bgd,$wsd)){ New-Item -ItemType Directory -Force -Path $d | Out-Null }; return @{exe=[bool](BigExe);ws=$wsd;root=$root;home=$env:USERPROFILE;winget=[bool](Get-Command winget -CommandType Application -ErrorAction SilentlyContinue);inst=(InstallState)} }
  'auth' { BigStart 'auth' @('auth','status') ''; return @{started=$true} }
  # both of these open a window he can see. Windows' own installer gets the program; the sign-in page is Anthropic's
  'install' { if(-not $b.ok){ throw 'installing needs his yes first' }
   # second way, only when Windows' installer could not: Anthropic's own setup script from its own address, in a window he can see
   if([string]$b.way -eq 'direct'){ New-Item -ItemType Directory -Force -Path $bgd | Out-Null; $f=Join-Path $bgd 'anthropic-install.ps1'; [IO.File]::WriteAllBytes($f,(Fetch 'https://claude.ai/install.ps1')); foreach($n in 'install.out','install.err'){ Remove-Item (Join-Path $bgd $n) -Force -ErrorAction SilentlyContinue }; $script:inst=Start-Process 'powershell' -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+$f+'"')) -PassThru; $null=$script:inst.Handle; return @{started=$true} }
   $w=Get-Command winget -CommandType Application -ErrorAction SilentlyContinue; if(-not $w){ throw 'the Windows app installer (winget) is not on this laptop' }; if($script:inst -and -not $script:inst.HasExited){ return @{started=$true} }; New-Item -ItemType Directory -Force -Path $bgd | Out-Null; $al=@('install','--id','Anthropic.ClaudeCode','-e','--accept-source-agreements','--accept-package-agreements'); $sp=@{FilePath='winget';ArgumentList=$al;PassThru=$true;RedirectStandardOutput=(Join-Path $bgd 'install.out');RedirectStandardError=(Join-Path $bgd 'install.err')}; if($env:OS -eq 'Windows_NT'){ $sp.WindowStyle='Hidden' }; $script:inst=Start-Process @sp; $null=$script:inst.Handle; return @{started=$true} }
  'login' { $x=BigExe; if(-not $x){ throw 'Claude is not on this laptop yet' }; Start-Process $x -ArgumentList @('auth','login','--claudeai') | Out-Null; return @{started=$true} }
  'ask' { if($script:bigP[$k] -and -not $script:bigP[$k].p.HasExited){ return @{busy=$true} }
   $al=@('-p','--output-format','stream-json','--verbose','--include-partial-messages','--setting-sources','""')
   if([string]$b.model -match '^[a-z]{3,12}$'){ $al+=@('--model',[string]$b.model); if([string]$b.model -ne 'sonnet'){ $al+=@('--fallback-model','sonnet') } }
   if([string]$b.effort -match '^(low|medium|high|xhigh|max)$'){ $al+=@('--effort',[string]$b.effort) }
   $q=[string][char]34; $al+=@('--append-system-prompt-file',($q+(Join-Path $bgd ($k+'-system.md'))+$q))
   if([string]$b.resume -match '^[0-9a-f-]{36}$'){ $al+=@('--resume',[string]$b.resume) }
   if($k -eq 'quick'){ $al+=@('--tools','""','--strict-mcp-config','--no-session-persistence') } else {
    $mc=Join-Path $bgd ('mcp-'+$k+'.json'); New-Item -ItemType Directory -Force -Path $bgd | Out-Null; [IO.File]::WriteAllText($mc,('{"mcpServers":{"jarvis":{"type":"http","url":"http://127.0.0.1:'+$PORT+'/mcp/'+$k+'","headers":{"Authorization":"Bearer '+$MTOK+'"},"timeout":7200000}}}'),$U8)
    $al+=@('--mcp-config',($q+$mc+$q),'--permission-mode','manual','--permission-prompt-tool','mcp__jarvis__approve','--allowedTools','mcp__jarvis','--settings',($q+(Join-Path $bgd 'settings.json')+$q),'--tools',($q+'Read,Write,Edit,Glob,Grep,Bash,PowerShell,WebSearch,WebFetch,Agent,Task,TaskCreate,TaskUpdate,TaskList,ToolSearch'+$q)); if(-not $b.conn){ $al+='--strict-mcp-config' } }
   BigStart $k $al ([string]$b.prompt); return @{started=$true} }
  'get' { $r=$script:bigP[$k]; if(-not $r){ return @{text='';next=0;done=$true;gone=$true} }; $r.seen=Get-Date; $x=$r.p.HasExited; $t=BigTail (Join-Path $bgd ($k+'.out')) ([int64]$b.from)
   $cl=@(); foreach($q in @($script:calls)){ if($q.k -eq $k -and -not $q.sent){ $q.sent=$true; $cl+=@{n=$q.n;body=$q.body} } }
   $er=''; if($x){ try{ $er=[IO.File]::ReadAllText((Join-Path $bgd ($k+'.err'))); if($er.Length -gt 600){ $er=$er.Substring(0,600) } }catch{} }
   return @{text=$t.text;next=$t.next;done=($x -and -not $t.text);calls=@($cl);err=$er} }
  'ans' { foreach($q in @($script:calls)){ if($q.n -eq [int]$b.n){ $script:calls.Remove($q); try{ $s=$q.c.GetStream(); $z=$U8.GetBytes("event: message`ndata: "+'{"jsonrpc":"2.0","id":'+$q.id+',"result":'+([string]$b.result -replace '[\r\n]+',' ')+"}`n`n"); $s.Write($z,0,$z.Length); $s.Flush() }finally{ try{ $q.c.Close() }catch{} }; return @{ok=$true} } }; return @{gone=$true} }
  'stop' { BigStop $k; return @{ok=$true} }
  default { throw 'bad big op' } } }
# the brain's own door: a one-time key per start, and nothing in here acts. It only writes a request down for the window
function Mcp($c,$s,$path,$H,[byte[]]$body){ $k=$path.Substring(5); if($k -notmatch '^(fg|bg|call)$' -or [string]$H['authorization'] -cne ('Bearer '+$MTOK)){ Send $s 403 'text/plain' ($U8.GetBytes('no')); return }
 $raw=$U8.GetString($body); $j=$raw | ConvertFrom-Json; $m=[string]$j.method; if($null -eq $j.id){ Send $s 202 'text/plain' (New-Object byte[] 0); return }
 $id=[string](ConvertTo-Json $j.id -Compress); $res=''
 switch($m){
  'initialize' { $pv=[string]$j.params.protocolVersion; if($pv -notmatch '^\d{4}-\d\d-\d\d$'){ $pv='2025-06-18' }; $res='{"protocolVersion":"'+$pv+'","capabilities":{"tools":{}},"serverInfo":{"name":"jarvis","version":"'+$SV+'"}}' }
  'tools/list' { $res='{"tools":'+[IO.File]::ReadAllText((Join-Path $bgd ('tools-'+$k+'.json')),$U8)+'}' }
  'ping' { $res='{}' }
  'tools/call' { $hb=$L1.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: text/event-stream`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n: wait`n`n"); $s.Write($hb,0,$hb.Length); $s.Flush(); $script:callN++; [void]$script:calls.Add(@{n=$script:callN;k=$k;id=$id;body=$raw;c=$c;sent=$false}); $script:held=$c; return } }
 if($res){ $o='{"jsonrpc":"2.0","id":'+$id+',"result":'+$res+'}' } else { $o='{"jsonrpc":"2.0","id":'+$id+',"error":{"code":-32601,"message":"not here"}}' }
 Send $s 200 'application/json' ($U8.GetBytes($o)) }
# waiting for his yes can take a while: a small heartbeat keeps the line open. A run nobody is watching any more is ended
function BigTick{ foreach($q in @($script:calls)){ try{ $z=$U8.GetBytes(": wait`n`n"); $s=$q.c.GetStream(); $s.Write($z,0,$z.Length); $s.Flush() }catch{ $script:calls.Remove($q); try{ $q.c.Close() }catch{} } }
 foreach($k in @($script:bigP.Keys)){ $r=$script:bigP[$k]; if($k -ne 'auth' -and -not $r.p.HasExited -and ((Get-Date)-$r.seen).TotalSeconds -gt 120){ BigStop $k; Audit 'B' 'ended a big brain job because the window was closed' 'done' } } }

# ---------- his own files: anything he drops in Documents\Jarvis\My Files is read into memory (text, Word, csv) ----------
function DocxText($p){ Add-Type -AssemblyName System.IO.Compression.FileSystem; $z=[IO.Compression.ZipFile]::OpenRead($p); try{ $e=$z.GetEntry('word/document.xml'); if(-not $e){ return '' }; $r=New-Object IO.StreamReader($e.Open(),[Text.Encoding]::UTF8); $x=$r.ReadToEnd(); $r.Close() }finally{ $z.Dispose() }
 $x=$x -replace '</w:p>',"`n`n" -replace '<w:tab/>',"`t" -replace '<w:br[^>]*/>',"`n" -replace '<[^>]+>',''; return [Net.WebUtility]::HtmlDecode($x) }
# a photo or file he drops into the chat: saved in the workshop, never a program or script
function Attach($name,[byte[]]$body){ $n=([Uri]::UnescapeDataString($name) -replace '(?s)^.*[\\/]','') -replace '[^\w .()\-]','_'; $n=$n.Trim(' ','.'); if($n.Length -gt 90){ $x=[IO.Path]::GetExtension($n); $n=$n.Substring(0,80).TrimEnd()+$x }; if(-not $n){ $n='file' }; if(-not $body -or $body.Length -eq 0){ throw 'that file is empty' }
 if($n -match '(?i)\.(exe|com|bat|cmd|ps1|psm1|vbs|vbe|js|jse|wsf|hta|msi|msix|appx|scr|lnk|url|reg|jar|cpl|inf|dll)$'){ throw 'programs and scripts do not go through the chat' }
 $d=Join-Path $wsd 'from-him'; New-Item -ItemType Directory -Force -Path $d | Out-Null; $b0=[IO.Path]::GetFileNameWithoutExtension($n); $x=[IO.Path]::GetExtension($n); $f=Join-Path $d $n; $i=2; while(Test-Path -LiteralPath $f){ $f=Join-Path $d ($b0+' '+$i+$x); $i++ }
 [IO.File]::WriteAllBytes($f,$body); $r=@{name=[IO.Path]::GetFileName($f);path=$f}; if($x -ieq '.docx'){ try{ $t=$f+'.txt'; [IO.File]::WriteAllText($t,(DocxText $f),$U8); $r.text=$t }catch{} }; return $r }
function MyFiles{ $o=@(); $n=0; $skip=@(); foreach($f in @(Get-ChildItem (Join-Path $root 'My Files') -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)){
  if($f.Extension -notmatch '(?i)^\.(txt|md|csv|log|docx|json)$'){ $skip+=$f.Name; continue }; if($n -gt 6000000){ $skip+=$f.Name; continue }
  try{ $t=$(if($f.Extension -eq '.docx'){ DocxText $f.FullName }else{ [IO.File]::ReadAllText($f.FullName) }); if($t.Length -gt 400000){ $t=$t.Substring(0,400000) }; $n+=$t.Length; $o+=@{name=$f.FullName.Substring((Join-Path $root 'My Files').Length+1);text=[string]$t} }catch{ $skip+=$f.Name } }
 return @{files=@($o);skipped=@($skip);folder=(Join-Path $root 'My Files')} }
# ---------- night: 8pm to 10am. If he closed the window and left the laptop alone, open it so the night learning can run ----------
function Night{ $h=(Get-Date).Hour; return ($h -ge 20 -or $h -lt 10) }
function IdleMinutes{ if($script:JL){ return $script:JL::Idle() }; return 0 }
# ---------- LAPTOP FIRST: measures the laptop every 10 seconds and decides how much Jarvis may do in the background.
# bg 0 = nothing in the background, 2 = background work allowed. It only ever slows down or stops Jarvis's own work, never another program. ----------
$govF=Join-Path $bd 'gov.json'; $govSF=Join-Path $dbd 'gov-settings.json'; $GOVDEF=@{mode='auto';until=0;minFreeGB=2.0;minDiskGB=15;maxTemp=85;otherCpu=45;studyHours=4}
$script:gv=@{at=[datetime]::MinValue;cpuT=$null;busyN=0;strayN=0;temp=$null;tempAt=[datetime]::MinValue;tempFail=0;last=$null;told=@{};cores=0;ollT=$null;ollAt=$null}
function GovSettings{ $c=$GOVDEF.Clone(); if(Test-Path $govSF){ try{ $j=([IO.File]::ReadAllText($govSF)).TrimStart([char]0xFEFF) | ConvertFrom-Json; foreach($k in @($GOVDEF.Keys)){ if($null -ne $j.$k){ $c[$k]=$j.$k } } }catch{} }
 if($c.mode -ne 'auto' -and [int64]$c.until -gt 0 -and [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() -gt [int64]$c.until){ $c.mode='auto' }; return $c }
# everything slow (compiling the meter, core count, heat) runs on its own thread, so this server never waits for Windows
$JLOADCS=@'
using System;using System.Runtime.InteropServices;
public class JLoad{
 [StructLayout(LayoutKind.Sequential)]struct M{public uint n;public uint load;public ulong tot;public ulong av;public ulong a;public ulong b;public ulong c;public ulong d;public ulong e;}
 [StructLayout(LayoutKind.Sequential)]struct P{public byte ac;public byte flag;public byte pct;public byte sys;public int left;public int full;}
 [StructLayout(LayoutKind.Sequential)]struct R{public int l;public int t;public int r;public int b;}
 [DllImport("kernel32.dll")]static extern bool GlobalMemoryStatusEx(ref M m);
 [DllImport("kernel32.dll")]static extern bool GetSystemTimes(out long i,out long k,out long u);
 [DllImport("kernel32.dll")]static extern bool GetSystemPowerStatus(out P p);
 [DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out R r);
 [DllImport("user32.dll")]static extern int GetSystemMetrics(int i);
 public static double[] Mem(){M m=new M();m.n=(uint)Marshal.SizeOf(typeof(M));GlobalMemoryStatusEx(ref m);return new double[]{m.av/1073741824.0,m.tot/1073741824.0};}
 public static long[] Cpu(){long i,k,u;GetSystemTimes(out i,out k,out u);return new long[]{i,k+u};}
 public static int[] Power(){P p;GetSystemPowerStatus(out p);return new int[]{p.ac,p.pct};}
 public static int[] Front(){IntPtr h=GetForegroundWindow();uint p=0;GetWindowThreadProcessId(h,out p);R r;GetWindowRect(h,out r);int f=(r.l<=0&&r.t<=0&&r.r>=GetSystemMetrics(0)&&r.b>=GetSystemMetrics(1))?1:0;return new int[]{(int)p,f};}
 [StructLayout(LayoutKind.Sequential)]struct L{public uint c;public uint t;}
 [DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);
 public static double Idle(){L l=new L();l.c=8;if(!GetLastInputInfo(ref l))return 0;return unchecked((uint)Environment.TickCount-l.t)/60000.0;}
}
'@
$script:gvP=$null; $script:gvA=$null; $script:JL=$null
function GovSlow{ $g=$script:gv
 if($script:gvA){ if(-not $script:gvA.IsCompleted){ return }; try{ $o=@($script:gvP.EndInvoke($script:gvA))[0]; if($o.type){ $script:JL=$o.type }; if($o.cores){ $g.cores=[int]$o.cores }; if($null -ne $o.temp){ $g.temp=$o.temp; $g.tempFail=0 }else{ $g.tempFail++ } }catch{ $g.tempFail++ }; try{ $script:gvP.Dispose() }catch{}; $script:gvA=$null; $script:gvP=$null }
 if($script:JL -and ($g.tempFail -ge 3 -or ((Get-Date)-$g.tempAt).TotalSeconds -lt 120)){ return }; $g.tempAt=Get-Date
 $p=[PowerShell]::Create(); [void]$p.AddScript({ param($cs,$want) $o=@{type=$null;cores=0;temp=$null}
  if($want){ $o.type=@(Add-Type $cs -PassThru | Where-Object { $_.Name -eq 'JLoad' })[0]; try{ $o.cores=[int]((Get-CimInstance Win32_Processor | Measure-Object NumberOfCores -Sum).Sum) }catch{} }
  # heat: Windows only shares it on some laptops. Three misses and it stops asking
  try{ $z=@(Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation -OperationTimeoutSec 5 -ErrorAction Stop | ForEach-Object { [double]$_.HighPrecisionTemperature/10-273.15 } | Where-Object { $_ -gt 5 -and $_ -lt 125 }); if($z.Count){ $o.temp=[int](($z | Measure-Object -Maximum).Maximum) } }catch{}
  return $o }).AddArgument($JLOADCS).AddArgument(-not $script:JL); $script:gvP=$p; $script:gvA=$p.BeginInvoke() }
function GovRead{ $g=$script:gv; $r=@{cpu=0;own=0;freeGB=99.0;totalGB=0.0;ac=$true;batt=-1;diskGB=999.0;full=$false;app='';idle=0.0;temp=$g.temp}
 if($env:JARVIS_TEST){ $f=Join-Path $app 'gov-test.json'; if(Test-Path $f){ $j=[IO.File]::ReadAllText($f) | ConvertFrom-Json; foreach($p in $j.PSObject.Properties){ $r[$p.Name]=$p.Value } }; if(-not $g.cores){ $g.cores=4 }; return $r }
 if($env:OS -ne 'Windows_NT'){ return $r }
 GovSlow; if(-not $script:JL){ return $r }
 $m=$script:JL::Mem(); $r.freeGB=[math]::Round($m[0],2); $r.totalGB=[math]::Round($m[1],1)
 $c=$script:JL::Cpu(); if($g.cpuT){ $d=$c[1]-$g.cpuT[1]; if($d -gt 0){ $r.cpu=[int](100*(1-($c[0]-$g.cpuT[0])/$d)) } }; $g.cpuT=$c
 $w=$script:JL::Power(); $r.ac=($w[0] -ne 0); if($w[1] -le 100){ $r.batt=$w[1] }
 $n=[Environment]::ProcessorCount; $t=0.0; foreach($p in @(Get-Process ollama*,llama* -ErrorAction SilentlyContinue)){ try{ $t+=$p.TotalProcessorTime.TotalSeconds }catch{} }
 $now=Get-Date; if($g.ollAt){ $s=($now-$g.ollAt).TotalSeconds; if($s -gt 0 -and $t -ge $g.ollT){ $r.own=[int][math]::Min(100,100*($t-$g.ollT)/($s*$n)) } }; $g.ollT=$t; $g.ollAt=$now
 $fw=$script:JL::Front(); if($fw[0]){ try{ $r.app=[string](Get-Process -Id $fw[0] -ErrorAction Stop).ProcessName }catch{} }; $r.full=($fw[1] -eq 1 -and $r.app -and $r.app -notmatch '^(explorer|LockApp|SearchHost|ShellExperienceHost)$')
 try{ $r.diskGB=[math]::Round((New-Object IO.DriveInfo($env:USERPROFILE.Substring(0,1))).AvailableFreeSpace/1GB,1) }catch{}; $r.idle=[math]::Round((IdleMinutes),1)
 if(-not $g.cores){ $g.cores=[math]::Max(1,[int]($n/2)) }; $r.temp=$g.temp
 return $r }
# the rules, kept apart from the measuring so they can be tested. hard = even something he started himself in the background has to wait
function GovRule($r,$c,$h,$busyN){ $o={ param($m,$w,$b,$x) @{mode=$m;why=$w;bg=$b;hard=[bool]$x} }
 if([double]$r.freeGB -lt [double]$c.minFreeGB){ return (& $o 'protect' ('memory is low ('+$r.freeGB+' GB free)') 0 $true) }
 if($null -ne $r.temp -and [int]$r.temp -ge [int]$c.maxTemp){ return (& $o 'protect' ('the laptop is hot ('+$r.temp+' C)') 0 $true) }
 if(-not $r.ac){ return (& $o 'protect' 'the laptop is on battery' 0 ([int]$r.batt -ge 0 -and [int]$r.batt -lt 25)) }
 if([double]$r.diskGB -lt 5){ return (& $o 'protect' ('the drive is almost full ('+$r.diskGB+' GB free)') 0 $true) }
 switch([string]$c.mode){ 'performance' { return (& $o 'performance' 'you turned it on' 0) } 'pause' { return (& $o 'paused' 'you paused background work' 0 $true) } 'idle' { return (& $o 'idle' 'you turned it on' 2) } 'maintenance' { return (& $o 'maintenance' 'you turned it on' 2) } 'normal' { return (& $o 'normal' 'you turned it on' 0) } }
 if($h -ge 10 -and $h -lt 20){ return (& $o 'performance' 'it is your dial day, 10am to 8pm' 0) }
 if($r.full -and [double]$r.idle -lt 30){ return (& $o 'performance' ($r.app+' is full screen') 0) }
 if($busyN -ge 2){ return (& $o 'performance' 'your other programs need the processor' 0) }
 if([double]$r.idle -lt 5){ return (& $o 'normal' 'you are using the laptop' 0) }
 return (& $o $(if($h -ge 20 -or $h -lt 10){'maintenance'}else{'idle'}) 'you are away and it is plugged in' 2) }
# until the meter is ready he counts as using the laptop, so nothing runs in the background
function Gov($force){ $g=$script:gv; if(-not $force -and $g.last -and ((Get-Date)-$g.at).TotalSeconds -lt 10){ return $g.last }; $g.at=Get-Date
 $c=GovSettings; $r=GovRead; if(([int]$r.cpu-[int]$r.own) -ge [int]$c.otherCpu){ $g.busyN++ }else{ $g.busyN=0 }
 $x=GovRule $r $c (Get-Date).Hour $g.busyN
 # his brain never gets every core: one stays free for his own programs
 $th=[math]::Max(2,$g.cores-1); $o=@{at=(Get-Date).ToUniversalTime().ToString('o');mode=$x.mode;why=$x.why;bg=$x.bg;hard=$x.hard;threads=$th;disk=([double]$r.diskGB -ge [double]$c.minDiskGB);r=$r;set=$c}
 $g.last=$o; try{ WriteSafe $govF ($o | ConvertTo-Json -Depth 4 -Compress) }catch{}
 # a brain left running with nobody waiting for it is let go, and so is one sitting in memory the laptop needs
 $bz=(AgoSecs (Join-Path $bd 'busy')) -lt 120; if(-not $bz -and $x.bg -eq 0 -and ([int]$r.own -ge 20 -or ($x.hard -and $r.freeGB -lt $c.minFreeGB))){ $g.strayN++ }else{ $g.strayN=0 }
 if($g.strayN -eq 6){ FreeBrain }
 GovTell $x $r $c; return $o }
function FreeBrain{ try{ $t=Invoke-RestMethod 'http://127.0.0.1:11434/api/ps' -TimeoutSec 3; foreach($m in @($t.models)){ [void](Invoke-RestMethod 'http://127.0.0.1:11434/api/generate' -Method Post -ContentType 'application/json' -Body (@{model=[string]$m.name;keep_alive=0} | ConvertTo-Json -Compress) -TimeoutSec 5) }; Audit 'B' 'let the brain out of memory to free up the laptop' 'done' }catch{} }
# tells him only when he can do something about it, once every 12 hours at most, and never closes anything itself
function GovTell($x,$r,$c){ $k='';$t=''; if([double]$r.freeGB -lt 1){ $script:gv.lowN=[int]$script:gv.lowN+1 }else{ $script:gv.lowN=0 }
 if($script:gv.lowN -ge 6){ $k='ram'; $top=''; try{ $top=[string](Get-Process -ErrorAction SilentlyContinue | Group-Object ProcessName | ForEach-Object { New-Object PSObject -Property @{n=$_.Name;m=($_.Group | Measure-Object WorkingSet64 -Sum).Sum} } | Sort-Object m -Descending | Select-Object -First 1).n }catch{}; $t='Memory is nearly full, so I stopped my own background work.'+$(if($top){' The biggest user is '+$top+'.'}) }
 elseif([double]$r.diskGB -lt 8){ $k='disk'; $t='Your drive has only '+$r.diskGB+' GB left. I stopped downloads. Say "clean up my computer" when you are ready.' }
 if(-not $k){ return }; $l=$script:gv.told[$k]; if($l -and ((Get-Date)-$l).TotalHours -lt 12){ return }; $script:gv.told[$k]=Get-Date; try{ Notify $t }catch{}; Audit 'A' $t 'told him' }
# ---------- the record of what Jarvis did and what allowed it ----------
function Audit($cls,$what,$res){ try{ [IO.File]::AppendAllText((Join-Path $dbd 'audit.jsonl'),((@{at=(Get-Date).ToUniversalTime().ToString('o');c=$cls;w=([string]$what);r=([string]$res)} | ConvertTo-Json -Compress)+"`n"),$U8) }catch{} }
# ---------- the gate for anything that leaves this laptop: every file is read and checked right before it goes. If a check fails or can't run, nothing is sent ----------
function Luhn($d){ $s=0; $a=$false; for($i=$d.Length-1;$i -ge 0;$i--){ $n=[int][string]$d[$i]; if($a){ $n*=2; if($n -gt 9){ $n-=9 } }; $s+=$n; $a=-not $a }; return ($s%10 -eq 0) }
function Gate($kind,$op,$name){ $files=@(); if($kind -eq 'mind' -and $op -eq 'push'){ $files=@('mind\pack.json') } elseif($kind -eq 'store' -and $op -eq 'list'){ $files=@(('store\'+$name+'.json'),('store\'+$name+'.html')) } else { return }
 $nf=Join-Path $dbd 'private-names.json'; $why=''; $hit=$null
 try{ if(-not (Test-Path $nf)){ throw 'the list of private names is missing' }; $pn=([IO.File]::ReadAllText($nf)).TrimStart([char]0xFEFF) | ConvertFrom-Json
  $nm=@($pn.clients); if($kind -eq 'store'){ $nm+=@($pn.people) }; $ok=@(); $af=Join-Path $dbd 'gate-allow.json'; if(Test-Path $af){ try{ $aj=[IO.File]::ReadAllText($af) | ConvertFrom-Json; $ok=@($aj | ForEach-Object { ([string]$_).ToLower() }) }catch{} }   # words he looked at and cleared himself; numbers and addresses can never be cleared
  $nm=@($nm | Where-Object { [string]$_ -match '^[A-Za-z][A-Za-z''-]{2,}$' -and $ok -notcontains ([string]$_).ToLower() })
  foreach($f in $files){ $p=Join-Path $dbd ($f -replace '\\',$SEP); if(-not (Test-Path $p)){ throw ('missing file '+$f) }; $t=[IO.File]::ReadAllText($p,$U8)
   # a capital first letter or all capitals is a name; lower case counts too unless it is also a plain word
   if($nm.Count){ $alt=(($nm | ForEach-Object { $w=[string]$_; $cap=$w.Substring(0,1).ToUpper()+$w.Substring(1).ToLower(); @([regex]::Escape($cap),[regex]::Escape($w.ToUpper())); if(@($pn.plain) -notcontains $w.ToLower()){ [regex]::Escape($w.ToLower()) } }) -join '|'); $hm=[regex]::Match($t,'(?<![A-Za-z\\])(?:'+$alt+')(?![A-Za-z])'); if($hm.Success){ $i0=[Math]::Max(0,$hm.Index-70); $hit=@{word=$hm.Value.ToLower();near=$t.Substring($i0,[Math]::Min(150+$hm.Length,$t.Length-$i0))}; throw 'a private name was in it' } }
   if($t -match '\b\d{3}-\d{2}-\d{4}\b'){ throw 'something that looks like a Social Security number was in it' }
   if($t -match '(?<![\d.])(?:\(\d{3}\) ?|\d{3}[-. ])\d{3}[-. ]\d{4}(?!\d)'){ throw 'a phone number was in it' }
   if($t -match '[\w.+-]+@[\w-]+\.(?:com|net|org|gov|edu|us)\b'){ throw 'an email address was in it' }
   if($t -cmatch '\b[A-Z]{2}\d{7,}\b'){ throw 'a policy number was in it' }
   foreach($m in [regex]::Matches($t,'(?<![\d.])(?:\d[ -]?){13,19}(?![\d.])')){ $d=$m.Value -replace '\D',''; if($d.Length -ge 13 -and $d -notmatch '^(\d)\1+$' -and (Luhn $d)){ throw 'something that looks like a card number was in it' } } }
 }catch{ $why=[string]$_.Exception.Message }
 if($why){ try{ [IO.File]::WriteAllText((Join-Path $dbd 'gate-last.json'),(@{at=(Get-Date).ToUniversalTime().ToString('o');kind=$kind;name=$name;why=$why;hit=$hit} | ConvertTo-Json -Compress -Depth 4),$U8) }catch{}; Audit 'C' ('upload stopped: '+$(if($kind -eq 'mind'){'training pack to your Kaggle'}else{'product '+$name+' to your store'})) $why; throw ('nothing was sent: '+$why) }
 Audit 'C' ('sent '+$(if($kind -eq 'mind'){'the training pack to your Kaggle'}else{'product '+$name+' to your store'})) 'passed every privacy check' }
function NightOpen{ if(-not (Night) -or ((Get-Date)-$script:pageAt).TotalMinutes -lt 12 -or ((Get-Date)-$script:openAt).TotalHours -lt 3){ return }
 if((IdleMinutes) -lt 12 -or ($script:gv.last -and $script:gv.last.bg -eq 0)){ return }; $v=Join-Path $app 'Jarvis Solo.vbs'; if(Test-Path $v){ $script:openAt=Get-Date; Start-Process wscript -ArgumentList ('"'+$v+'"') | Out-Null } }
function AgoSecs($f){ if(-not (Test-Path $f)){ return 99999 }; return [math]::Round(((Get-Date)-(Get-Item $f).LastWriteTime).TotalSeconds,1) }
function State{
 $ej=$null; $mj=$null; try{ $ej=([IO.File]::ReadAllText((Join-Path $bd 'ears.json'))).TrimStart([char]0xFEFF) | ConvertFrom-Json }catch{}; try{ $mj=([IO.File]::ReadAllText((Join-Path $bd 'mouth.json'))).TrimStart([char]0xFEFF) | ConvertFrom-Json }catch{}
 return @{v=$SV;speakingAgo=(AgoSecs (Join-Path $bd 'speaking'));earsAgo=(AgoSecs (Join-Path $bd 'ears.json'));mouthAgo=(AgoSecs (Join-Path $bd 'mouth.json'));ears=$ej;mouth=$mj;mouthQueue=@(Get-ChildItem (Join-Path $bd 'mouth') -Filter '*.txt' -ErrorAction SilentlyContinue).Count} }

# ---------- screen hands (hands.ps1, Windows UI Automation; it never types passwords and asks before risky clicks) ----------
function Hands($op,$a64){
 $hf=Join-Path $app 'hands.ps1'; if(-not (Test-Path $hf)){ throw 'screen hands are not installed yet' }
 if($op -notmatch '^(read|ocr|click|type|edit|drag|scroll|key|focus|winstate|windows|handles|waitnew)$'){ throw 'bad hands op' }
 if($a64 -and $a64 -notmatch '^[A-Za-z0-9+/=]{1,8000}$'){ throw 'bad hands args' }
 $args2=@('-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',$hf,'-op',$op); if($a64){ $args2+=@('-a64',$a64) }
 $o=& powershell @args2 2>$null | Out-String
 $last=($o.Trim() -split "`n")[-1]; if(-not $last){ throw 'screen hands gave no answer' }; return ($last | ConvertFrom-Json) }

# ---------- reminders: kept by the server, so they fire even with the app closed ----------
# upkeep that takes a few seconds waits until he has stepped away, or 4 hours at most
function Resting{ return ((IdleMinutes) -ge 3 -or ((Get-Date)-$script:startAt).TotalMinutes -ge 240) }
# Ollama starts its worker ABOVE normal priority on Windows, which starves everything else on the laptop. This watcher runs on its
# own thread and puts it below normal within 2 seconds, every time. This small engine itself stays above normal, so it always answers.
$script:cwP=$null; $script:cwA=$null
function CalmWatch{ if($env:OS -ne 'Windows_NT'){ return }; if($script:cwA -and -not $script:cwA.IsCompleted){ return }
 try{ (Get-Process -Id $PID).PriorityClass='AboveNormal' }catch{}
 $p=[PowerShell]::Create(); [void]$p.AddScript({ while($true){ foreach($n in 'llama-server','ollama_llama_server','ollama','ollama app'){ foreach($q in [Diagnostics.Process]::GetProcessesByName($n)){ try{ if($q.PriorityClass -ne 'BelowNormal' -and $q.PriorityClass -ne 'Idle'){ $q.PriorityClass='BelowNormal' } }catch{}; $q.Dispose() } }; Start-Sleep -Milliseconds 2000 } }); $script:cwP=$p; $script:cwA=$p.BeginInvoke() }
function Tick{
 Beat 'running'; try{ [void](Gov $false) }catch{}; try{ BigTick }catch{}
 # a helper job that has been stuck is ended (45 minutes, or 5 hours for a brain download) (only jobs this server started)
 foreach($k in @($script:jobP.Keys)){ try{ $p=$script:jobP[$k]; if(-not $p.HasExited -and ((Get-Date)-$p.StartTime).TotalMinutes -gt $(if($k -eq 'mind'){300}else{45})){ $p.Kill(); Audit 'B' ('ended a stuck '+$k+' job') 'done' } }catch{} }
 # the brain thinks at a lower priority, so his dialer, browser and this window never freeze while it works
 CalmWatch
 if(((Get-Date)-$script:startAt).TotalMinutes -ge 2 -and (UpDue) -and -not $script:updating -and -not (BigBusy)){ $script:updating=$true; try{ UpdateCheck $false | Out-Null }catch{}; $script:updating=$false }
 if(((Get-Date)-$script:startAt).TotalMinutes -ge 10 -and (Resting) -and (CleanDue) -and -not $script:cleaning){ $script:cleaning=$true; try{ Clean | Out-Null }catch{}; $script:cleaning=$false }
 try{ NightOpen }catch{}
 if(((Get-Date)-$script:startAt).TotalMinutes -ge 5 -and (Resting) -and (BackupDue)){ try{ Backup | Out-Null }catch{} }
 $now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
 foreach($f in @(Get-ChildItem (Join-Path $dbd 'rem') -Filter '*.json' -ErrorAction SilentlyContinue)){
  try{ $r=[IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json }catch{ continue }
  if([int64]$r.t -le $now){
   $nx=0; if($r.every){ $nx=NextTime ([int64]$r.t) ([string]$r.every) $now }
   if($nx -gt 0){ WriteSafe $f.FullName (@{t=$nx;text=[string]$r.text;every=[string]$r.every} | ConvertTo-Json -Compress) } else { Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
   if($now-[int64]$r.t -lt 6*3600000){
    try{ Add-Content (Join-Path $dbd 'fired.jsonl') (@{at=(Get-Date).ToUniversalTime().ToString('o');text=[string]$r.text} | ConvertTo-Json -Compress) -Encoding UTF8 }catch{}
    try{ Say ('Reminder, sir. '+$r.text) | Out-Null }catch{}
    try{ Notify ('Reminder: '+$r.text) }catch{} } } } }
# next local time for a repeating reminder: every = day, weekday, weekend, or a day name (monday ... sunday)
function EveryOk($e,$d){ $w=[string]$d.DayOfWeek; switch($e){ 'day'{ return $true } 'weekday'{ return ($w -ne 'Saturday' -and $w -ne 'Sunday') } 'weekend'{ return ($w -eq 'Saturday' -or $w -eq 'Sunday') } default{ return ($w -eq $e) } } }
function NextTime($t,$every,$now){ if($every -notmatch '^(?i)(day|weekday|weekend|monday|tuesday|wednesday|thursday|friday|saturday|sunday)$'){ return 0 }
 $d=[DateTimeOffset]::FromUnixTimeMilliseconds($t).LocalDateTime
 for($i=0;$i -lt 4000;$i++){ $d=$d.AddDays(1); $ms=([DateTimeOffset]$d).ToUnixTimeMilliseconds(); if($ms -gt $now -and (EveryOk $every $d)){ return $ms } }
 return 0 }
function RemList{ $o=@(); foreach($f in @(Get-ChildItem (Join-Path $dbd 'rem') -Filter '*.json' -ErrorAction SilentlyContinue)){ try{ $r=[IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json; $o+=@{id=$f.BaseName;t=[int64]$r.t;text=[string]$r.text;every=[string]$r.every} }catch{} }; return @{items=@($o | Sort-Object { $_.t })} }
function RemCancel($b){ $n=0; foreach($id in @($b.ids)){ if([string]$id -match '^[\w-]{3,60}$'){ $f=Join-Path (Join-Path $dbd 'rem') ([string]$id+'.json'); if(Test-Path $f){ Remove-Item $f -Force; $n++ } } }; return @{canceled=$n} }

# ---------- the web, on his own connection: fetches ONE public page or feed in the background, so voice and buttons never freeze.
# Guard: http/https on normal ports, public addresses only (never this computer or the home network), every redirect
# is checked again, 15 s and 3 MB at most. The page reads the answer as plain text; nothing from the web is ever run.
$WEBSRC=@'
param($url,$testBase)
$ErrorActionPreference='Stop'
function IsPublic($ip){
 if($ip.IsIPv4MappedToIPv6){ $ip=$ip.MapToIPv4() }
 if([Net.IPAddress]::IsLoopback($ip)){ return $false }
 $b=$ip.GetAddressBytes()
 if($b.Length -eq 4){ if($b[0] -eq 0 -or $b[0] -eq 10 -or $b[0] -eq 127 -or $b[0] -ge 224){ return $false }; if($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31){ return $false }; if($b[0] -eq 192 -and $b[1] -eq 168){ return $false }; if($b[0] -eq 169 -and $b[1] -eq 254){ return $false }; if($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127){ return $false }; return $true }
 if($ip.IsIPv6LinkLocal -or $ip.IsIPv6SiteLocal -or $ip.IsIPv6Multicast){ return $false }
 if(($b[0] -band 254) -eq 252){ return $false }
 $z=0; for($i=0;$i -lt 15;$i++){ $z+=$b[$i] }; if($z -eq 0){ return $false }
 return $true }
function Check($u){
 if($u.Scheme -ne 'http' -and $u.Scheme -ne 'https'){ throw 'only web pages' }
 if($u.Port -ne 80 -and $u.Port -ne 443){ throw 'that address is not a normal web page' }
 if($u.UserInfo){ throw 'no logins in links' }
 foreach($a in [Net.Dns]::GetHostAddresses($u.DnsSafeHost)){ if(-not (IsPublic $a)){ throw 'that address is private' } } }
try{ [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072 }catch{}
try{
 $u=[Uri]$url; $hop=0
 while($true){
  if($testBase){ if($hop -eq 0){ $t=[Uri]($testBase+'/'+$u.Host+$u.PathAndQuery) } else { $t=$u }; if($hop -gt 0 -and $u.Host -ne '127.0.0.1'){ Check $u }elseif($hop -gt 0 -and $u.Port -ne ([Uri]$testBase).Port){ Check $u } } else { Check $u; $t=$u }
  $q=[Net.HttpWebRequest]::Create($t); $q.AllowAutoRedirect=$false; $q.Timeout=15000; $q.ReadWriteTimeout=15000
  $q.UserAgent='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'
  $q.Accept='text/html,application/xhtml+xml,application/xml,application/json,text/calendar;q=0.9,*/*;q=0.5'; $q.Headers.Add('Accept-Language','en-US,en;q=0.9'); $q.AutomaticDecompression=[Net.DecompressionMethods]::GZip
  try{ $r=$q.GetResponse() }catch{ $we=$_.Exception; while($we.InnerException -and -not ($we -is [Net.WebException])){ $we=$we.InnerException }; if($we -is [Net.WebException] -and $we.Response){ $r=$we.Response } else { throw } }
  $code=[int]$r.StatusCode
  if($code -ge 300 -and $code -lt 400 -and $r.Headers['Location']){ $n=New-Object Uri($u,[string]$r.Headers['Location']); $r.Close(); $hop++; if($hop -gt 5){ throw 'too many redirects' }; $u=$n; continue }
  if($code -ge 400){ $r.Close(); throw ('the site answered '+$code) }
  $ct=[string]$r.ContentType; if($ct -and $ct -notmatch '(?i)text|json|xml|calendar|javascript'){ $r.Close(); throw 'that is a file, not a page' }
  $st=$r.GetResponseStream(); $ms=New-Object IO.MemoryStream; $buf=New-Object byte[] 65536; $t0=Get-Date
  while(($k=$st.Read($buf,0,$buf.Length)) -gt 0){ $ms.Write($buf,0,$k); if($ms.Length -gt 3MB -or ((Get-Date)-$t0).TotalSeconds -gt 20){ break } }
  $r.Close(); $raw=$ms.ToArray(); $enc=[Text.Encoding]::UTF8; if($ct -match '(?i)charset=["'']?([\w-]+)'){ try{ $enc=[Text.Encoding]::GetEncoding($Matches[1]) }catch{} }
  $tx=$enc.GetString($raw); if($tx.Length -gt 1500000){ $tx=$tx.Substring(0,1500000) }
  return @{ok=$true;url=[string]$u;type=$ct;text=$tx} } }
catch{ $m=[string]$_.Exception.Message; if($_.Exception.InnerException){ $m=[string]$_.Exception.InnerException.Message }; return @{ok=$false;error=$m} }
'@
$script:jobs=@{}
function WebStart($url){ if([string]$url -notmatch '^https?://[^\s"]{3,1900}$'){ throw 'only web links' }
 foreach($k in @($script:jobs.Keys)){ if(((Get-Date)-$script:jobs[$k].at).TotalSeconds -gt 90){ try{ $script:jobs[$k].ps.Stop(); $script:jobs[$k].ps.Dispose() }catch{}; $script:jobs.Remove($k) } }
 if($script:jobs.Count -ge 24){ throw 'too many web requests at once' }
 $tb=''; $tf=Join-Path $app 'web-test.json'; if(Test-Path $tf){ try{ $x=[string]([IO.File]::ReadAllText($tf) | ConvertFrom-Json).base; if($x -match '^http://127\.0\.0\.1:\d+$'){ $tb=$x } }catch{} }
 $p=[PowerShell]::Create(); [void]$p.AddScript($WEBSRC).AddArgument([string]$url).AddArgument($tb); $id=[guid]::NewGuid().ToString('N').Substring(0,12); $script:jobs[$id]=@{ps=$p;h=$p.BeginInvoke();at=Get-Date}; return @{id=$id} }
function WebGet($id){ $j=$script:jobs[[string]$id]; if(-not $j){ return @{done=$true;ok=$false;error='that request is gone'} }
 if(-not $j.h.IsCompleted){ if(((Get-Date)-$j.at).TotalSeconds -gt 45){ $script:jobs.Remove([string]$id); try{ $j.ps.Stop() }catch{}; return @{done=$true;ok=$false;error='the site took too long'} }; return @{done=$false} }
 $script:jobs.Remove([string]$id); try{ $o=@($j.ps.EndInvoke($j.h))[-1] }catch{ $o=@{ok=$false;error=[string]$_.Exception.Message} }; try{ $j.ps.Dispose() }catch{}
 if(-not $o){ $o=@{ok=$false;error='no answer'} }; $o.done=$true; return $o }

# ---------- backups: his Solo data (dials, sales, money, notes, reminders) zipped once a day, the last 14 kept ----------
$bkD=Join-Path $root 'backups'
function Backup{ New-Item -ItemType Directory -Force -Path $bkD | Out-Null; $z=Join-Path $bkD ('solo-'+(Get-Date -Format 'yyyy-MM-dd')+'.zip')
 $it=@(Get-ChildItem $dbd -Force | Where-Object { $_.Name -notmatch '^(bridge|.*\.tmp|.*\.before-restore)$' } | ForEach-Object { $_.FullName }); if(-not $it.Count){ return @{ok=1;did='nothing to back up yet'} }
 # everything he owns goes in: memory, money, sales, his files, the exam, every score and the trained brains
 $mf=Join-Path $root 'My Files'; if(@(Get-ChildItem $mf -Force -ErrorAction SilentlyContinue).Count){ $it+=$mf }
 $it=@($it | Where-Object { [string]$_ -notmatch '[\\/]store$' })   # the store key never goes into a backup file
 $st=Join-Path $bkD 'stage'; Remove-Item $st -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force -Path (Join-Path $st 'brain-notes') | Out-Null
 foreach($n in 'study.jsonl','learner.json','directive.txt','topics-extra.txt'){ $p=Join-Path $bd $n; if(Test-Path $p){ Copy-Item $p (Join-Path (Join-Path $st 'brain-notes') $n) -Force } }
 $it+=(Join-Path $st 'brain-notes'); $zt=Join-Path $bkD 'new.zip'; Remove-Item $zt -Force -ErrorAction SilentlyContinue
 Compress-Archive -Path $it -DestinationPath $zt -Force; Move-Item -LiteralPath $zt -Destination $z -Force; Remove-Item $st -Recurse -Force -ErrorAction SilentlyContinue
 Get-ChildItem $bkD -Filter 'solo-*.zip' | Sort-Object Name -Descending | Select-Object -Skip 14 | Remove-Item -Force -ErrorAction SilentlyContinue
 return @{ok=1;did='backed up';to=$z;kept=@(Get-ChildItem $bkD -Filter 'solo-*.zip').Count} }
function BackupDue{ return -not (Test-Path (Join-Path $bkD ('solo-'+(Get-Date -Format 'yyyy-MM-dd')+'.zip'))) }
function Restore($b){ if(-not $b.ok){ throw 'restoring needs his yes first' }; $z=Get-ChildItem $bkD -Filter 'solo-*.zip' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Where-Object { -not $b.name -or $_.Name -eq [string]$b.name } | Select-Object -First 1; if(-not $z){ throw 'there is no backup yet' }
 $t=Join-Path $app 'restore-tmp'; Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue; Expand-Archive -LiteralPath $z.FullName -DestinationPath $t -Force
 $k=0; foreach($s in @(Get-ChildItem $t -File -ErrorAction SilentlyContinue)){ $c=Join-Path $dbd $s.Name; if(Test-Path $c){ Copy-Item $c ($c+'.before-restore') -Force }; Copy-Item $s.FullName $c -Force; $k++ }
 foreach($m in @(@('rem',(Join-Path $dbd 'rem')),@('mind',(Join-Path $dbd 'mind')),@('brain-notes',$bd),@('My Files',(Join-Path $root 'My Files')))){ $s=Join-Path $t $m[0]; if(Test-Path $s){ New-Item -ItemType Directory -Force -Path $m[1] | Out-Null; foreach($x in @(Get-ChildItem $s -Force)){ Copy-Item $x.FullName $m[1] -Recurse -Force; $k++ } } }
 Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue; return @{ok=1;did=('restored '+$z.Name);items=$k} }

# ---------- self-test: checks each part of Solo on THIS laptop, changes nothing ----------
function SelfTest{ $o=New-Object System.Collections.ArrayList
 function T($n,[scriptblock]$f){ $t0=Get-Date; try{ $d=& $f; [void]$o.Add(@{n=$n;ok=$true;d=[string]$d;ms=[int]((Get-Date)-$t0).TotalMilliseconds}) }catch{ [void]$o.Add(@{n=$n;ok=$false;d=[string]$_.Exception.Message;ms=[int]((Get-Date)-$t0).TotalMilliseconds}) } }
 T 'PowerShell' { $PSVersionTable.PSVersion.ToString() }
 T 'Save and read files' { $f=Join-Path $dbd 'selftest.tmp1'; WriteSafe $f 'ok'; $x=[IO.File]::ReadAllText($f); Remove-Item $f -Force; if($x -ne 'ok'){ throw 'could not read back what I wrote' }; 'works' }
 T 'App files' { foreach($n in $UPFILES){ if(-not (Test-Path (UpDest $n))){ throw ($n+' is missing') } }; 'version '+(InstalledVer) }
 T 'Screen hands' { $j=Hands 'windows' ''; if($j.error){ throw [string]$j.error }; 'answers' }
 T 'Apps list' { $n=@(Get-StartApps).Count; if($n -lt 5){ throw 'could not list apps' }; [string]$n+' apps' }
 T 'Volume control' { if(-not $script:volOK){ $c=Vol 'probe' 0 } ; 'level '+[math]::Round([JSoloVol]::R()*100)+'%' }
 T 'Ears' { $a=AgoSecs (Join-Path $bd 'ears.json'); if($a -gt 180){ throw 'not running (turn Voice off and on)' }; 'alive '+$a+' s ago' }
 T 'Mouth' { $a=AgoSecs (Join-Path $bd 'mouth.json'); if($a -gt 180){ throw 'not running (turn Voice off and on)' }; 'alive '+$a+' s ago' }
 T 'Memory' { $c=Get-CimInstance Win32_OperatingSystem; $fr=[math]::Round($c.FreePhysicalMemory/1MB,1); if($fr -lt 1){ throw ('only '+$fr+' GB of RAM free: close some apps') }; [string]$fr+' GB of RAM free' }
 T 'Disk' { $f=[math]::Round((Get-PSDrive C).Free/1GB,1); if($f -lt 5){ throw ('only '+$f+' GB free: say clean up my computer') }; [string]$f+' GB free' }
 T 'Desktop icon' { if(-not (Test-Path (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Jarvis Solo.lnk'))){ throw 'missing (it comes back next start)' }; 'there' }
 T 'Learner' { $lf=Join-Path $bd 'learn.json'; $a=AgoSecs $lf; if($a -gt 7200){ throw 'the background learner is not running (it starts when you sign in to Windows)' }; $g=''; try{ $g=[string](([IO.File]::ReadAllText($lf)).TrimStart([char]0xFEFF) | ConvertFrom-Json).stage }catch{}; 'alive, '+$g }
 T 'Starts with Windows' { if(-not (Test-Path (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\JarvisSolo.vbs'))){ throw 'not set to start at login' }; 'yes' }
 T 'Backups' { if(BackupDue){ [void](Backup) }; [string]@(Get-ChildItem $bkD -Filter 'solo-*.zip' -ErrorAction SilentlyContinue).Count+' kept' }
 return @{at=(Get-Date).ToUniversalTime().ToString('o');v=(InstalledVer);sv=$SV;items=@($o)} }

# ---------- files + computer controls . Recycle only after his yes in the app; system folders are off limits ----------
function UPath($p){ $p=[string]$p; if(-not $p){ throw 'missing path' }; $p=$p -replace '^~',$env:USERPROFILE; if($SEP -eq '\'){ $p=$p -replace '/','\' }
 if(-not [IO.Path]::IsPathRooted($p)){ $p=Join-Path ([Environment]::GetFolderPath('Desktop')) $p }; return [IO.Path]::GetFullPath($p) }
function NotSystem($p){ if($p -match '^(?i)[A-Z]:\\(Windows|Program Files|Program Files \(x86\)|ProgramData)(\\|$)' -or $p -match '^(?i)[A-Z]:\\?$' -or $p -eq '/'){ throw 'Jarvis leaves Windows system folders alone' } }
function MustExist($p){ if(-not (Test-Path -LiteralPath $p)){ throw ('not found: '+$p) } }
function FileOp($b){ $a=[string]$b.action
 switch($a){
  'copy'   { $s=UPath $b.path; MustExist $s; $d=UPath $b.to; if(Test-Path -LiteralPath $d -PathType Container){ $d=Join-Path $d (Split-Path $s -Leaf) }; Copy-Item -LiteralPath $s -Destination $d -Recurse -Force; return @{ok=1;did='copied';to=$d} }
  'move'   { $s=UPath $b.path; MustExist $s; NotSystem $s; $d=UPath $b.to; NotSystem $d; if(Test-Path -LiteralPath $d -PathType Container){ $d=Join-Path $d (Split-Path $s -Leaf) } else { $pd=Split-Path $d -Parent; if($pd -and -not (Test-Path -LiteralPath $pd)){ New-Item -ItemType Directory -Force $pd | Out-Null } }; Move-Item -LiteralPath $s -Destination $d -Force; return @{ok=1;did='moved';to=$d} }
  'rename' { $s=UPath $b.path; MustExist $s; NotSystem $s; $n=[string]$b.to; if(-not $n -or $n -match '[\\/:*?"<>|]'){ throw 'the new name cannot be empty or have \ / : * ? " < > |' }; Rename-Item -LiteralPath $s -NewName $n; return @{ok=1;did='renamed';to=$n} }
  'new_folder' { $d=UPath $b.path; New-Item -ItemType Directory -Force $d | Out-Null; return @{ok=1;did='made folder';to=$d} }
  'zip'    { $s=UPath $b.path; MustExist $s; $d=$(if($b.to){UPath $b.to}else{$s.TrimEnd('\','/')+'.zip'}); Compress-Archive -LiteralPath $s -DestinationPath $d -Force; return @{ok=1;did='zipped';to=$d} }
  'unzip'  { $s=UPath $b.path; MustExist $s; $d=$(if($b.to){UPath $b.to}else{$s -replace '\.zip$',''}); Expand-Archive -LiteralPath $s -DestinationPath $d -Force; return @{ok=1;did='unzipped';to=$d} }
  'open'   { $s=UPath $b.path; MustExist $s; Invoke-Item -LiteralPath $s; return @{ok=1;did='opened';to=$s} }
  'show'   { $s=UPath $b.path; MustExist $s; Start-Process explorer.exe ('/select,"'+$s+'"'); return @{ok=1;did='showed in File Explorer';to=$s} }
  'find'   { $root=$(if($b.path){UPath $b.path}else{$env:USERPROFILE}); $n=[string]$b.name; if(-not $n){ throw 'find what? (name)' }
             $h=@(Get-ChildItem -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue -Filter ('*'+$n+'*') | Where-Object { $_.FullName -notmatch '[\\/](AppData|node_modules|\.git)[\\/]' } | Sort-Object LastWriteTime -Descending | Select-Object -First 25 | ForEach-Object { $_.FullName+'  ('+$_.LastWriteTime.ToString('M/d h:mmtt')+')' }); return @{ok=1;found=$h} }
  'list'   { $s=$(if($b.path){UPath $b.path}else{[Environment]::GetFolderPath('Desktop')}); MustExist $s; $h=@(Get-ChildItem -LiteralPath $s -Force -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 60 | ForEach-Object { $(if($_.PSIsContainer){'[folder] '}else{''})+$_.Name }); return @{ok=1;found=$h;folder=$s} }
  'info'   { $s=UPath $b.path; MustExist $s; $i=Get-Item -LiteralPath $s -Force; $sz=$(if($i.PSIsContainer){'folder, '+@(Get-ChildItem -LiteralPath $s -Force).Count+' items'}else{[math]::Round($i.Length/1KB,1).ToString()+' KB'}); return @{ok=1;info=($i.FullName+' | '+$sz+' | changed '+$i.LastWriteTime)} }
  'read_text' { $s=UPath $b.path; MustExist $s; $i=Get-Item -LiteralPath $s; if($i.Length -gt 3MB){ throw 'that file is too big to read out' }; if($s -notmatch '(?i)\.(txt|md|csv|json|log|html?|xml|ps1|js|py|ini|cfg)$'){ throw 'I can read text files (txt, csv, md, json...). For Word or PDF files, open it and I will read the screen.' }; $t=[IO.File]::ReadAllText($s); $mx2=60000; if([int]$b.max -gt 0){ $mx2=[Math]::Min(2000000,[int]$b.max) }; return @{ok=1;text=$t.Substring(0,[Math]::Min($mx2,$t.Length));to=$s} }
  'write_text' { $s=UPath $b.path; NotSystem $s; $pd=Split-Path $s -Parent; if($pd -and -not (Test-Path -LiteralPath $pd)){ New-Item -ItemType Directory -Force $pd | Out-Null }; if($b.append){ [IO.File]::AppendAllText($s,[string]$b.text,$U8) } else { if((Test-Path -LiteralPath $s) -and -not $b.overwrite){ throw 'that file already exists; say overwrite or append' }; [IO.File]::WriteAllText($s,[string]$b.text,$U8) }; return @{ok=1;did=$(if($b.append){'added to'}else{'saved'});to=$s} }
  'recycle' { $s=UPath $b.path; MustExist $s; NotSystem $s; if(-not $b.ok){ throw 'recycling needs his yes first' }; Add-Type -AssemblyName Microsoft.VisualBasic
             if(Test-Path -LiteralPath $s -PathType Container){ [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($s,'OnlyErrorDialogs','SendToRecycleBin') } else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($s,'OnlyErrorDialogs','SendToRecycleBin') }; return @{ok=1;did='moved to the Recycle Bin (he can restore it)';to=$s} }
  default  { throw ('unknown file action '+$a) } } }
function SysOp($b){ $a=[string]$b.action
 switch($a){
  'brightness' { $v=[Math]::Max(0,[Math]::Min(100,[int]$b.value)); $m=Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightnessMethods; Invoke-CimMethod -InputObject $m -MethodName WmiSetBrightness -Arguments @{Timeout=1;Brightness=[byte]$v} | Out-Null; return @{ok=1;did=('brightness '+$v+'%')} }
  'screenshot' { Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $vs=[System.Windows.Forms.SystemInformation]::VirtualScreen; $bm=New-Object System.Drawing.Bitmap($vs.Width,$vs.Height); $g=[System.Drawing.Graphics]::FromImage($bm); $g.CopyFromScreen($vs.Left,$vs.Top,0,0,$bm.Size)
                 $d=Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Jarvis'; New-Item -ItemType Directory -Force $d | Out-Null; $f=Join-Path $d ('screenshot-'+(Get-Date -Format 'yyyy-MM-dd-HHmmss')+'.png'); $bm.Save($f); $g.Dispose(); $bm.Dispose(); return @{ok=1;did='saved a screenshot';to=$f} }
  'battery'    { $bt=Get-CimInstance Win32_Battery | Select-Object -First 1; if(-not $bt){ return @{ok=1;did='no battery found'} }; return @{ok=1;did=('battery '+$bt.EstimatedChargeRemaining+'%'+$(if($bt.BatteryStatus -eq 2){', charging'}else{', on battery'}))} }
  'dark_mode'  { $v=$(if([string]$b.value -match '^(?i)(on|true|1|dark)$'){0}else{1}); $k='HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Set-ItemProperty $k AppsUseLightTheme $v; Set-ItemProperty $k SystemUsesLightTheme $v; return @{ok=1;did=('dark mode '+$(if($v -eq 0){'on'}else{'off'}))} }
  'show_desktop' { (New-Object -ComObject Shell.Application).MinimizeAll(); return @{ok=1;did='showed the desktop'} }
  'settings'   { $p=[string]$b.page; if($p -notmatch '^[a-z-]{0,40}$'){ throw 'bad settings page' }; Start-Process ('ms-settings:'+$p); return @{ok=1;did=('opened Settings '+$p)} }
  'wifi_list'  { $o=((netsh wlan show networks) -join ' ') -replace '\s+',' '; return @{ok=1;did=$o.Substring(0,[Math]::Min(1500,$o.Length))} }
  'system_info' { $c=Get-CimInstance Win32_OperatingSystem; $dv=Get-PSDrive C; return @{ok=1;did=('RAM free '+[math]::Round($c.FreePhysicalMemory/1MB,1)+' of '+[math]::Round($c.TotalVisibleMemorySize/1MB,1)+' GB; C: drive free '+[math]::Round($dv.Free/1GB,1)+' GB; up since '+$c.LastBootUpTime)} }
  'lock'       { Start-Process rundll32.exe 'user32.dll,LockWorkStation'; return @{ok=1;did='locked the laptop'} }
  'sleep'      { Add-Type -AssemblyName System.Windows.Forms; Start-Sleep -Milliseconds 800; [System.Windows.Forms.Application]::SetSuspendState('Suspend',$false,$false) | Out-Null; return @{ok=1;did='sleeping'} }
  'shutdown'   { if(-not $b.ok){ throw 'shutting down needs his yes first' }; Start-Process shutdown.exe '/s /t 30'; return @{ok=1;did='shutting down in 30 seconds'} }
  'restart'    { if(-not $b.ok){ throw 'restarting needs his yes first' }; Start-Process shutdown.exe '/r /t 30'; return @{ok=1;did='restarting in 30 seconds'} }
  'abort_shutdown' { Start-Process shutdown.exe '/a'; return @{ok=1;did='canceled the shutdown'} }
  default { throw ('unknown action '+$a) } } }
function RunCmd($cmd){ $cmd=[string]$cmd; if(-not $cmd){ throw 'no command' }
 $psi=New-Object Diagnostics.ProcessStartInfo; if($SEP -eq '\'){ $psi.FileName=(Join-Path $env:WINDIR 'System32\cmd.exe'); $psi.Arguments='/c '+$cmd } else { $psi.FileName='/bin/sh'; $psi.Arguments='-c "'+($cmd -replace '"','\"')+'"' }
 $psi.UseShellExecute=$false; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true; $psi.CreateNoWindow=$true; $psi.WorkingDirectory=$env:USERPROFILE
 $p=[Diagnostics.Process]::Start($psi); $oT=$p.StandardOutput.ReadToEndAsync(); $eT=$p.StandardError.ReadToEndAsync()
 if(-not $p.WaitForExit(600000)){ try{ $p.Kill() }catch{}; return @{ok=1;code=-1;out='(stopped after 10 minutes)'} }
 $o=[string]$oT.Result+[string]$eT.Result; return @{ok=1;code=$p.ExitCode;out=$o.Substring(0,[Math]::Min(40000,$o.Length))} }
# ---------- junk cleanup (he allowed it 12/24/2026): runs once a day and on "clean up my computer".
# Only junk: temp files, browser caches (never cookies, logins or passwords), crash dumps, thumbnail cache, Jarvis's own leftovers,
# half-finished downloads of the brain, and the old 8B brain once the newer fast brain is installed. His files, Downloads and the
# Recycle Bin are never touched here (the Recycle Bin empties only after his yes). ----------
function DirGB($p){ try{ return ((Get-ChildItem $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum)/1GB }catch{ return 0 } }
# keeps the brain program small: one brain, one question at a time, its short-term memory stored at half the size, and no extra
# cache (left alone, that cache can grow to 8 GB). Saved for his Windows user so it also holds when Ollama starts by itself.
$BRAINENV=[ordered]@{OLLAMA_NUM_PARALLEL='1';OLLAMA_MAX_LOADED_MODELS='1';OLLAMA_FLASH_ATTENTION='1';OLLAMA_KV_CACHE_TYPE='q8_0';LLAMA_ARG_CACHE_RAM='0'}
function BrainEnv{ foreach($k in $BRAINENV.Keys){ [Environment]::SetEnvironmentVariable($k,$BRAINENV[$k]); if($env:OS -eq 'Windows_NT' -and -not $env:JARVIS_TEST){ try{ if([Environment]::GetEnvironmentVariable($k,'User') -ne $BRAINENV[$k]){ [Environment]::SetEnvironmentVariable($k,$BRAINENV[$k],'User') } }catch{} } } }
# starts his brain program if it is installed but not running, so he never has to
function BrainUp{ $on={ try{ $c=New-Object Net.Sockets.TcpClient; $r=$c.BeginConnect('127.0.0.1',11434,$null,$null); $k=$r.AsyncWaitHandle.WaitOne(700) -and $c.Connected; $c.Close(); $k }catch{ $false } }
 if(& $on){ return @{up=$true;started=$false} }; $o=OllamaExe; if(-not $o){ return @{up=$false;missing=$true} }
 BrainEnv; $pr=Start-Process $o -ArgumentList 'serve' -WindowStyle Hidden -PassThru; try{ $pr.PriorityClass='BelowNormal' }catch{}   # what it starts inherits this
 return @{up=$false;started=$true} }
function OllamaExe{ if($env:LOCALAPPDATA){ $o=Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'; if(Test-Path $o){ return $o } }; $c=Get-Command ollama -ErrorAction SilentlyContinue; if($c){ return $c.Source }; return $null }
function Clean{ $did=New-Object System.Collections.ArrayList; $b0=0; try{ $b0=(Get-PSDrive C -ErrorAction Stop).Free }catch{}
 $old=(Get-Date).AddDays(-1); $L=$env:LOCALAPPDATA
 if($env:TEMP){ Get-ChildItem $env:TEMP -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $old } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue; [void]$did.Add('temp files') }
 if($L){
  foreach($u in @((Join-Path $L 'Microsoft\Edge\User Data'),(Join-Path $L 'Google\Chrome\User Data'),(Join-Path $L 'BraveSoftware\Brave-Browser\User Data'))){
   if(Test-Path $u){ foreach($pf in @(Get-ChildItem $u -Directory -ErrorAction SilentlyContinue)){ foreach($c in @('Cache','Code Cache','GPUCache')){ $p=Join-Path $pf.FullName $c; if(Test-Path $p){ Get-ChildItem $p -Recurse -Force -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue } } }; [void]$did.Add('browser cache') } }
  foreach($p in @((Join-Path $L 'CrashDumps'),(Join-Path $L 'Microsoft\Windows\WER\ReportArchive'),(Join-Path $L 'Microsoft\Windows\WER\ReportQueue'))){ if(Test-Path $p){ Get-ChildItem $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue } }
  Get-ChildItem (Join-Path $L 'Microsoft\Windows\Explorer') -Filter 'thumbcache_*.db' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue; [void]$did.Add('crash dumps and thumbnail cache') }
 # Jarvis's own leftovers
 foreach($d in @($bd,$app)){ Get-ChildItem $d -Filter 'jwin-*.dll' -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'jwin-4.dll' } | Remove-Item -Force -ErrorAction SilentlyContinue }
 Get-ChildItem (Join-Path $bd 'mouth') -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddHours(-1) } | Remove-Item -Force -ErrorAction SilentlyContinue
 Get-ChildItem (Join-Path $dbd 'bridge') -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'alive.json' -and $_.LastWriteTime -lt $old } | Remove-Item -Force -ErrorAction SilentlyContinue
 $ob=Join-Path $env:USERPROFILE '.ollama\models\blobs'; Get-ChildItem $ob -Filter '*-partial*' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $old } | Remove-Item -Force -ErrorAction SilentlyContinue
 # his own logs stay small, and only the newest 2 trained brains stay on the drive
 foreach($z in @(@((Join-Path $dbd 'audit.jsonl'),6000),@((Join-Path $bd 'study.jsonl'),3000),@((Join-Path $dbd 'fired.jsonl'),500),@((Join-Path $dbd 'slow.log'),500))){ if((Test-Path $z[0]) -and (Get-Item $z[0]).Length -gt 1MB){ $ln=[IO.File]::ReadAllLines($z[0],$U8); if($ln.Count -gt $z[1]){ [IO.File]::WriteAllLines($z[0],[string[]]$ln[($ln.Count-$z[1])..($ln.Count-1)],$U8) } } }
 try{ $vj=([IO.File]::ReadAllText((Join-Path (Join-Path $dbd 'mind') 'versions.json'))).TrimStart([char]0xFEFF) | ConvertFrom-Json; $keep=@(@($vj.list | Where-Object { [string]$_.model -like 'jarvis-v*' } | Sort-Object { [int]$_.v } -Descending | Select-Object -First 2 | ForEach-Object { [string]$_.model }))+[string]$vj.cur.model; $oe=OllamaExe
  if($oe){ foreach($q in @($vj.list)){ $mn=[string]$q.model; if($mn -match '^jarvis-v\d+$' -and $keep -notcontains $mn){ & $oe rm $mn 2>$null | Out-Null; Remove-Item (Join-Path (Join-Path (Join-Path $dbd 'mind') $mn) 'model.gguf') -Force -ErrorAction SilentlyContinue } } } }catch{}
 Get-ChildItem $bd -Filter 'step-*.ps1' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $old } | Remove-Item -Force -ErrorAction SilentlyContinue
 [void]$did.Add('Jarvis leftovers')
 # older brains: qwen3:4b-instruct does their job now (qwen3:4b thinks out loud for minutes, llama3.1:8b is too slow)
 $ox=OllamaExe; if($ox){ try{ $ls=(& $ox list 2>$null) -join "`n"
   if($ls -match '(?m)^qwen3:4b-instruct\s' -and $ls -match '(?m)^(llama3\.1:8b|qwen3:4b)\s'){
    $lc=Join-Path $bd 'learner.json'; if(Test-Path $lc){ try{ $j=Get-Content $lc -Raw | ConvertFrom-Json; $j.model='qwen3:4b-instruct'; ($j | ConvertTo-Json -Depth 6 -Compress) | Set-Content $lc -Encoding UTF8 }catch{} }
    foreach($om in 'llama3.1:8b','qwen3:4b'){ if($ls -match ('(?m)^'+[regex]::Escape($om)+'\s')){ & $ox rm $om 2>$null | Out-Null; [void]$did.Add('old brain '+$om) } } } }catch{} }
 # the old laptop-training kit (Python packages, converter, base model, jarvis-mind): Jarvis Solo never uses that brain
 $jd=Split-Path $bd; $lk=Join-Path $bd 'train.lock'
 if(-not ((Test-Path $lk) -and (AgoSecs $lk) -lt 21600)){
  $lc=Join-Path $bd 'learner.json'; if(Test-Path $lc){ try{ $j=([IO.File]::ReadAllText($lc)).TrimStart([char]0xFEFF) | ConvertFrom-Json; if($j.retrain -ne $false -or $j.reopen -ne $false){ $j | Add-Member -NotePropertyName retrain -NotePropertyValue $false -Force; $j | Add-Member -NotePropertyName reopen -NotePropertyValue $false -Force; [IO.File]::WriteAllText($lc,($j | ConvertTo-Json -Depth 6 -Compress),$U8) } }catch{} }
  $kit=$false; foreach($p in @((Join-Path $jd 'mindenv'),(Join-Path $jd 'llamacpp'),(Join-Path $bd 'mind'),(Join-Path $bd 'mind.gguf'),(Join-Path $bd 'Modelfile'))){ if(Test-Path $p){ Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue; $kit=$true } }
  if($env:USERPROFILE){ Get-ChildItem (Join-Path $env:USERPROFILE '.cache\huggingface\hub') -Directory -Filter 'models--unsloth--Llama-3.2-*' -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue; $kit=$true } }
  if($ox){ try{ if(((& $ox list 2>$null) -join "`n") -match '(?m)^jarvis-mind[:\s]'){ & $ox rm 'jarvis-mind' 2>$null | Out-Null; $kit=$true } }catch{} }
  if($kit){ [void]$did.Add('old training kit') } }
 # half-finished voice downloads once the voice is installed
 $vd=Join-Path $jd 'voice'; if((Test-Path $vd) -and (AgoSecs (Join-Path $bd 'mouth.json')) -lt 600){ Get-ChildItem $vd -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)\.(tar\.bz2|tar|part)$' -and $_.LastWriteTime -lt $old } | Remove-Item -Force -ErrorAction SilentlyContinue }
 $fr=0; try{ $fr=[math]::Round([math]::Max(0,((Get-PSDrive C -ErrorAction Stop).Free-$b0))/1GB,2) }catch{}
 $rb=0; try{ $sh=New-Object -ComObject Shell.Application; $rb=[math]::Round((($sh.Namespace(10).Items() | ForEach-Object { $_.Size } | Measure-Object -Sum).Sum)/1GB,2) }catch{}
 $o=@{at=(Get-Date).ToUniversalTime().ToString('o');freedGB=$fr;did=@($did);recycleBinGB=$rb}
 try{ ($o | ConvertTo-Json -Compress) | Set-Content (Join-Path $dbd 'clean.json') -Encoding UTF8 }catch{}; return $o }
function CleanDue{ $f=Join-Path $dbd 'clean.json'; if(-not (Test-Path $f)){ return $true }; try{ $j=Get-Content $f -Raw | ConvertFrom-Json; return ((Get-Date).ToUniversalTime()-([datetime]$j.at).ToUniversalTime()).TotalHours -ge 24 }catch{ return $true } }
function EmptyRecycle($b){ if(-not $b.ok){ throw 'emptying the Recycle Bin needs his yes first' }; Clear-RecycleBin -Force -ErrorAction SilentlyContinue; return @{ok=1;did='emptied the Recycle Bin'} }
# ---------- self-update (12/24/2026): Solo updates itself from its public GitHub repo, nothing else needed.
# Every 6 hours (and on "update yourself") it reads manifest.json, downloads only Solo's own files, checks each one
# (SHA-256 from the manifest, PowerShell files must parse, the page must keep its token slot), backs up the current
# files, installs, restarts itself, and a watchdog puts the backup back if the new server does not come up. ----------
$UPBASE='https://raw.githubusercontent.com/izaahmiller/jarvis-solo/main/'
$UPFILES=@('server.ps1','index.html','hands.ps1','ears.ps1','mouth.ps1','study.ps1','mind.ps1','store.ps1','train.ipynb')   # ears, mouth and the learner live in the brain folder
function UpDest($n){ if($n -match '^(ears|mouth|study)\.ps1$'){ return (Join-Path $bd $n) }; return (Join-Path $app $n) }
$verF=Join-Path $app 'version.json'; $updF=Join-Path $dbd 'update.json'
function InstalledVer{ try{ return [int](([IO.File]::ReadAllText($verF)).TrimStart([char]0xFEFF) | ConvertFrom-Json).v }catch{ return 0 } }
function UpBase{ $b=$UPBASE; $f=Join-Path $app 'update-source.json'; if(Test-Path $f){ try{ $x=[string](([IO.File]::ReadAllText($f)).TrimStart([char]0xFEFF) | ConvertFrom-Json).base; if($x -match '^https://raw\.githubusercontent\.com/[\w.-]+/[\w.-]+/[\w./-]+/$' -or $x -match '^http://127\.0\.0\.1:\d+/'){ $b=$x } }catch{} }; return $b }
function Fetch($u){ try{ [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072 }catch{}
 $w=New-Object System.Net.WebClient; $w.Headers.Add('User-Agent','JarvisSolo'); $w.Headers.Add('Cache-Control','no-cache'); try{ return $w.DownloadData($u+'?t='+[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) }finally{ $w.Dispose() } }
# one short note to his own phone, only after he said "connect my phone". The window has already taken names, numbers and health out of it
$PHONEURL='https://ntfy.sh/'
function PhoneSend($b){ $t=[string]$b.topic; if($t -notmatch '^jarvis-solo-[a-z2-9]{4}-[a-z2-9]{4}-[a-z2-9]{4}$'){ throw 'the phone code is not right' }; $m=[string]$b.text; if(-not $m){ throw 'nothing to send' }; if($m.Length -gt 600){ $m=$m.Substring(0,600) }
 $u=$PHONEURL; $f=Join-Path $app 'phone-source.json'; if(Test-Path $f){ try{ $x=[string](([IO.File]::ReadAllText($f)).TrimStart([char]0xFEFF) | ConvertFrom-Json).base; if($x -match '^http://127\.0\.0\.1:\d+/$'){ $u=$x } }catch{} }
 try{ [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072 }catch{}
 $z=$U8.GetBytes((@{topic=$t;title='Jarvis Solo';message=$m;priority=$(if($b.quiet){2}else{4})} | ConvertTo-Json -Compress)); $r=[Net.WebRequest]::Create($u); $r.Method='POST'; $r.ContentType='application/json'; $r.UserAgent='JarvisSolo'; $r.Timeout=8000; $r.ReadWriteTimeout=8000
 try{ $s=$r.GetRequestStream(); try{ $s.Write($z,0,$z.Length) }finally{ $s.Dispose() }; $a=$r.GetResponse(); $a.Close(); return @{ok=1} }catch{ $e=$_.Exception; while($e.InnerException){ $e=$e.InnerException }; $c=0; try{ $c=[int]$e.Response.StatusCode }catch{}; if($c -eq 429){ throw 'the notice service says too many notes for now' }; if($c){ throw ('the notice service said '+$c) }; throw 'could not reach the notice service' } }
function Sha($bytes){ $h=[Security.Cryptography.SHA256]::Create(); try{ return (($h.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '') }finally{ $h.Dispose() } }
function UpSave($o){ try{ ($o | ConvertTo-Json -Compress -Depth 4) | Set-Content $updF -Encoding UTF8 }catch{} }
function UpDue{ if(-not (Test-Path $updF)){ return $true }; try{ $j=([IO.File]::ReadAllText($updF)).TrimStart([char]0xFEFF) | ConvertFrom-Json; return ((Get-Date).ToUniversalTime()-([datetime]$j.at).ToUniversalTime()).TotalHours -ge 6 }catch{ return $true } }
function UpdateCheck($force){
 $now=(Get-Date).ToUniversalTime().ToString('o'); $have=InstalledVer; $base=UpBase
 try{ $m=[Text.Encoding]::UTF8.GetString((Fetch ($base+'manifest.json'))).TrimStart([char]0xFEFF) | ConvertFrom-Json }catch{ $em=[string]$_.Exception.Message; $why='could not reach GitHub right now, will try again in 6 hours'; if($em -match '404|Not Found'){ $why='self-updates switch on once his own jarvis-solo repo is on GitHub; until then he stays on this version' }; $o=@{at=$now;v=$have;result=$why;err=$em}; UpSave $o; return $o }
 $nv=[int]$m.v; $skip=0; try{ $skip=[int]([IO.File]::ReadAllText((Join-Path $app 'update-skip.txt'))).Trim() }catch{}
 if(-not $force -and $nv -le $skip){ $o=@{at=$now;v=$have;latest=$nv;result=('version '+$nv+' failed before, waiting for a newer one')}; UpSave $o; return $o }
 if($nv -le $have){ $o=@{at=$now;v=$have;latest=$nv;result='up to date'}; UpSave $o; return $o }
 $tmp=Join-Path $app 'update-tmp'; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force -Path $tmp | Out-Null
 $got=@()
 foreach($f in @($m.files)){ $n=[string]$f.name
  if($UPFILES -notcontains $n){ continue }                     # only Solo's own app files, nothing else on the computer
  try{ $b=Fetch ($base+$n) }catch{ $o=@{at=$now;v=$have;latest=$nv;result=('download failed: '+$n)}; UpSave $o; return $o }
  if($b.Length -lt 200 -or (Sha $b) -ne ([string]$f.sha256).ToLower()){ $o=@{at=$now;v=$have;latest=$nv;result=('check failed: '+$n+' (not installed)')}; UpSave $o; return $o }
  $p=Join-Path $tmp $n; [IO.File]::WriteAllBytes($p,$b)
  if($n -like '*.ps1'){ $er=$null; [void][System.Management.Automation.Language.Parser]::ParseFile($p,[ref]$null,[ref]$er); if($er -and $er.Count){ $o=@{at=$now;v=$have;latest=$nv;result=('check failed: '+$n+' has errors (not installed)')}; UpSave $o; return $o } }
  if($n -eq 'index.html' -and -not ([Text.Encoding]::UTF8.GetString($b)).Contains('__JARVIS_TOKEN__')){ $o=@{at=$now;v=$have;latest=$nv;result='check failed: page (not installed)'}; UpSave $o; return $o }
  $got+=$n }
 if(-not $got.Count){ $o=@{at=$now;v=$have;latest=$nv;result='nothing to install'}; UpSave $o; return $o }
 $bk=Join-Path $app 'backup'; Remove-Item $bk -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force -Path $bk | Out-Null
 foreach($n in $UPFILES){ $c=UpDest $n; if(Test-Path $c){ Copy-Item $c (Join-Path $bk $n) -Force } }; if(Test-Path $verF){ Copy-Item $verF (Join-Path $bk 'version.json') -Force }
 foreach($n in $got){ Copy-Item (Join-Path $tmp $n) (UpDest $n) -Force }
 @{v=$nv;at=$now;from='github'} | ConvertTo-Json -Compress | Set-Content $verF -Encoding UTF8
 Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
 $o=@{at=$now;v=$nv;from=$have;latest=$nv;result=('updated to version '+$nv);files=$got;restart=($got -contains 'server.ps1')}; UpSave $o
 try{ Add-Content (Join-Path $dbd 'outbox.jsonl') (@{id=('upd-'+$nv);kind='note';at=(Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ');data=@{text=('JARVIS SOLO UPDATED ITSELF to version '+$nv+' from GitHub ('+($got -join ', ')+'). Backup kept in solo\backup.');at=(Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')}} | ConvertTo-Json -Compress -Depth 4) -Encoding UTF8 }catch{}
 if($o.restart){ @{v=$nv;from=$have} | ConvertTo-Json -Compress | Set-Content (Join-Path $app 'update-trial.json') -Encoding UTF8; $script:restartNow=$true }
 return $o }
function Rollback{ $bk=Join-Path $app 'backup'; if(-not (Test-Path $bk)){ throw 'no backup to go back to' }
 $bad=InstalledVer; foreach($n in $UPFILES+@('version.json')){ $b=Join-Path $bk $n; if(Test-Path $b){ Copy-Item $b (UpDest $n) -Force } }; [string]$bad | Set-Content (Join-Path $app 'update-skip.txt') -Encoding ASCII
 UpSave @{at=(Get-Date).ToUniversalTime().ToString('o');v=(InstalledVer);result='went back to the previous version'}; $script:restartNow=$true; return @{ok=1;did='went back to the previous version'} }
# A small watchdog, written out as a plain script anyone can read (solo\restart.ps1), starts the new server. If that one is
# not answering within 90 seconds it puts the backup back, every file in its own place, and starts the old version.
$WATCHDOG=@'
# Jarvis Solo restart: starts the new version, and goes back to the previous one by itself if the new one does not come up
param([string]$app,[string]$bd,[int]$wait=180)
$exe=(Get-Process -Id $PID).Path; $st=Join-Path $app 'server.json'; $sv=[string][char]34+(Join-Path $app 'server.ps1')+[char]34
function Go{ $a=@{FilePath=$exe;ArgumentList=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$sv);PassThru=$true}; if($env:OS -eq 'Windows_NT'){ $a.WindowStyle='Hidden' }; return (Start-Process @a) }
function Up($t){ try{ $j=([IO.File]::ReadAllText($st)).TrimStart([char]0xFEFF) | ConvertFrom-Json; return ($j.state -eq 'running' -and (Get-Item -LiteralPath $st).LastWriteTime -gt $t) }catch{ return $false } }
Start-Sleep 3; $t0=Get-Date; $p=Go; $ok=$false
while(((Get-Date)-$t0).TotalSeconds -lt $wait){ Start-Sleep 1; if(Up $t0){ Start-Sleep 5; $ok=-not $p.HasExited; break }; if($p.HasExited){ break } }
$bk=Join-Path $app 'backup'
if(-not $ok -and (Test-Path -LiteralPath $bk)){ if(-not $p.HasExited){ try{ $p.Kill() }catch{}; Start-Sleep 1 }
 foreach($f in @(Get-ChildItem -LiteralPath $bk -File)){ $to=$app; if($f.Name -match '^(ears|mouth|study)\.ps1$'){ $to=$bd }; Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $to $f.Name) -Force }
 [void](Go) }
'@
function RestartSelf{ $f=Join-Path $app 'restart.ps1'; [IO.File]::WriteAllText($f,$WATCHDOG,$U8); $dq=[string][char]34; $exe=(Get-Process -Id $PID).Path; if(-not $exe){ $exe='powershell' }
 $a=@{FilePath=$exe;ArgumentList=@('-NoProfile','-ExecutionPolicy','Bypass','-File',($dq+$f+$dq),'-app',($dq+$app+$dq),'-bd',($dq+$bd+$dq))}; if($env:OS -eq 'Windows_NT'){ $a.WindowStyle='Hidden' }; Start-Process @a | Out-Null }
# ---------- a small local web server (loopback only) ----------
function Send($s,$code,$type,[byte[]]$body){
 $msg=@{200='OK';202='Accepted';204='No Content';400='Bad Request';403='Forbidden';404='Not Found';405='Method Not Allowed';500='Error'}[$code]
 $h="HTTP/1.1 $code $msg`r`nContent-Type: $type`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nConnection: close`r`n`r`n"
 $hb=$L1.GetBytes($h); $s.Write($hb,0,$hb.Length); if($body.Length){ $s.Write($body,0,$body.Length) }; $s.Flush() }
function Json($s,$o){ $j=$o | ConvertTo-Json -Depth 8 -Compress; Send $s 200 'application/json; charset=utf-8' ($U8.GetBytes([string]$j)) }
function Api($name,$b){
 switch($name){
  'ping'   { return @{ok=$true;v=$SV;ver=(InstalledVer);user=$env:USERNAME} }
  'update' { return (UpdateCheck $true) }
  'phone'  { return (PhoneSend $b) }
  'update_status' { $u=$null; try{ $u=([IO.File]::ReadAllText($updF)).TrimStart([char]0xFEFF) | ConvertFrom-Json }catch{}; return @{ver=(InstalledVer);last=$u} }
  'rollback' { return (Rollback) }
  'read'   { $f=SafePath $b.p; if(-not (Test-Path $f)){ return @{missing=$true} }; return @{text=[IO.File]::ReadAllText($f,$U8)} }
  'write'  { $f=SafePath $b.p; New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null
             if($b.append){ [IO.File]::AppendAllText($f,[string]$b.text,$U8) } else { WriteSafe $f ([string]$b.text) }; return @{ok=$true} }
  'list'   { $f=SafePath $b.p; if(-not (Test-Path $f)){ return @{names=@()} }; return @{names=@(Get-ChildItem $f | ForEach-Object { $_.Name })} }
  'del'    { $f=SafePath $b.p; if(-not $f.StartsWith($dbd+$SEP,[StringComparison]::OrdinalIgnoreCase)){ throw 'can only delete its own records' }; Remove-Item $f -Force -ErrorAction SilentlyContinue; return @{ok=$true} }
  'open'   { $u=[string]$b.url; if($u -notmatch '^https?://[^\s"]+$'){ throw 'only web links' }; Start-Process $u; return @{ok=$true} }
  'app'    { return (OpenApp $b.name) }
  'close'  { return (CloseApp $b.name) }
  'brainup' { return (BrainUp) }
  'vol'    { return (Vol ([string]$b.op) $b.level) }
  'notify' { Notify $b.text; return @{ok=$true} }
  'say'    { return (Say $b.text) }
  'hush'   { return (Hush) }
  'voice'  { return (StartVoice) }
  'state'  { return (State) }
  'hands'  { return (Hands ([string]$b.op) ([string]$b.a64)) }
  'clean'  { return (Clean) }
  'empty_recycle' { return (EmptyRecycle $b) }
  'files'  { return (FileOp $b) }
  'sys'    { return (SysOp $b) }
  'run'    { return (RunCmd $b.command) }
  'remind' { $t=[int64]$b.t; if($t -lt 1000000000000){ throw 'bad time' }; $id=[string]$t+'-'+(Get-Random -Maximum 99999)
             [IO.File]::WriteAllText((Join-Path (Join-Path $dbd 'rem') ($id+'.json')),(@{t=$t;text=[string]$b.text;every=$(if([string]$b.every -match '^(?i)(day|weekday|weekend|monday|tuesday|wednesday|thursday|friday|saturday|sunday)$'){([string]$b.every).ToLower()}else{''})} | ConvertTo-Json -Compress),$U8); return @{id=$id} }
  'remind_list' { return (RemList) }
  'remind_cancel' { return (RemCancel $b) }
  'web'    { return (WebStart $b.url) }
  'web_get' { return (WebGet $b.id) }
  'mind'   { return (RunJob 'mind' $b) }
  'store'  { return (RunJob 'store' $b) }
  'myfiles' { return (MyFiles) }
  'big'    { return (Big $b) }
  'gov'    { return (Gov ([bool]$b.now)) }
  'audit'  { Audit $(if([string]$b.c -match '^[ABC]$'){[string]$b.c}else{'A'}) $b.w $b.r; return @{ok=$true} }
  'idle'   { return @{min=[math]::Round((IdleMinutes),1);night=(Night)} }
  'backup' { return (Backup) }
  'restore' { return (Restore $b) }
  'selftest' { return (SelfTest) }
  default  { throw ('unknown api '+$name) } } }
# everything he or Jarvis does on this laptop through this server goes on the record: what and which class, never what was typed
$READONLY='^(list|find|info|show|read_text|battery|wifi_list|system_info|read|handles|waitnew|active|windows|clip_get)$'
function Record($n,$b,$bad){ $w=''; $c='B'
 switch($n){
  'open'  { $w='opened '+(([string]$b.url -replace '^https?://(www\.)?','') -split '[/?#]')[0] } 'app' { $w='opened the app '+$b.name } 'close' { $w='closed '+$b.name }
  'files' { if([string]$b.action -match $READONLY){ return }; $f=[string]$b.path; if(-not $f){ $f=[string]$b.from }; $w='files: '+$b.action+$(if($f){' '+($f -split '[\\/]')[-1]}); if([string]$b.action -eq 'recycle'){ $c='C' } }
  'sys'   { if([string]$b.action -match $READONLY){ return }; $w='laptop: '+([string]$b.action -replace '_',' ') } 'vol' { $w='volume '+$b.op }
  'hands' { if([string]$b.op -match $READONLY){ return }; $w='on screen: '+$b.op } 'run' { $w='ran a command you approved'; $c='C' } 'empty_recycle' { $w='emptied the Recycle Bin'; $c='C' }
  'remind' { $w='set a reminder' } 'remind_cancel' { $w='canceled a reminder' } 'clean' { $w='cleaned up junk files' } 'backup' { $w='made a backup' } 'restore' { $w='restored a backup'; $c='C' } 'update' { $w='checked for an update' } 'rollback' { $w='went back to the previous version' }
  default { return } }
 Audit $c $w $(if($bad){'did not work: '+$bad.Substring(0,[Math]::Min(100,$bad.Length))}else{'done'}) }
function Serve($c){
 $c.ReceiveTimeout=8000; $s=$c.GetStream(); $buf=New-Object byte[] 65536; $ms=New-Object IO.MemoryStream; $hend=-1; $txt=''
 while($hend -lt 0 -and $ms.Length -lt 65536){ $n=$s.Read($buf,0,$buf.Length); if($n -le 0){ break }; $ms.Write($buf,0,$n); $txt=$L1.GetString($ms.ToArray()); $hend=$txt.IndexOf("`r`n`r`n") }
 if($hend -lt 0){ return }
 $lines=$txt.Substring(0,$hend) -split "`r`n"; $rl=$lines[0] -split ' '; $method=$rl[0]; $path=($rl[1] -split '\?')[0]; $H=@{}
 foreach($ln in $lines[1..($lines.Count-1)]){ $i=$ln.IndexOf(':'); if($i -gt 0){ $H[$ln.Substring(0,$i).Trim().ToLower()]=$ln.Substring($i+1).Trim() } }
 $hostH=[string]$H['host']; if($hostH -ne "127.0.0.1:$PORT" -and $hostH -ne "localhost:$PORT"){ Send $s 403 'text/plain' ($U8.GetBytes('no')); return }   # blocks DNS-rebinding tricks
 $len=0; [void][int]::TryParse([string]$H['content-length'],[ref]$len); if($len -gt 64000000){ Send $s 400 'text/plain' ($U8.GetBytes('too big')); return }
 $all=$ms.ToArray(); $have=$all.Length-($hend+4); $body=New-Object byte[] $len; if($len -gt 0){ [Array]::Copy($all,$hend+4,$body,0,[math]::Min($have,$len)) }
 while($have -lt $len){ $n=$s.Read($body,$have,$len-$have); if($n -le 0){ break }; $have+=$n }
 if($method -eq 'GET' -and ($path -eq '/' -or $path -eq '/index.html')){
  $f=Join-Path $app 'index.html'; if(-not (Test-Path $f)){ Send $s 404 'text/plain' ($U8.GetBytes('app not installed')); return }
  $html=[IO.File]::ReadAllText($f,$U8).Replace('__JARVIS_TOKEN__',$TOK); Send $s 200 'text/html; charset=utf-8' ($U8.GetBytes($html)); return }
 if($method -eq 'GET' -and $path -eq '/favicon.ico'){ Send $s 204 'text/plain' (New-Object byte[] 0); return }
 if($path -like '/mcp/*' -and $method -ne 'POST'){ Send $s 405 'text/plain' ($U8.GetBytes('no')); return }
 if($method -eq 'POST' -and $path -like '/mcp/*'){ Mcp $c $s $path $H $body; return }
 if($method -eq 'POST' -and $path -like '/api/*'){
  $script:pageAt=Get-Date; if([string]$H['x-jarvis-token'] -ne $TOK){ Send $s 403 'text/plain' ($U8.GetBytes('no')); return }
  if($path -eq '/api/attach'){ $o=$null; try{ $o=Attach ([string]$H['x-name']) $body }catch{ $o=@{error=[string]$_.Exception.Message} }; try{ Audit 'A' 'saved a file you attached' $(if($o.error){$o.error}else{'done'}) }catch{}; Json $s $o; return }
  $b=$null; try{ if($len){ $b=$U8.GetString($body) | ConvertFrom-Json } }catch{ Json $s @{error='bad json'}; return }
  if(-not $b){ $b=New-Object PSObject }
  if($path -eq '/api/peek'){ try{ $f=SafePath $b.p; if(-not ($f.StartsWith($wsd+$SEP,[StringComparison]::OrdinalIgnoreCase) -or $f.StartsWith((Join-Path $root 'My Files')+$SEP,[StringComparison]::OrdinalIgnoreCase))){ throw 'not from there' }; if(-not (Test-Path -LiteralPath $f -PathType Leaf)){ throw 'it is not there' }
    $ty=@{'.png'='image/png';'.jpg'='image/jpeg';'.jpeg'='image/jpeg';'.gif'='image/gif';'.webp'='image/webp'}[[IO.Path]::GetExtension($f).ToLower()]; if($ty){ Send $s 200 $ty ([IO.File]::ReadAllBytes($f)) } else { Send $s 200 'text/plain' ($U8.GetBytes('ok')) } }catch{ Json $s @{error=[string]$_.Exception.Message} }; return }
  $t0=Get-Date; $bad=''; $o=$null; try{ $o=Api $path.Substring(5) $b }catch{ $bad=[string]$_.Exception.Message; $o=@{error=$bad} }
  try{ Record $path.Substring(5) $b $bad }catch{}   # on the record before it answers
  Json $s $o; Slow $path.Substring(5) $t0
  return }
 Send $s 404 'text/plain' ($U8.GetBytes('not found')) }

$l=New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback,$PORT)
try{ $l.Start() }catch{ Beat ('port busy: '+$_); exit }
Beat 'running'; Slow 'start' $script:procAt; try{ CalmWatch }catch{}; try{ StartVoice | Out-Null }catch{}
# keep the Jarvis Solo shortcut on his desktop (puts it back if it was deleted or never made)
if($env:OS -eq 'Windows_NT'){ try{ $dk=[Environment]::GetFolderPath('Desktop'); $lnk=Join-Path $dk 'Jarvis Solo.lnk'; $vbs=Join-Path $app 'Jarvis Solo.vbs'
 if($dk -and (Test-Path $vbs) -and -not (Test-Path $lnk)){ $ws=New-Object -ComObject WScript.Shell; $sc=$ws.CreateShortcut($lnk); $sc.TargetPath=(Join-Path $env:WINDIR 'System32\wscript.exe'); $sc.Arguments=([char]34)+$vbs+([char]34); $sc.IconLocation=(Join-Path $env:WINDIR 'System32\shell32.dll')+',43'; $sc.Description='Jarvis Solo: your own Jarvis on this laptop'; $sc.Save() } }catch{} }
$trF=Join-Path $app 'update-trial.json'; if(Test-Path $trF){ try{ $tr=([IO.File]::ReadAllText($trF)).TrimStart([char]0xFEFF) | ConvertFrom-Json; if((InstalledVer) -lt [int]$tr.v){ [string]$tr.v | Set-Content (Join-Path $app 'update-skip.txt') -Encoding ASCII; UpSave @{at=(Get-Date).ToUniversalTime().ToString('o');v=(InstalledVer);result=('version '+$tr.v+' did not start, so the watchdog put the previous version back')} } }catch{}; Remove-Item $trF -Force -ErrorAction SilentlyContinue }
$lastTick=Get-Date; $script:startAt=Get-Date; $script:pageAt=Get-Date; $script:openAt=[datetime]::MinValue
$park=New-Object System.Collections.ArrayList
while($true){
 try{
  # the browser opens spare connections it may use later: an empty one is set aside, so it never holds up a real request
  $did=$false; while($l.Pending()){ $c=$l.AcceptTcpClient(); $c.NoDelay=$true; [void]$park.Add(@{c=$c;at=(Get-Date)}); $did=$true }
  foreach($x in @($park)){ $c=$x.c; $go=$false; $end=$false; try{ if($c.Available -gt 0){ $go=$true } elseif($c.Client.Poll(0,[Net.Sockets.SelectMode]::SelectRead) -and $c.Available -eq 0){ $end=$true } elseif(((Get-Date)-$x.at).TotalSeconds -gt 180){ $end=$true } }catch{ $end=$true }
   if($go){ $did=$true; try{ Serve $c }catch{ if([string]$_.Exception.Message -notmatch 'transport connection'){ try{ [IO.File]::AppendAllText((Join-Path $dbd 'slow.log'),((Get-Date).ToString('s')+' dropped a request: '+$_.Exception.Message+"`n"),$U8) }catch{} } }; $end=$true }
   if($end){ $park.Remove($x); if([object]::ReferenceEquals($script:held,$c)){ $script:held=$null } else { try{ $c.Close() }catch{} } } }
  if(-not $did){ Start-Sleep -Milliseconds 20 }
  if(((Get-Date)-$lastTick).TotalSeconds -ge 15){ $lastTick=Get-Date; Tick; Slow 'tick' $lastTick }
  if(Test-Path $stopF){ DropStop; break }
  if($script:restartNow){ break }
 }catch{ Start-Sleep -Milliseconds 200 }
}
foreach($k in @($script:bigP.Keys)){ if($k -ne 'auth'){ try{ BigStop $k }catch{} } }; $l.Stop(); if($script:cwP){ try{ $script:cwP.Stop(); $script:cwP.Dispose() }catch{} }
if($script:restartNow){ try{ $mx.ReleaseMutex() }catch{}; try{ $mx.Dispose() }catch{}; RestartSelf }
