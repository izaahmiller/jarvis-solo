# JARVIS store helper: talks to HIS OWN Gumroad store with the key he saved on this laptop. Started by the Jarvis server, one job at a time.
# check = does the key work; list = put one finished product in the store; price = change a price; sales = read what sold. It can not buy, pay, refund or message anyone.
param([string]$op='check',[string]$name='',[string]$api='https://api.gumroad.com/v2')
$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'
$U8=New-Object System.Text.UTF8Encoding($false)
$root=Join-Path (Join-Path $env:USERPROFILE 'Documents') 'Jarvis'; $sd=Join-Path (Join-Path $root 'solo-db') 'store'; New-Item -ItemType Directory -Force -Path $sd | Out-Null
try{ [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072 }catch{}
function Out2($o){ $o.op=$op; $o.at=(Get-Date).ToUniversalTime().ToString('o'); $f=Join-Path $sd ('op-'+$op+'.json'); $t=$f+'.tmp'; [IO.File]::WriteAllText($t,($o | ConvertTo-Json -Depth 6 -Compress),$U8); Move-Item -LiteralPath $t -Destination $f -Force }
$kf=Join-Path $sd 'key.txt'; $ks=Join-Path $sd 'key.sec'
# the key is locked to his Windows sign-in: the file is useless on another computer or account
function LockKey($t,$f){ $s=ConvertTo-SecureString $t -AsPlainText -Force; [IO.File]::WriteAllText($f,(ConvertFrom-SecureString $s),$U8) }
function OpenKey($f){ $s=ConvertTo-SecureString ([IO.File]::ReadAllText($f)).Trim(); return (New-Object Management.Automation.PSCredential('k',$s)).GetNetworkCredential().Password }
# an empty key.txt means: forget the key
function StoreKey{ if(Test-Path $kf){ $t=([IO.File]::ReadAllText($kf)).Trim(); if($t){ LockKey $t $ks; if((OpenKey $ks) -ne $t){ throw 'the key could not be locked' } }else{ Remove-Item -LiteralPath $ks -Force -ErrorAction SilentlyContinue }; Remove-Item -LiteralPath $kf -Force }; if(-not (Test-Path $ks)){ throw 'no store key yet' }; try{ return (OpenKey $ks) }catch{ throw 'this store key was locked on another computer. Say "connect my store" again' } }
# Windows PowerShell keeps the site's own words in the response, not in the error, so both places are read
function Why($e){ $m=[string]$e.Exception.Message; $d=''; if($e.ErrorDetails){ $d=[string]$e.ErrorDetails.Message }
 if(-not $d){ try{ $st=$e.Exception.Response.GetResponseStream(); if($st.CanSeek){ $st.Position=0 }; $d=(New-Object IO.StreamReader($st)).ReadToEnd() }catch{} }
 $m=($m+' '+$d).Trim(); return $m.Substring(0,[Math]::Min(400,$m.Length)) }
function Call($m,$p,$body){ $k=StoreKey; $a=@{Uri=($api+$p);Method=$m;Headers=@{Authorization=('Bearer '+$k)};TimeoutSec=90}
 if($body){ $a.ContentType='application/json; charset=utf-8'; $a.Body=$U8.GetBytes(($body | ConvertTo-Json -Depth 6 -Compress)) }
 try{ $r=Invoke-RestMethod @a }catch{ throw (Why $_) }
 if($r.success -eq $false){ throw ('the store said: '+[string]$r.message) }; return $r }
try{
 if(-not (Test-Path $kf) -and -not (Test-Path $ks)){ throw 'no store key yet' }
 switch($op){
  'check' { $r=Call 'Get' '/products' $null; Out2 @{ok=$true;products=@($r.products).Count} }
  'list'  { if($name -notmatch '^p\d{1,5}$'){ throw 'bad product' }
            $j=[IO.File]::ReadAllText((Join-Path $sd ($name+'.json')),$U8) | ConvertFrom-Json; $bytes=[IO.File]::ReadAllBytes((Join-Path $sd ($name+'.html')))
            $pre=Call 'Post' '/files/presign' @{filename=[string]$j.file;file_size=$bytes.Length}
            $done=@(); foreach($pt in @($pre.parts)){ $w=Invoke-WebRequest -Uri ([string]$pt.presigned_url) -Method Put -Body $bytes -ContentType 'application/octet-stream' -UseBasicParsing -TimeoutSec 180; $done+=@{part_number=[int]$pt.part_number;etag=[string](@($w.Headers['ETag'])[0])} }
            $fin=Call 'Post' '/files/complete' @{upload_id=[string]$pre.upload_id;key=[string]$pre.key;parts=@($done)}
            $url=[string]$fin.file_url; if(-not $url){ $url=[string]$pre.file_url }
            $cents=[int]([math]::Round([double]$j.price*100))
            # goes up as a draft first; the price is read back before anyone can buy it
            $r=Call 'Post' '/products' @{name=[string]$j.name;description=[string]$j.text;price=$cents;price_currency_type='usd';native_type='digital';tags=@($j.tags);files=@(@{url=$url});draft=$true}
            $id=[string]$r.product.id; if(-not $id){ throw 'the store did not return a product' }
            if([int]$r.product.price -ne $cents){ throw ('the store saved the wrong price, so it stays a draft (id '+$id+')') }
            $e=Call 'Put' ('/products/'+[Uri]::EscapeDataString($id)+'/enable') $null
            Out2 @{ok=$true;name=$name;id=$id;url=[string]$r.product.short_url;live=[bool]$e.product.published} }
  'price' { $j=[IO.File]::ReadAllText((Join-Path $sd ($name+'.json')),$U8) | ConvertFrom-Json; [void](Call 'Put' ('/products/'+[Uri]::EscapeDataString([string]$j.id)) @{price=[int]([math]::Round([double]$j.price*100))}); Out2 @{ok=$true;name=$name} }
  'sales' { $o=@(); $pk=''; $after=(Get-Date).AddDays(-62).ToString('yyyy-MM-dd'); for($i=0;$i -lt 60;$i++){ $q='/sales?after='+$after; if($pk){ $q+='&page_key='+[Uri]::EscapeDataString($pk) }; $r=Call 'Get' $q $null
              # only what the money count needs; buyer names and emails are never saved
              foreach($s in @($r.sales)){ $o+=@{id=[string]$s.id;at=[string]$s.created_at;pid=[string]$s.product_id;cents=[int]$s.price;fee=[int]$s.gumroad_fee;back=[bool]($s.refunded -or $s.chargedback)} }
              $pk=[string]$r.next_page_key; if(-not $pk){ break } }
            Out2 @{ok=$true;sales=@($o)} }
  default { throw 'unknown job' } }
}catch{ Out2 @{ok=$false;error=[string]$_.Exception.Message} }
