# Jarvis background learner. Studies between 8pm and 10am, never during the dial day, and pauses while Jarvis is answering.
$ErrorActionPreference='SilentlyContinue'
$dir=Join-Path $env:USERPROFILE 'Documents\Jarvis\brain'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
$out=Join-Path $dir 'study.jsonl'; $busy=Join-Path $dir 'busy'; $cfg=Join-Path $dir 'learner.json'
$ollama=Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'
try{[System.Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'}catch{}
$mx=New-Object System.Threading.Mutex($false,'Global\JarvisLearner'); if(-not $mx.WaitOne(0)){exit}
$pulled=$false
# Smooth-laptop mode: Jarvis keeps learning while he works, and backs off only when the laptop is short on memory or CPU.
try{Add-Type -Namespace J -Name Idle -MemberDefinition '[StructLayout(LayoutKind.Sequential)] public struct LII{public uint cbSize; public uint dwTime;} [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LII p); public static uint Ms(){LII l=new LII(); l.cbSize=(uint)Marshal.SizeOf(l); GetLastInputInfo(ref l); return ((uint)Environment.TickCount-l.dwTime);}'}catch{}
function IdleMin{ try{[J.Idle]::Ms()/60000}catch{999} }
function Unload($m){ $b=@{model=$m;keep_alive=0}|ConvertTo-Json; try{Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/generate' -Method Post -Body $b -ContentType 'application/json' -TimeoutSec 30|Out-Null}catch{} }
function Calm{ Get-Process -Name 'ollama*','llama*' -ErrorAction SilentlyContinue | ForEach-Object { try{ if($_.PriorityClass -ne 'Idle'){$_.PriorityClass='BelowNormal'} }catch{} } }
# Every pass writes what it did, or why it couldn't, to learn.json, so a stalled learner can be fixed instead of guessed at.
$learnF=Join-Path $dir 'learn.json'; $saved=0; $misses=0; $chatErr=''; $ddgOff=[datetime]::MinValue; $ddgWait=1; $ddgWhy=''; $src1=''
function Stage($s,$why){ if($s -eq 'saved'){$script:saved++; $script:misses=0}else{$script:misses++}
 try{ [IO.File]::WriteAllText($learnF,(@{at=(Get-Date).ToUniversalTime().ToString('o');stage=$s;why=([string]$why).Trim();saved=$script:saved;misses=$script:misses;source=$script:src1}|ConvertTo-Json -Compress),(New-Object Text.UTF8Encoding $false)) }catch{} }
# Backup source when web search gives nothing: Wikipedia's free public search. Off until learner.json has a contact, which Wikipedia asks apps to send. Only the topic and that contact are sent.
function WikiSnips($topic,$contact){
 $o=@(); $w=@([regex]::Matches($topic,'[A-Za-z0-9]{4,}')|ForEach-Object{$_.Value}|Select-Object -First 6); if($w.Count -eq 0){return $o}
 foreach($q in @($topic,($w -join ' OR '))){
  $u='https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&generator=search&gsrlimit=5&prop=extracts&exintro=1&explaintext=1&exlimit=5&gsrsearch='+[uri]::EscapeDataString($q)
  $j=Invoke-RestMethod -Uri $u -UserAgent "JarvisLearner/1.0 ($contact)" -TimeoutSec 20
  foreach($p in @($j.query.pages)){ if($p.extract){ $x=[string]$p.extract; $o+=$p.title+': '+$x.Substring(0,[Math]::Min(500,$x.Length)) } }
  if($o.Count -ge 2){break}; Start-Sleep 2
 }
 return $o }
function Up{ try{Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/tags' -TimeoutSec 5|Out-Null;$true}catch{$false} }
# Talks to the own brain. Same memory settings as the Jarvis page (ctx.txt) so the brain never reloads between them,
# and it lets go the moment Jarvis needs to answer him (busy file), instead of making him wait behind a study answer.
try{ Add-Type -AssemblyName System.Net.Http }catch{}
$script:hc=$null
# the Jarvis engine measures the laptop and writes gov.json. No fresh go-ahead there = no studying
$script:thr=3; $script:ctx=8192; $dayF=Join-Path $dir 'study-day.json'; $k9=0
function GovStop{ $f=Join-Path $dir 'gov.json'; if(-not (Test-Path $f) -or ((Get-Date)-(Get-Item $f).LastWriteTime).TotalSeconds -gt 90){ return 'the Jarvis engine is not running' }
 try{ $j=([IO.File]::ReadAllText($f)).TrimStart([char]0xFEFF) | ConvertFrom-Json }catch{ return '' }; if([int]$j.threads -ge 1){ $script:thr=[int]$j.threads }; if([int]$j.bg -lt 2){ return [string]$j.why }
 $script:maxS=4*3600; if($j.set.studyHours -ne $null){ $script:maxS=[double]$j.set.studyHours*3600 }; return '' }
# how long it studied today, so the processor is not run hard all night
function DaySecs($add){ $d=(Get-Date).AddHours(-10).ToString('yyyy-MM-dd'); $s=0.0; if(Test-Path $dayF){ try{ $j=[IO.File]::ReadAllText($dayF) | ConvertFrom-Json; if($j.d -eq $d){ $s=[double]$j.s } }catch{} }; if($add -gt 0){ $s+=$add; [IO.File]::WriteAllText($dayF,(@{d=$d;s=[math]::Round($s)} | ConvertTo-Json -Compress)) }; return $s }
function Chat($sys,$user,$model){ $script:chatErr=''
 # Qwen3 must not think out loud (slow and it would end up in his lessons): think off, /no_think, and strip any reasoning left over
 $qw=(([string]$model -like 'qwen3*') -and ([string]$model -notlike '*instruct*')); if($qw){ $sys=[string]$sys+"`nAnswer directly. Never show your reasoning. /no_think"; $user=[string]$user+' /no_think' }
 $o=@{model=$model;stream=$false;keep_alive='10m';options=@{temperature=0.3;num_ctx=$script:ctx;num_predict=900;num_thread=$script:thr};messages=@(@{role='system';content=$sys},@{role='user';content=$user})}; if($qw){ $o.think=$false }
 $b=$o|ConvertTo-Json -Depth 6
 try{
  if(-not $script:hc){ $script:hc=New-Object System.Net.Http.HttpClient; $script:hc.Timeout=[TimeSpan]::FromSeconds(300) }
  $cts=New-Object System.Threading.CancellationTokenSource
  $body=New-Object System.Net.Http.StringContent($b,[Text.Encoding]::UTF8,'application/json')
  $t=$script:hc.PostAsync('http://127.0.0.1:11434/api/chat',$body,$cts.Token)
  while(-not $t.IsCompleted){
   Start-Sleep -Milliseconds 250; $k9++; if($k9 % 12 -eq 0){ $gw=GovStop; if($gw){ $cts.Cancel(); $script:chatErr='paused: '+$gw; return '' } }
   if((Test-Path $busy) -and ((Get-Date)-(Get-Item $busy).LastWriteTime).TotalSeconds -lt 90){ $cts.Cancel(); $script:chatErr='stopped so Jarvis could answer him'; return '' }
  }
  if($t.IsFaulted -or $t.IsCanceled){ $script:chatErr=[string]$t.Exception.GetBaseException().Message; return '' }
  $r=$t.Result; $txt=$r.Content.ReadAsStringAsync().Result
  if(-not $r.IsSuccessStatusCode){ $script:chatErr=('HTTP '+[int]$r.StatusCode+': '+$txt); return '' }
  $c=[string](($txt|ConvertFrom-Json).message.content); $k=$c.LastIndexOf('</think>'); if($k -ge 0){ $c=$c.Substring($k+8) }; $c=($c -replace '(?s)<think>.*$','').Trim()
  if($qw -and $c -match '^(?i)\s*(okay[,. ]|ok[,. ]|alright|hmm|let me |the user |he asked|i need to |first,)'){ $ps=@($c -split '\r?\n\s*\r?\n'); if($ps.Count -gt 1){ $c=$ps[$ps.Count-1].Trim() } }
  return $c
 }catch{ $script:chatErr=$_.Exception.Message; return '' } }
$scoreF=Join-Path $dir 'score.json'; $weakF=Join-Path $dir 'weak.txt'
function Score($pts,$why,$res){
 $s=@{points=0;wins=0;losses=0;streak=0;best=0;level=1;log=@()}
 if(Test-Path $scoreF){ try{ $j=Get-Content $scoreF -Raw -Encoding UTF8 | ConvertFrom-Json; foreach($k in 'points','wins','losses','streak','best','level'){ if($j.$k -ne $null){$s[$k]=[int]$j.$k} }; $s.log=@($j.log) }catch{} }
 $s.points+=$pts; if($pts -gt 0){$s.streak++}else{$s.streak=0}; if($s.streak -gt $s.best){$s.best=$s.streak}
 if($res -eq 'win'){$s.wins++}; if($res -eq 'loss'){$s.losses++}
 $s.level=[int][math]::Floor([math]::Sqrt([math]::Max(0,$s.points)/25))+1
 $sign=''; if($pts -ge 0){$sign='+'}
 $s.log=@(@($s.log) + "$(Get-Date -f 'MM/dd HH:mm') $sign$pts $why" | Select-Object -Last 40)
 $s.at=(Get-Date).ToUniversalTime().ToString('o')
 $s | ConvertTo-Json -Depth 3 | Set-Content $scoreF -Encoding UTF8
}
function Weak($t,$times){ for($i=0;$i -lt $times;$i++){ Add-Content $weakF $t -Encoding UTF8 } }
function Unweak($t){ if(Test-Path $weakF){ @(Get-Content $weakF -Encoding UTF8 | Where-Object { $_ -ne $t }) | Set-Content $weakF -Encoding UTF8 } }
# Duel: Jarvis (with everything it learned, or its retrained brain) vs the same AI with none of it, judged blind.
# Reward only when Jarvis wins: +5, and its winning answer becomes training data. Loss: -5 and forced extra practice on that topic.
function WJ($path,$obj){ [IO.File]::WriteAllText($path,($obj | ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding $false)) }
$lastChk=[datetime]::MinValue
$lastReopen=[datetime]::MinValue
function PickTopic($c){
 $ex=Join-Path $dir 'topics-extra.txt'; $gd=Join-Path $dir 'topics-good.txt'
 $base=@($c.topics); $extra=@(); if(Test-Path $ex){$extra=@(Get-Content $ex -Encoding UTF8 | Where-Object {$_.Trim().Length -gt 5})}
 $good=@(); if(Test-Path $gd){$good=@(Get-Content $gd -Encoding UTF8 | Select-Object -Last 300)}
 if((Test-Path $weakF) -and (Get-Random -Maximum 100) -lt 40){ $wk=@(Get-Content $weakF -Encoding UTF8 | Where-Object {$_.Trim()}); if($wk.Count -gt 0){ return ($wk | Get-Random) } }
 $roll=Get-Random -Maximum 100
 if($roll -lt 35 -and $good.Count -gt 5){return ($good|Get-Random)}
 if($roll -lt 70 -and $extra.Count -gt 0){return ($extra|Get-Random)}
 return ($base+$extra|Get-Random)
}
function GrowTopics($c){
 $ex=Join-Path $dir 'topics-extra.txt'; $known=@($c.topics); if(Test-Path $ex){$known+=@(Get-Content $ex -Encoding UTF8)}
 $recent=($known|Select-Object -Last 60) -join '; '
 # his standing directive (written here by Jarvis Solo) steers what to study: grow with no ceiling, measured honestly
 $dv=''; $dvf=Join-Path $dir 'directive.txt'; if(Test-Path $dvf){ try{ $dv=([IO.File]::ReadAllText($dvf)) -replace '\s+',' '; if($dv.Length -gt 900){ $dv=$dv.Substring(0,900) } }catch{} }
 $dvl=''; if($dv){ $dvl=' His standing directive for you (your main purpose; his money, safety and honesty rules always win): '+$dv }
 $t=Chat ("You choose what Jarvis studies next."+$dvl+" Jarvis is the AI chief of staff for his owner, a new life insurance agent who wants to make, keep and grow as much money as possible and wants Jarvis to keep getting smarter with no limit. Suggest 6 NEW, specific study topics from ANY field that could make or save him money or make Jarvis smarter: insurance sales, any business model, investing, stocks, crypto, real estate, taxes, credit, marketing, content, negotiation, leadership, recruiting, AI, tech, psychology, health and performance, faith and mindset. Go deeper and more advanced than the topics already covered. One topic per line, under 12 words each, no numbering, nothing else.") ("Already covered (do not repeat): $recent") $c.model
 $kn=@{}; foreach($k in $known){$kn[$k.Trim().ToLower()]=1}
 foreach($l in ($t -split "`n")){ $x=($l -replace '^[\s\-\*\d\.\)]+','').Trim(); if($x.Length -ge 8 -and $x.Length -le 100 -and -not $kn.ContainsKey($x.ToLower())){ Add-Content -Path $ex -Value $x -Encoding UTF8; $kn[$x.ToLower()]=1 } }
}
$lastHk=[datetime]::MinValue
function Trim($f,$keep){ if(Test-Path $f){ $l=@(Get-Content $f -Encoding UTF8); if($l.Count -gt $keep){ $l[($l.Count-$keep)..($l.Count-1)] | Set-Content $f -Encoding UTF8 } } }
function Housekeep{
 if(((Get-Date)-$script:lastHk).TotalHours -lt 6){return}; $script:lastHk=Get-Date
 # Jarvis's own files: trim what it no longer needs (allowed without asking)
 Trim (Join-Path $dir 'train.log') 2000; Trim (Join-Path $dir 'topics-good.txt') 3000
 $tx=Join-Path $dir 'topics-extra.txt'; if(Test-Path $tx){ $u=@(Get-Content $tx -Encoding UTF8 | Sort-Object -Unique); if($u.Count -gt 5000){$u=$u[($u.Count-5000)..($u.Count-1)]}; $u | Set-Content $tx -Encoding UTF8 }
 Remove-Item (Join-Path $env:TEMP 'OllamaSetup.exe') -Force -ErrorAction SilentlyContinue
 # Junk he allowed Jarvis to clear on its own (12/24/2026): Windows temp files older than 2 days, once a day.
 # His own files, Downloads and the Recycle Bin are never touched without his yes.
 $jf=Join-Path $dir 'junk.json'; $jl=[datetime]::MinValue; if(Test-Path $jf){ try{$jl=[datetime](Get-Content $jf -Raw | ConvertFrom-Json).at}catch{} }
 if(((Get-Date)-$jl).TotalHours -ge 24){ $b0=0; try{$b0=(Get-PSDrive C).Free}catch{}
  Get-ChildItem $env:TEMP -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
  $fr=0; try{$fr=[math]::Round(((Get-PSDrive C).Free-$b0)/1GB,2)}catch{}; @{at=(Get-Date).ToString('o'); freedGB=[math]::Max(0,$fr)} | ConvertTo-Json | Set-Content $jf -Encoding UTF8 }
 # The rest of the computer: only measure and report. Jarvis asks him before deleting anything.
 $gb={param($p) try{[math]::Round(((Get-ChildItem $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum)/1GB,2)}catch{0}}
 $tmp=& $gb $env:TEMP
 $rb=0; try{$sh=New-Object -ComObject Shell.Application; $rb=[math]::Round((($sh.Namespace(10).Items() | ForEach-Object {$_.Size} | Measure-Object -Sum).Sum)/1GB,2)}catch{}
 $dl=@(); $dp=Join-Path $env:USERPROFILE 'Downloads'; if(Test-Path $dp){ $dl=@(Get-ChildItem $dp -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -gt 200MB -and $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Sort-Object Length -Descending | Select-Object -First 10 | ForEach-Object { @{name=$_.Name; gb=[math]::Round($_.Length/1GB,2); days=[int]((Get-Date)-$_.LastWriteTime).TotalDays} }) }
 $free=0; try{$free=[math]::Round((Get-PSDrive C).Free/1GB,1)}catch{}
 @{at=(Get-Date).ToUniversalTime().ToString('o'); tempGB=$tmp; recycleGB=$rb; freeGB=$free; downloadsOld=$dl} | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $dir 'cleanup.json') -Encoding UTF8
}
function Dec($t){ $t=[regex]::Replace($t,'<[^>]+>',''); [System.Net.WebUtility]::HtmlDecode($t).Trim() }
# Knowledge library: his checked notes, copied here by the Jarvis page (library.txt).
# When web search is blocked or empty, study these instead, so the learner never sits idle.
$libF=Join-Path $dir 'library.txt'
function LibSnips($topic){ if(-not (Test-Path $libF)){ return @() }
 $raw=[IO.File]::ReadAllText($libF,[Text.Encoding]::UTF8); $doc=''; $all=@()
 foreach($blk in ($raw -split '\r?\n\s*\r?\n|\r?\n(?=\s*(?:[-*]|\d+[.)])\s)|\r?\n(?=### )')){ $b=$blk.Trim(); if($b.Length -lt 40){ if($b -match '^### (.+)$'){ $doc=$Matches[1] }; continue }
  if($b -match '^### (\S+)\s*\n([\s\S]*)$'){ $doc=$Matches[1]; $b=$Matches[2].Trim(); if($b.Length -lt 40){continue} }
  $all+=[pscustomobject]@{doc=$doc;text=($b -replace '\s+',' ')} }
 if(-not $all.Count){ return @() }
 $stop='with|that|this|from|your|have|what|when|they|them|then|than|into|about|their|there|which|would|could|should|will|been|were|more|most|some|such|only|also|very|just|like|over|best|tips|how|the|and|for'
 $words=@(($topic.ToLower() -split '[^a-z0-9]+') | Where-Object { $_.Length -gt 2 -and $_ -notmatch ('^('+$stop+')$') } | ForEach-Object { if($_.Length -gt 4){ ($_ -replace 'ies$','y') -replace '(ing|ed|es|s)$','' }else{ $_ } } | Select-Object -Unique)
 $low=@($all | ForEach-Object { $_.text.ToLower() }); $N=[double]$low.Count; $wt=@{}
 foreach($w in $words){ $df=@($low | Where-Object { $_.Contains($w) }).Count; $wt[$w]=$(if($df){[Math]::Log(1+$N/$df)}else{0}) }
 $scored=for($i=0;$i -lt $all.Count;$i++){ $k=0.0; foreach($w in $words){ if($low[$i].Contains($w)){$k+=$wt[$w]} }; [pscustomobject]@{a=$all[$i];k=$k+(Get-Random -Maximum 0.3)} }
 $top=@($scored | Sort-Object k -Descending | Select-Object -First 6)
 if($top[0].k -lt 1){ $d=($all | Get-Random).doc; $top=@($scored | Where-Object { $_.a.doc -eq $d } | Select-Object -First 6) }
 return @($top | ForEach-Object { '['+$_.a.doc+'] '+$_.a.text.Substring(0,[Math]::Min(600,$_.a.text.Length)) }) }
function LiteSnips($q){ try{ $w=Invoke-WebRequest -UseBasicParsing -Uri ('https://lite.duckduckgo.com/lite/?q='+[uri]::EscapeDataString($q)) -UserAgent 'Mozilla/5.0' -TimeoutSec 20; $h=[string]$w.Content
  $o=@(); foreach($m in [regex]::Matches($h,"class=['""]result-link['""][^>]*>([\s\S]*?)</a>[\s\S]*?class=['""]result-snippet['""][^>]*>([\s\S]*?)</td>")){ if($o.Count -lt 8){ $o+=(Dec $m.Groups[1].Value)+': '+(Dec $m.Groups[2].Value) } }; return $o }catch{ return @() } }

Stage 'started' 'no study pass finished yet'
while($true){
 try{
  $c=New-Object PSObject -Property @{model='qwen3:4b-instruct';topics=@('final expense closing on the first call')}; if(Test-Path $cfg){$c=Get-Content $cfg -Raw|ConvertFrom-Json}
  # settings that must match the Jarvis window, so both share one loaded brain: which brain is in charge and how big its memory is
  if(-not $c.extract){ $c | Add-Member -NotePropertyName extract -NotePropertyValue 'Turn these search results into 1 to 3 practical lessons for a new life insurance agent who also wants to grow his money and skills. Only use facts found in the results. Plain words, one short paragraph each, no links, no hype. If nothing useful is there, reply NONE.' -Force }
  if(-not $c.review){ $c | Add-Member -NotePropertyName review -NotePropertyValue 'Check these lessons against the search results. Keep only what the results support, fix anything overstated, and return the corrected lessons in plain words. If nothing holds up, reply NONE.' -Force }
  $bn=Join-Path $dir 'brain-now.txt'; if(Test-Path $bn){ $x=([IO.File]::ReadAllText($bn)).Trim(); if($x -match '^[\w.:/-]{3,80}$'){ $c.model=$x } }
  $cf=Join-Path $dir 'ctx.txt'; if(Test-Path $cf){ $x=0; if([int]::TryParse(([IO.File]::ReadAllText($cf)).Trim(),[ref]$x) -and $x -ge 4096 -and $x -le 65536){ $script:ctx=$x } }
  Housekeep
  $hq=(Get-Date).Hour; if($hq -ge 10 -and $hq -lt 20 -and -not $c.allday){ Stage 'resting' 'your dial day, 10am to 8pm: ReadyMode comes first. I study again at 8pm'; Start-Sleep 120; continue }
  if((Test-Path $busy) -and ((Get-Date)-(Get-Item $busy).LastWriteTime).TotalSeconds -lt 90){Stage 'waiting' 'Jarvis is answering him';Start-Sleep 5;continue}
  $gw=GovStop; if($gw){ Stage 'waiting' $gw; Start-Sleep 30; continue }
  if((DaySecs 0) -ge $script:maxS){ Stage 'resting' 'done studying for today, letting the laptop rest'; Start-Sleep 300; continue }
  $t0=Get-Date
  Calm
  if(-not (Up)){ if(Test-Path $ollama){Start-Process $ollama -ArgumentList 'serve' -WindowStyle Hidden}; Stage 'brain-down' 'Ollama is not answering'; Start-Sleep 20; continue }
  if(-not $pulled){ $tags=Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/tags' -TimeoutSec 10; if(-not ($tags.models|?{$_.name -like ($c.model+'*')})){ if(Test-Path $ollama){Start-Process $ollama -ArgumentList 'pull',$c.model -WindowStyle Hidden -Wait} }; $pulled=$true }
  if(-not $c.contact -and (Get-Date) -lt $script:ddgOff -and -not (Test-Path $libF)){Stage 'no-sources' $script:ddgWhy;Start-Sleep 30;continue}
  $script:loopN++; if($script:loopN % 5 -eq 1){GrowTopics $c}
  $topic=PickTopic $c
  $q=$topic+' '+(@('tips','strategy','mistakes','best practices','examples','2026','advanced','data','case study','how the top 1% do it')|Get-Random)
  $h=''; $why='search is resting after a block'; $script:src1='search'
  if((Get-Date) -ge $script:ddgOff){ try{ $w=Invoke-WebRequest -UseBasicParsing -Uri ('https://html.duckduckgo.com/html/?q='+[uri]::EscapeDataString($q)) -UserAgent 'Mozilla/5.0' -TimeoutSec 20; $h=$w.Content; $why="search answered $($w.StatusCode) with no results" }catch{ $why='search error: '+$_.Exception.Message } }
  if($h -is [byte[]]){$h=[Text.Encoding]::UTF8.GetString($h)}
  $sn=@(); foreach($m in [regex]::Matches($h,'class="result__a"[^>]*>([\s\S]*?)</a>[\s\S]*?class="result__snippet"[^>]*>([\s\S]*?)</a>')){ if($sn.Count -lt 8){$sn+=(Dec $m.Groups[1].Value)+': '+(Dec $m.Groups[2].Value)} }
  if($sn.Count -lt 2){
   # Blocked or empty: give the search site a rest (1 minute, doubling up to 60).
   if((Get-Date) -ge $script:ddgOff){$script:ddgOff=(Get-Date).AddMinutes($script:ddgWait);$script:ddgWait=[Math]::Min(60,$script:ddgWait*2);$script:ddgWhy=$why}
   $why=$script:ddgWhy
   if($c.contact){ $script:src1='wikipedia'; try{$sn=@(WikiSnips $topic $c.contact)}catch{$why+='; wikipedia error: '+$_.Exception.Message} }
   if($sn.Count -lt 2 -and ($script:loopN % 4 -eq 0)){ $sn=@(LiteSnips $q); if($sn.Count -ge 2){ $script:src1='search-lite' } }
   if($sn.Count -lt 2){ $sn=@(LibSnips $topic); if($sn.Count -ge 2){ $script:src1='library' } }
   if($sn.Count -lt 2){Stage 'no-sources' $why;Start-Sleep 30;continue}
  } else { $script:ddgWait=1 }
  $src=$sn -join "`n"
  $t=Chat $c.extract ("Topic: $topic`n`nSearch results:`n$src") $c.model
  if($t.Length -lt 20){Stage 'no-answer' ('own brain gave no lesson. '+$script:chatErr);Start-Sleep 10;continue}
  $r=Chat $c.review ("Search results:`n$src`n`nLessons:`n$t") $c.model
  if($r -match '^\s*NONE'){ Score -2 "lesson failed fact-check: $topic" ''; Weak $topic 1; Stage 'failed-check' $topic; Start-Sleep 5; continue }; if($r.Length -gt 20){$t=$r}
  $line=@{at=(Get-Date).ToUniversalTime().ToString('o');topic=$topic;text=$t.Substring(0,[Math]::Min(700,$t.Length))}|ConvertTo-Json -Compress
  Add-Content -Path $out -Value $line -Encoding UTF8; Stage 'saved' $topic
  Add-Content -Path (Join-Path $dir 'topics-good.txt') -Value $topic -Encoding UTF8
  Unweak $topic; $sp=((Get-Date)-$t0).TotalSeconds; [void](DaySecs $sp); Start-Sleep ([int][math]::Min(120,$sp*0.3))
  Start-Sleep 1
 }catch{Stage 'error' $_.Exception.Message;Start-Sleep 15}
}
