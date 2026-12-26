# JARVIS brain trainer: talks to HIS OWN free Kaggle account and to the brain program on this laptop. Started by the Solo server.
# What it can do: check for his Kaggle key, start a training notebook (private), see how it is going, download the result,
# install a trained brain next to the current one, and remove a trained brain that lost its exam. Nothing here spends money.
param([string]$op='key',[string]$name='',[string]$base='qwen3:4b-instruct',[string]$api='https://api.kaggle.com/v1')
$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'
$U8=New-Object System.Text.UTF8Encoding($false)
$root=Join-Path (Join-Path $env:USERPROFILE 'Documents') 'Jarvis'; $app=Join-Path $root 'solo'; $md=Join-Path (Join-Path $root 'solo-db') 'mind'
New-Item -ItemType Directory -Force -Path $md | Out-Null
try{ [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072 }catch{}
function Out2($o){ $o.op=$op; $o.at=(Get-Date).ToUniversalTime().ToString('o'); $f=Join-Path $md ('op-'+$op+'.json'); $t=$f+'.tmp'; [IO.File]::WriteAllText($t,($o | ConvertTo-Json -Depth 6 -Compress),$U8); Move-Item -LiteralPath $t -Destination $f -Force }
function RText($f){ return ([IO.File]::ReadAllText($f)).TrimStart([char]0xFEFF) }
# his key: kaggle.json (username + key) or access_token, from the .kaggle folder or straight from Downloads. It stays on this laptop.
# the key is locked to his Windows sign-in: the file is useless on another computer or account
function LockKey($t,$f){ $s=ConvertTo-SecureString $t -AsPlainText -Force; [IO.File]::WriteAllText($f,(ConvertFrom-SecureString $s),$U8) }
function OpenKey($f){ $s=ConvertTo-SecureString ([IO.File]::ReadAllText($f)).Trim(); return (New-Object Management.Automation.PSCredential('k',$s)).GetNetworkCredential().Password }
function Key{
 $ks=Join-Path $md 'kaggle.sec'
 if(Test-Path $ks){ $p=@(); try{ $p=(OpenKey $ks) -split "`n",2 }catch{}   # a lock from another computer can not be opened, so fall through to a fresh key
  if($p.Count -eq 2){ return @{user=$p[0];auth='Basic '+[Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($p[0]+':'+$p[1]))} } }
 $kd=Join-Path $env:USERPROFILE '.kaggle'; $kj=Join-Path $kd 'kaggle.json'; $kt=Join-Path $kd 'access_token'
 if(-not (Test-Path $kj)){ foreach($d in @((Join-Path $env:USERPROFILE 'Downloads'),(Join-Path $env:USERPROFILE 'OneDrive\Downloads'),(Join-Path $env:USERPROFILE 'Desktop'))){
   if(Test-Path $d){ $f=Get-ChildItem $d -Filter 'kaggle*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if($f){ $j=$null; try{ $j=RText $f.FullName | ConvertFrom-Json }catch{}; if($j -and $j.username -and $j.key){ New-Item -ItemType Directory -Force -Path $kd | Out-Null; Copy-Item $f.FullName $kj -Force; break } } } } }
 if(Test-Path $kj){ $j=RText $kj | ConvertFrom-Json; if($j.username -and $j.key){ LockKey ([string]$j.username+"`n"+[string]$j.key) $ks; $b=[Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes([string]$j.username+':'+[string]$j.key)); return @{user=[string]$j.username;auth='Basic '+$b} } }
 if(Test-Path $kt){ $t=(RText $kt).Trim(); $u=''; $uf=Join-Path $kd 'username'; if(Test-Path $uf){ $u=(RText $uf).Trim() }; if($t -and $u){ return @{user=$u;auth='Bearer '+$t} } }
 return $null }
# Windows PowerShell keeps the site's own words in the response, not in the error, so both places are read
function Why($e){ $m=[string]$e.Exception.Message; $d=''; if($e.ErrorDetails){ $d=[string]$e.ErrorDetails.Message }
 if(-not $d){ try{ $st=$e.Exception.Response.GetResponseStream(); if($st.CanSeek){ $st.Position=0 }; $d=(New-Object IO.StreamReader($st)).ReadToEnd() }catch{} }
 $m=($m+' '+$d).Trim(); return $m.Substring(0,[Math]::Min(400,$m.Length)) }
function Call($svc,$rq,$body){ $k=Key; if(-not $k){ throw 'no Kaggle key on this laptop yet' }
 $j=$U8.GetBytes(($body | ConvertTo-Json -Depth 6 -Compress))
 try{ return Invoke-RestMethod -Uri ($api+'/'+$svc+'/'+$rq) -Method Post -Headers @{Authorization=$k.auth} -ContentType 'application/json' -Body $j -TimeoutSec 180 }
 catch{ throw (Why $_) } }
function BrainExe{ if($env:LOCALAPPDATA){ $o=Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'; if(Test-Path $o){ return $o } }; $c=Get-Command ollama -CommandType Application -ErrorAction SilentlyContinue; if($c){ return @($c)[0].Source }; throw 'the brain program (Ollama) is not on this laptop' }
$svc='kernels.KernelsApiService'; $slug='jarvis-train'
try{
 switch($op){
  'key'    { $k=Key; Out2 @{ok=$true;have=[bool]$k;user=$(if($k){$k.user}else{''})} }
  # start training: the notebook with his private lesson pack inside, in his own private Kaggle space
  'push'   { $k=Key; if(-not $k){ throw 'no Kaggle key on this laptop yet' }
             $nb=RText (Join-Path $app 'train.ipynb'); $pk=[IO.File]::ReadAllBytes((Join-Path $md 'pack.json'))
             $ms=New-Object IO.MemoryStream; $gz=New-Object IO.Compression.GZipStream($ms,[IO.Compression.CompressionMode]::Compress); $gz.Write($pk,0,$pk.Length); $gz.Close(); $b64=[Convert]::ToBase64String($ms.ToArray())
             if(-not $nb.Contains('@@PACK@@')){ throw 'the training notebook is missing its lesson slot' }
             $nb=$nb.Replace('@@PACK@@',$b64)
             $r=Call $svc 'SaveKernel' @{slug=($k.user+'/'+$slug);newTitle=$slug;text=$nb;language='python';kernelType='notebook';isPrivate=$true;enableGpu=$true;enableInternet=$true;machineShape='NvidiaTeslaT4';sessionTimeoutSeconds=32400}
             if($r.error){ throw ([string]$r.error) }
             Out2 @{ok=$true;url=[string]$r.url;ver=$r.versionNumber;size=$nb.Length} }
  'poll'   { $k=Key; if(-not $k){ throw 'no Kaggle key on this laptop yet' }; $r=Call $svc 'GetKernelSessionStatus' @{userName=$k.user;kernelSlug=$slug}
             Out2 @{ok=$true;status=([string]$r.status).ToUpper();why=[string]$r.failureMessage} }
  'fetch'  { $k=Key; if(-not $k){ throw 'no Kaggle key on this laptop yet' }; $nd=Join-Path $md 'new'; Remove-Item $nd -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force -Path $nd | Out-Null
             $tok=''; $got=@(); $log=''
             for($p=0;$p -lt 20;$p++){ $q=@{userName=$k.user;kernelSlug=$slug;pageSize=100}; if($tok){ $q.pageToken=$tok }; $r=Call $svc 'ListKernelSessionOutput' $q
              if($r.log){ $log=[string]$r.log }
              foreach($f in @($r.files)){ $n=[IO.Path]::GetFileName([string]$f.fileName); if($n -match '^(result\.json|model\.gguf|samples\.json)$' -and [string]$f.url -match '^https?://'){
                $w=New-Object Net.WebClient; try{ $w.DownloadFile([string]$f.url,(Join-Path $nd $n)) }finally{ $w.Dispose() }; $got+=$n } }
              $tok=[string]$r.nextPageToken; if(-not $tok){ break } }
             if($log){ [IO.File]::WriteAllText((Join-Path $nd 'log.txt'),$log.Substring([Math]::Max(0,$log.Length-20000)),$U8) }
             if($got -notcontains 'result.json'){ throw 'the training finished without a result file' }
             $mg=Join-Path $nd 'model.gguf'; if(-not (Test-Path $mg)){ throw 'the training finished without a brain file' }
             $rj=RText (Join-Path $nd 'result.json') | ConvertFrom-Json; $hs=(Get-FileHash $mg -Algorithm SHA256).Hash; if([string]$rj.sha -ne $hs){ Remove-Item $mg -Force; throw 'the new brain did not download right' }
             Out2 @{ok=$true;files=$got} }
  # install: the trained brain gets its own name next to the base brain. The current brain is not touched.
  'create' { if($name -notmatch '^jarvis-v\d{1,4}$'){ throw 'bad brain name' }; if($base -notmatch '^[\w.:/-]{3,80}$'){ throw 'bad base name' }
             $nd=Join-Path $md 'new'; $vd=Join-Path $md $name; New-Item -ItemType Directory -Force -Path $vd | Out-Null; foreach($f in 'model.gguf','result.json'){ if(Test-Path (Join-Path $nd $f)){ Move-Item (Join-Path $nd $f) (Join-Path $vd $f) -Force } }
             $ad=Join-Path $vd 'model.gguf'; if(-not (Test-Path $ad)){ throw 'no trained brain to install' }
             # same chat format and settings as the base brain, only the brain file changes
             $o=BrainExe; $ErrorActionPreference='Continue'; $bm=(& $o show $base --modelfile 2>$null | Out-String); $ErrorActionPreference='Stop'; if($bm -notmatch '(?m)^FROM '){ throw 'the base brain is not on this laptop' }
             $bm=[regex]::Replace($bm,'(?m)^#.*\r?\n',''); $bm=[regex]::Replace($bm,'(?m)^FROM [^\r\n]*',('FROM "'+($ad -replace '\\','/')+'"').Replace('$','$$'))
             $mf=Join-Path $vd 'Modelfile'; [IO.File]::WriteAllText($mf,$bm,$U8)
             $ErrorActionPreference='Continue'; $t=(& $o create $name -f $mf 2>&1 | Out-String); $ok=($LASTEXITCODE -eq 0); $ErrorActionPreference='Stop'; Remove-Item $ad -Force -ErrorAction SilentlyContinue   # Ollama keeps its own copy
             if(-not $ok){ $t=($t -replace '[^\x20-\x7E]',' ' -replace '\s+',' ').Trim(); throw ('install failed: '+$t.Substring([Math]::Max(0,$t.Length-300))) }
             Out2 @{ok=$true;name=$name} }
  'rm'     { if($name -notmatch '^(jarvis-v\d{1,4}|qwen3(\.\d)?:[\w.-]+|gemma\d:[\w.-]+|granite[\d.]*:[\w.-]+)$' -or $name -eq 'qwen3:4b-instruct'){ throw 'that brain stays' }
             $o=BrainExe; $ErrorActionPreference='Continue'; [void](& $o rm $name 2>&1); $ErrorActionPreference='Stop'; if($name -like 'jarvis-v*'){ Remove-Item (Join-Path (Join-Path $md $name) 'model.gguf') -Force -ErrorAction SilentlyContinue }; Out2 @{ok=$true;name=$name} }
  default  { throw 'unknown job' } }
}catch{ Out2 @{ok=$false;error=[string]$_.Exception.Message} }
