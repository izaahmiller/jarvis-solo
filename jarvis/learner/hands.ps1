# Jarvis screen hands v3: see, click (left/right/double/hover, by name, [number], visible text or x,y), drag, scroll,
# type, edit text (replace, select, clear, copy/cut/paste, undo), pick from dropdowns, tick boxes, any keyboard shortcut,
# and read text the old way can't see (Windows' built-in OCR). Uses Windows UI Automation (the system screen readers use).
# Hard limits: never types passwords, card, bank or social security numbers; anything that pays, buys, sends,
# transfers, deletes, posts or signs out needs his on-screen yes first (the page passes ok=1 only after he approves).
param([string]$op='read',[string]$a64='')
$HV=4
$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'
function Done($o){ [Console]::OutputEncoding=[Text.Encoding]::UTF8; [Console]::Out.Write(($o | ConvertTo-Json -Depth 6 -Compress)); exit 0 }
trap { Done @{error=('screen hands: '+$_.Exception.Message)} }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Windows.Forms,System.Drawing,WindowsBase
$JSRC=@"
using System; using System.Text; using System.Runtime.InteropServices;
public class JWin4 {
 [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L; public int T; public int R; public int B; }
 [DllImport("user32.dll")] public static extern IntPtr GetTopWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
 [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
 [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
 [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
 public static string Title(IntPtr h){ var s=new StringBuilder(512); GetWindowText(h,s,512); return s.ToString(); }
 public static void Key(int vk, bool up, bool ext){ keybd_event((byte)vk,(byte)MapVirtualKey((uint)vk,0),(up?2u:0u)|(ext?1u:0u),UIntPtr.Zero); }
 // loads Windows' support for older programs (classic Notepad, many office and insurance tools). Has to be called from compiled code.
 [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
 public static void OldApps(){ System.Windows.Automation.ClientSettings.RegisterClientSideProviders(new System.Windows.Automation.ClientSideProviderDescription[0]); }
 public static void Btn(uint f){ mouse_event(f,0,0,0,UIntPtr.Zero); }
 public static void Wheel(int d, bool horiz){ mouse_event(horiz?0x01000u:0x0800u,0,0,unchecked((uint)d),UIntPtr.Zero); }
}
"@
$REFS=@([System.Windows.Automation.AutomationElement].Assembly.Location,[System.Windows.Automation.ControlType].Assembly.Location)
$jdll=Join-Path $PSScriptRoot ("jwin-"+$HV+".dll")
if(-not ('JWin4' -as [type])){ if(Test-Path $jdll){ try{ Add-Type -Path $jdll }catch{ Add-Type -TypeDefinition $JSRC -ReferencedAssemblies $REFS } } else { try{ Add-Type -TypeDefinition $JSRC -ReferencedAssemblies $REFS -OutputAssembly $jdll -OutputType Library; Add-Type -Path $jdll }catch{ Add-Type -TypeDefinition $JSRC -ReferencedAssemblies $REFS } } }
$W32=[JWin4]; try{ [void]$W32::SetProcessDPIAware() }catch{}; try{ $W32::OldApps() }catch{}
$arg=@{}; if($a64){ $arg=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($a64)) | ConvertFrom-Json }
$A=[System.Windows.Automation.AutomationElement]; $CT=[System.Windows.Automation.ControlType]
$RISKY='(?i)\b(submit|apply|pay|pay now|buy|purchase|place (your )?order|checkout|check out|complete (order|purchase)|submit (order|payment)|confirm (order|payment|purchase|transfer)|send( money| payment)?|transfer|wire|withdraw|deposit|donate|subscribe|upgrade|start (free )?trial|delete|remove|erase|trash|unsubscribe|cancel (my )?(account|subscription|policy)|sign out|log ?out|post|publish|share|tweet|reply all|accept|agree)\b'
$SECRET='(?i)(pass(word|code|phrase)?|\bpin\b|one.?time|otp|verification code|2fa|ssn|social security|card number|credit card|debit card|\bcvv\b|\bcvc\b|security code|expir|routing|account (number|no)|bank)'
$PAYWIN='(?i)checkout|payment|billing|transfer'
function NoCard($t){ if(([string]$t) -replace '[\s-]','' -match '\d{12,19}'){ throw 'that looks like a card or account number; he types those himself' } }

# The window he's working in: the top visible window that isn't Jarvis/Claude itself (or the one he named).
function Target{ $want=[string]$arg.window; $h=$W32::GetTopWindow([IntPtr]::Zero); $n=0
 while($h -ne [IntPtr]::Zero -and $n -lt 600){ $n++
  if($W32::IsWindowVisible($h) -and -not $W32::IsIconic($h)){ $t=$W32::Title($h)
   if($t -and $t -notmatch '^(Program Manager|Windows Input Experience|Task Switching|Start|Search)$' -and $t -notmatch '(?i)\b(jarvis|claude)\b'){
    $p=0; [void]$W32::GetWindowThreadProcessId($h,[ref]$p); $pn=''; try{$pn=(Get-Process -Id $p).ProcessName}catch{}
    if($pn -notmatch '^(TextInputHost|ShellExperienceHost|SearchHost|StartMenuExperienceHost|LockApp)$'){
     if(-not $want -or $t -like ('*'+$want+'*') -or $pn -like ('*'+$want+'*')){ return @{h=$h;title=$t;app=$pn;pid=$p} } } } }
  $h=$W32::GetWindow($h,2) }
 if($want){ # a minimized window he named: bring it back
  foreach($pr in (Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and ($_.MainWindowTitle -like ('*'+$want+'*') -or $_.ProcessName -like ('*'+$want+'*')) })){
   if($pr.MainWindowTitle -notmatch '(?i)\b(jarvis|claude)\b'){ [void]$W32::ShowWindow($pr.MainWindowHandle,9); return @{h=$pr.MainWindowHandle;title=$pr.MainWindowTitle;app=$pr.ProcessName;pid=$pr.Id} } } }
 throw ($(if($want){"no open window matches '$want'"}else{'no app window is open besides Jarvis'})) }
# brings a window to the front. Already in front: touch nothing. Otherwise Windows only allows it while Alt is held; the blank key (0xE8)
# in the middle keeps Alt from opening the program's menu, which would swallow the next letters or shortcut.
function Front($w){ if($W32::IsIconic($w.h)){ [void]$W32::ShowWindow($w.h,9) }; if($W32::GetForegroundWindow() -eq $w.h){ Start-Sleep -Milliseconds 80; return }
 $W32::Key(0x12,$false,$false); [void]$W32::SetForegroundWindow($w.h); $W32::Key(0xE8,$false,$false); $W32::Key(0xE8,$true,$false); $W32::Key(0x12,$true,$false); Start-Sleep -Milliseconds 300 }
# never type until his window really has the keyboard; throws instead of typing into the wrong place
function Ready($w){ try{ [void](Get-Process -Id $w.pid).WaitForInputIdle(3000) }catch{}
 for($i=0;$i -lt 10;$i++){ if($W32::GetForegroundWindow() -eq $w.h){ return }; Front $w; Start-Sleep -Milliseconds 150 }
 throw ("I couldn't bring "+$w.title+" to the front, so I typed nothing") }
function TypeOut($w,$txt){ Ready $w; $t=[string]$txt; $i=0
 while($i -lt $t.Length){ if($W32::GetForegroundWindow() -ne $w.h){ throw ("another window popped up, so I stopped typing after "+$i+" of "+$t.Length+" letters") }
  $n=[Math]::Min(40,$t.Length-$i); if($i+$n -lt $t.Length -and ([char]::IsHighSurrogate($t[$i+$n-1]) -or $t[$i+$n-1] -eq "`r")){ $n++ }; Keys (Esc $t.Substring($i,$n)); $i+=$n } }
function Tops{ $h=$W32::GetTopWindow([IntPtr]::Zero); $n=0; while($h -ne [IntPtr]::Zero -and $n -lt 600){ $n++
  if($W32::IsWindowVisible($h)){ $t=$W32::Title($h); if($t -and $t -notmatch '^(Program Manager|Windows Input Experience|Task Switching|Start|Search)$' -and $t -notmatch '(?i)\b(jarvis|claude)\b'){ $p=0; [void]$W32::GetWindowThreadProcessId($h,[ref]$p); @{h=$h;title=$t;pid=$p} } }
  $h=$W32::GetWindow($h,2) } }
function WinRect($w){ $r=New-Object 'JWin4+RECT'; [void]$W32::GetWindowRect($w.h,[ref]$r); return $r }

$KINDS=@($CT::Button,$CT::Hyperlink,$CT::Edit,$CT::ComboBox,$CT::CheckBox,$CT::RadioButton,$CT::MenuItem,$CT::TabItem,$CT::ListItem,$CT::Text,$CT::Document,$CT::SplitButton,$CT::TreeItem,$CT::DataItem,$CT::Image,$CT::Slider)
function Items($w){ $root=$A::FromHandle($w.h)
 $or=New-Object System.Windows.Automation.OrCondition -ArgumentList (,[System.Windows.Automation.Condition[]]@($KINDS | ForEach-Object { New-Object System.Windows.Automation.PropertyCondition($A::ControlTypeProperty,$_) }))
 $on=New-Object System.Windows.Automation.PropertyCondition($A::IsOffscreenProperty,$false)
 $all=$root.FindAll([System.Windows.Automation.TreeScope]::Descendants,(New-Object System.Windows.Automation.AndCondition($or,$on)))
 $out=New-Object System.Collections.ArrayList; $k=0
 foreach($e in $all){ if($k -ge 700){break}; $k++
  try{ $c=$e.Current; $nm=([string]$c.Name).Trim(); $ty=$c.ControlType.ProgrammaticName -replace '^ControlType\.',''
   $val=''; if($ty -in 'Edit','ComboBox','Document'){ try{ if(-not $c.IsPassword){ $vp=$e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern); $val=[string]$vp.Current.Value } }catch{} }
   if(-not $nm -and -not ($ty -in 'Edit','Document')){ continue }
   $r=$c.BoundingRectangle; $cx=-1; $cy=-1; if(-not $r.IsEmpty){ $cx=[int]($r.X+$r.Width/2); $cy=[int]($r.Y+$r.Height/2) }
   [void]$out.Add([pscustomobject]@{e=$e;type=$ty;name=$nm;val=$val;pw=[bool]$c.IsPassword;on=[bool]$c.IsEnabled;x=$cx;y=$cy}) }catch{} }
 return ,$out }
function Match($list,$name){ $n=$name.Trim().ToLower(); if(-not $n){ return $null }
 foreach($m in @({param($x)$x.name.ToLower() -eq $n},{param($x)$x.name.ToLower().StartsWith($n)},{param($x)$x.name.ToLower().Contains($n)},{param($x)$n.Contains($x.name.ToLower()) -and $x.name.Length -ge 3})){ $hit=@($list | Where-Object { & $m $_ }); if($hit.Count){ return $hit[0] } }
 return $null }
function Find($items,$name,$num,$kinds){ $c=@($items | Where-Object { $_.type -ne 'Text' -and $_.type -ne 'Document' -and $_.on }); if($kinds){ $c=@($c | Where-Object { $_.type -in $kinds }) }
 if($num -and [int]$num -ge 1){ $i=@($items)[[int]$num-1]; if($i -and (-not $name -or $i.name -like ('*'+$name+'*'))){ return $i } }
 if(-not $name){ return $null }
 $hit=Match $c $name; if($hit){ return $hit }
 if(-not $kinds){ return (Match @($items | Where-Object { $_.type -eq 'Text' -and $_.x -ge 0 }) $name) }
 return $null }

# ---------- OCR: Windows' built-in text reader, for apps and pictures UI Automation can't see ----------
$script:ocrCache=$null
function Ocr($w){ if($script:ocrCache){ return $script:ocrCache }
 $r=WinRect $w; $vs=[System.Windows.Forms.SystemInformation]::VirtualScreen
 $L=[Math]::Max($r.L,$vs.Left); $T=[Math]::Max($r.T,$vs.Top); $Rr=[Math]::Min($r.R,$vs.Right); $B=[Math]::Min($r.B,$vs.Bottom)
 $wd=$Rr-$L; $ht=$B-$T; if($wd -lt 20 -or $ht -lt 20){ throw 'that window is not on the screen' }
 $bmp=New-Object System.Drawing.Bitmap($wd,$ht); $g=[System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($L,$T,0,0,$bmp.Size); $g.Dispose()
 $sc=[Math]::Min(1.0,2500.0/[Math]::Max($wd,$ht)); if($sc -lt 1){ $b2=New-Object System.Drawing.Bitmap($bmp,[int]($wd*$sc),[int]($ht*$sc)); $bmp.Dispose(); $bmp=$b2 }
 $png=Join-Path $env:TEMP ('jarvis-ocr-'+$PID+'.png'); $bmp.Save($png,[System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
 try{
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  $at=@([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
  $aw={ param($op,[Type]$t) $task=$at.MakeGenericMethod($t).Invoke($null,@($op)); [void]$task.Wait(-1); $task.Result }
  $null=[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]
  $null=[Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]
  $null=[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics,ContentType=WindowsRuntime]
  $file=& $aw ([Windows.Storage.StorageFile]::GetFileFromPathAsync($png)) ([Windows.Storage.StorageFile])
  $st=& $aw ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
  $dec=& $aw ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($st)) ([Windows.Graphics.Imaging.BitmapDecoder])
  $sb=& $aw ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
  $eng=[Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages(); if(-not $eng){ throw 'no OCR language is installed in Windows' }
  $res=& $aw ($eng.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult]); try{ $st.Dispose() }catch{}
 } finally { Remove-Item $png -Force -ErrorAction SilentlyContinue }
 $lines=New-Object System.Collections.ArrayList
 foreach($ln in $res.Lines){ $ws=New-Object System.Collections.ArrayList
  foreach($wd2 in $ln.Words){ $b=$wd2.BoundingRect; [void]$ws.Add([pscustomobject]@{t=[string]$wd2.Text;x1=$L+$b.X/$sc;y1=$T+$b.Y/$sc;x2=$L+($b.X+$b.Width)/$sc;y2=$T+($b.Y+$b.Height)/$sc}) }
  if($ws.Count){ [void]$lines.Add([pscustomobject]@{text=[string]$ln.Text;words=$ws;x=[int](($ws[0].x1+$ws[$ws.Count-1].x2)/2);y=[int](($ws[0].y1+$ws[0].y2)/2)}) } }
 $script:ocrCache=$lines; return $lines }
function Norm($s){ return (([string]$s).ToLower() -replace '[^\w@.$%-]','') }
function OcrFind($w,$name){ $want=@(([string]$name).Trim() -split '\s+' | ForEach-Object { Norm $_ } | Where-Object { $_ }); if(-not $want.Count){ return $null }
 $lines=Ocr $w; $best=$null
 foreach($ln in $lines){ $ws=$ln.words
  for($i=0;$i -le $ws.Count-$want.Count;$i++){ $ok=$true
   for($j=0;$j -lt $want.Count;$j++){ $t=Norm $ws[$i+$j].t; if(-not ($t -eq $want[$j] -or ($j -eq $want.Count-1 -and $t.StartsWith($want[$j])) -or ($want.Count -eq 1 -and $want[0].Length -ge 4 -and $t.Contains($want[0])))){ $ok=$false; break } }
   if($ok){ $a=$ws[$i]; $z=$ws[$i+$want.Count-1]; return [pscustomobject]@{name=($ws[$i..($i+$want.Count-1)] | ForEach-Object { $_.t }) -join ' ';x=[int](($a.x1+$z.x2)/2);y=[int](($a.y1+$z.y2)/2);ocr=1} } } }
 return $null }

# ---------- mouse ----------
function NameAt($x,$y){ try{ $e=$A::FromPoint((New-Object System.Windows.Point($x,$y))); return ([string]$e.Current.Name).Trim() }catch{ return '' } }
function Mouse($x,$y,$btn){ [void]$W32::SetCursorPos([int]$x,[int]$y); Start-Sleep -Milliseconds 70
 switch($btn){ 'right'{ $W32::Btn(8); $W32::Btn(16) } 'middle'{ $W32::Btn(0x20); $W32::Btn(0x40) } 'double'{ $W32::Btn(2); $W32::Btn(4); Start-Sleep -Milliseconds 70; $W32::Btn(2); $W32::Btn(4) } 'hover'{ Start-Sleep -Milliseconds 400 } default{ $W32::Btn(2); $W32::Btn(4) } } }
# A spot on screen from: "x,y" | [number] / number | a name or any visible text (UI Automation first, then OCR)
function Spot($w,$items,$spec,$num){ $s=([string]$spec).Trim()
 if($s -match '^\(?\s*(-?\d+)\s*[, ]\s*(-?\d+)\s*\)?$'){ $x=[int]$matches[1]; $y=[int]$matches[2]; return [pscustomobject]@{x=$x;y=$y;name=(NameAt $x $y);type='spot';e=$null} }
 if($s -match '^\[?(\d+)\]?$'){ $num=[int]$matches[1]; $s='' }
 $it=Find $items $s $num $null
 if($it -and $it.x -ge 0){ return $it }
 if($s){ $o=OcrFind $w $s; if($o){ return [pscustomobject]@{x=$o.x;y=$o.y;name=$o.name;type='text (OCR)';e=$null} } }
 throw ("I can't see '"+$(if($s){$s}else{"[$num]"})+"' in "+$w.title+'. Read the screen again (with ocr=true if it is a picture or an unusual app) and use a name, [number] or x,y from it.') }

# ---------- keyboard: any shortcut, pressed for real ----------
$VK=@{ctrl=0x11;control=0x11;shift=0x10;alt=0x12;win=0x5B;windows=0x5B;enter=0x0D;return=0x0D;tab=0x09;esc=0x1B;escape=0x1B;space=0x20;spacebar=0x20;backspace=0x08;delete=0x2E;del=0x2E;insert=0x2D;ins=0x2D;home=0x24;end=0x23;pageup=0x21;pgup=0x21;pagedown=0x22;pgdn=0x22;up=0x26;down=0x28;left=0x25;right=0x27;plus=0xBB;equals=0xBB;minus=0xBD;dash=0xBD;comma=0xBC;period=0xBE;dot=0xBE;slash=0xBF;semicolon=0xBA;quote=0xDE;backslash=0xDC;bracketleft=0xDB;bracketright=0xDD;backtick=0xC0;menu=0x5D;apps=0x5D;printscreen=0x2C;prtsc=0x2C;capslock=0x14;numlock=0x90;pause=0x13}
$EXT=@(0x2E,0x2D,0x24,0x23,0x21,0x22,0x26,0x28,0x25,0x27,0x5B,0x5D)
function ParseKeys($k){ $k=([string]$k).ToLower().Trim() -replace 'control','ctrl' -replace '(page|caps|num|print|scroll|space)\s+(up|down|lock|screen|bar)','$1$2' -replace 'windows key|win key|start key','win' -replace '\s*\+\s*','+' -replace '\s+','+' -replace '\+\+$','+plus' -replace '^\+$','plus'
 $vks=New-Object System.Collections.ArrayList
 foreach($p in ($k -split '\+' | Where-Object { $_ })){
  if($VK.ContainsKey($p)){ [void]$vks.Add([int]$VK[$p]) }
  elseif($p -match '^f([1-9]|1[0-9]|2[0-4])$'){ [void]$vks.Add(0x6F+[int]$matches[1]) }
  elseif($p -match '^[a-z0-9]$'){ [void]$vks.Add([int][char]$p.ToUpper()) }
  else{ throw ("I don't know the key '"+$p+"'. Use names like ctrl, shift, alt, win, enter, tab, esc, delete, f2, a-z, 0-9, up, down, pageup, home, plus, minus.") } }
 if(-not $vks.Count){ throw 'which key?' }; return ,$vks }
function PressKeys($vks){ foreach($v in $vks){ $W32::Key($v,$false,($EXT -contains $v)); Start-Sleep -Milliseconds 25 }; Start-Sleep -Milliseconds 30
 for($i=$vks.Count-1;$i -ge 0;$i--){ $W32::Key($vks[$i],$true,($EXT -contains $vks[$i])); Start-Sleep -Milliseconds 15 } }
function Esc($t){ return ([regex]::Replace([string]$t,'[+^%~(){}\[\]]',{param($m) '{'+$m.Value+'}'})) -replace "`r?`n",'{ENTER}' }
function Keys($t){ [System.Windows.Forms.SendKeys]::SendWait($t) }

# ---------- boxes ----------
function Box($w,$items){ $x=$null
 if($arg.field -or $arg.number){ $x=Find $items ([string]$arg.field) $arg.number @('Edit','ComboBox','Document') }
 if(-not $x){ try{ $f=$A::FocusedElement; $fty=$f.Current.ControlType.ProgrammaticName -replace '^ControlType\.',''
   $fp=0; $fp=$f.Current.ProcessId; if($fty -in 'Edit','Document','ComboBox' -and $fp -eq $w.pid){ $x=[pscustomobject]@{e=$f;type=$fty;name=([string]$f.Current.Name).Trim();pw=[bool]$f.Current.IsPassword;on=$true;x=-1;y=-1} } }catch{} }
 if(-not $x){ $x=@($items | Where-Object { $_.type -eq 'Edit' -and $_.on -and -not $_.pw -and $_.e.Current.IsKeyboardFocusable })[0] }
 if(-not $x){ $x=@($items | Where-Object { $_.type -eq 'Document' -and $_.on })[0] }
 if(-not $x){ Front $w; Start-Sleep -Milliseconds 300; try{ $f=$A::FocusedElement; if($f.Current.ProcessId -eq $w.pid -and $W32::GetForegroundWindow() -eq $w.h){ $x=[pscustomobject]@{e=$f;type='Document';name=([string]$f.Current.Name).Trim();pw=[bool]$f.Current.IsPassword;on=$true;x=-1;y=-1} } }catch{} }   # some editors hide their text area: use whatever has the cursor
 if(-not $x){ throw ("I can't find a box to work in on "+$w.title) }
 return $x }
function NoSecret($x){ if($x.pw -or $x.name -match $SECRET){ throw ('"'+$x.name+'" is a password or private-number box. Jarvis never types those; please type it yourself.') } }
function Pat($e,$p){ try{ return $e.GetCurrentPattern($p) }catch{ return $null } }
function Val($x){ $vp=Pat $x.e ([System.Windows.Automation.ValuePattern]::Pattern); if($vp){ return [string]$vp.Current.Value }
 $tp=Pat $x.e ([System.Windows.Automation.TextPattern]::Pattern); if($tp){ return [string]$tp.DocumentRange.GetText(20000) }; return $null }
function SelectText($x,$find){ $tp=Pat $x.e ([System.Windows.Automation.TextPattern]::Pattern)
 if($tp){ $rg=$tp.DocumentRange.FindText($find,$false,$true); if($rg){ $rg.Select(); return $true } }
 return $false }

$w=$null; if($op -notin 'windows','handles','waitnew'){ $w=Target }
switch($op){
 'read' {
  if($arg.wait){ Start-Sleep -Milliseconds ([Math]::Min(8000,[int]$arg.wait*1000)) }
  $it=Items $w; $lines=New-Object System.Collections.ArrayList; $text=New-Object System.Text.StringBuilder; $i=0
  foreach($x in $it){ $i++
   if($x.type -eq 'Text'){ if($text.Length -lt 3500 -and $x.name.Length -gt 1){ [void]$text.Append($x.name+' | ') }; continue }
   if($lines.Count -ge 150){ continue }
   $s="[$i] "+$x.type.ToLower()+' "'+($x.name.Substring(0,[Math]::Min(80,$x.name.Length)))+'"'
   if($x.pw){ $s+=' (password box: he types this himself)' } elseif($x.type -in 'Edit','ComboBox'){ $s+=' = "'+($x.val.Substring(0,[Math]::Min(60,$x.val.Length)))+'"' }
   if(-not $x.on){ $s+=' (greyed out)' }; if($x.x -ge 0){ $s+=' @'+$x.x+','+$x.y }; [void]$lines.Add($s) }
  $o=@{ok=1;window=$w.title;app=$w.app;items=@($lines);text=$text.ToString().Trim(' |');count=$it.Count}
  if($arg.ocr -or $lines.Count -lt 6){ try{ $oc=Ocr $w; $o.ocr=@($oc | Select-Object -First 140 | ForEach-Object { $_.text+' @'+$_.x+','+$_.y }) }catch{ $o.ocrErr=$_.Exception.Message } }
  $r=WinRect $w; $o.rect=@($r.L,$r.T,$r.R,$r.B); Done $o }
 'ocr' { $oc=Ocr $w; $r=WinRect $w; Done @{ok=1;window=$w.title;app=$w.app;ocr=@($oc | Select-Object -First 200 | ForEach-Object { $_.text+' @'+$_.x+','+$_.y });rect=@($r.L,$r.T,$r.R,$r.B)} }
 'click' {
  $btn=([string]$arg.button).ToLower(); if($arg.double){ $btn='double' }; if($arg.right){ $btn='right' }; if(-not $btn){ $btn='left' }
  if($btn -notin 'left','right','double','middle','hover'){ throw 'button must be left, right, double, middle or hover' }
  $it=Items $w; $spec=[string]$arg.name; if(-not $spec -and $arg.text){ $spec=[string]$arg.text }; if($arg.x -ne $null -and $arg.y -ne $null -and -not $spec){ $spec=''+[int]$arg.x+','+[int]$arg.y }
  if(-not $spec -and -not $arg.number){ throw 'click what? give a name, visible text, [number] or x,y' }
  $x=Spot $w $it $spec $arg.number
  if(($x.name -match $RISKY -or $w.title -match $PAYWIN) -and $btn -ne 'hover' -and $btn -ne 'right' -and -not $arg.ok){ Done @{needsOk=1;what=$(if($x.name){$x.name}else{'the spot '+$x.x+','+$x.y});window=$w.title} }
  Front $w; $how=$btn
  if($btn -eq 'left' -and $x.e){ $how=''
   foreach($pp in @(@([System.Windows.Automation.InvokePattern]::Pattern,'invoke'),@([System.Windows.Automation.TogglePattern]::Pattern,'toggle'),@([System.Windows.Automation.SelectionItemPattern]::Pattern,'select'),@([System.Windows.Automation.ExpandCollapsePattern]::Pattern,'expand'))){
    $p=Pat $x.e $pp[0]; if($p){ try{ switch($pp[1]){ 'invoke'{$p.Invoke()} 'toggle'{$p.Toggle()} 'select'{$p.Select()} 'expand'{$p.Expand()} }; $how=$pp[1]; break }catch{} } }
   if(-not $how){ if($x.x -lt 0){ throw 'that item has no spot on screen to click' }; Mouse $x.x $x.y 'left'; $how='mouse' } }
  else{ if($x.x -lt 0){ throw 'that item has no spot on screen to click' }; Mouse $x.x $x.y $btn }
  Start-Sleep -Milliseconds 400; Done @{ok=1;clicked=$x.name;type=$x.type;how=$how;at=@($x.x,$x.y);window=$w.title} }
 'drag' {
  $it=Items $w; $a=Spot $w $it ([string]$arg.from) $arg.from_number; $b=Spot $w $it ([string]$arg.to) $arg.to_number
  if(($b.name -match '(?i)recycle|trash|\bbin\b|delete' -or $a.name -match $RISKY) -and -not $arg.ok){ Done @{needsOk=1;what=('drag "'+$a.name+'" onto "'+$b.name+'"');window=$w.title} }
  Front $w; [void]$W32::SetCursorPos($a.x,$a.y); Start-Sleep -Milliseconds 120; $W32::Btn(2); Start-Sleep -Milliseconds 150
  $n=18; for($k=1;$k -le $n;$k++){ [void]$W32::SetCursorPos([int]($a.x+($b.x-$a.x)*$k/$n),[int]($a.y+($b.y-$a.y)*$k/$n)); Start-Sleep -Milliseconds 22 }
  Start-Sleep -Milliseconds 200; $W32::Btn(4); Start-Sleep -Milliseconds 350
  Done @{ok=1;dragged=$a.name;onto=$b.name;from=@($a.x,$a.y);to=@($b.x,$b.y);window=$w.title} }
 'scroll' {
  $dir=([string]$arg.direction).ToLower(); if(-not $dir){ $dir='down' }; $n=[Math]::Max(1,[Math]::Min(40,[int]$(if($arg.amount){$arg.amount}else{5})))
  $r=WinRect $w; $px=[int](($r.L+$r.R)/2); $py=[int](($r.T+$r.B)/2)
  if($arg.at){ $it=Items $w; $s=Spot $w $it ([string]$arg.at) $null; $px=$s.x; $py=$s.y }
  Front $w; [void]$W32::SetCursorPos($px,$py); Start-Sleep -Milliseconds 80
  for($k=0;$k -lt $n;$k++){ switch($dir){ 'up'{$W32::Wheel(120,$false)} 'left'{$W32::Wheel(-120,$true)} 'right'{$W32::Wheel(120,$true)} default{$W32::Wheel(-120,$false)} }; Start-Sleep -Milliseconds 40 }
  Start-Sleep -Milliseconds 300; Done @{ok=1;scrolled=$dir;amount=$n;window=$w.title} }
 'type' {
  $txt=[string]$arg.text; if(-not $txt){ throw 'nothing to type' }; NoCard $txt
  $it=Items $w; $x=Box $w $it; NoSecret $x
  Ready $w; try{ $x.e.SetFocus() }catch{}
  $set=$false; $doc=($x.type -eq 'Document')
  if(-not $arg.append -and -not $doc){ $vp=Pat $x.e ([System.Windows.Automation.ValuePattern]::Pattern); if($vp){ try{ $vp.SetValue($txt); $set=$true }catch{} } }
  if(-not $set){ if(-not $arg.append -and -not $doc){ Keys '^a' }; TypeOut $w $txt }
  if($arg.enter){ if($w.title -match $PAYWIN -and -not $arg.ok){ Done @{needsOk=1;what='press Enter on '+$w.title;window=$w.title;typed=1} }; Start-Sleep -Milliseconds 150; Keys '{ENTER}' }
  Start-Sleep -Milliseconds 300; Done @{ok=1;typedInto=$x.name;how=$(if($set){'set'}elseif($doc -or $arg.append){'typed at the cursor'}else{'keys'});enter=[bool]$arg.enter;window=$w.title} }
 'edit' {
  $act=([string]$arg.action).ToLower() -replace '[\s-]','_'
  switch -regex ($act){
   '^(copy|cut|paste|undo|redo|select_all|delete|bold|italic|underline|save|find)$' {
    $k=@{copy='^c';cut='^x';paste='^v';undo='^z';redo='^y';select_all='^a';delete='{DEL}';bold='^b';italic='^i';underline='^u';save='^s';find='^f'}[$act]
    if($arg.field -or $arg.number){ $it=Items $w; $x=Box $w $it; if($act -eq 'paste'){ NoSecret $x }; Front $w; try{ $x.e.SetFocus() }catch{} } else { Front $w }
    if($act -eq 'paste'){ $pwf=$false; try{ $pwf=[bool]$A::FocusedElement.Current.IsPassword }catch{}; if($pwf){ throw 'that is a password box; he pastes passwords himself' } }
    if($act -eq 'delete' -and $w.app -match '^explorer$' -and -not $arg.ok){ Done @{needsOk=1;what='delete the selected files';window=$w.title} }
    Keys $k; Start-Sleep -Milliseconds 250; Done @{ok=1;did=$act;window=$w.title} }
   '^(clear|replace|append|prepend|select_text|read)$' {
    $it=Items $w; $x=Box $w $it; if($act -ne 'read' -and $act -ne 'select_text'){ NoSecret $x }
    $v=Val $x; $vp=Pat $x.e ([System.Windows.Automation.ValuePattern]::Pattern); $canSet=($vp -and -not $vp.Current.IsReadOnly -and $x.type -ne 'Document')
    if($act -eq 'read'){ if($x.pw){ throw 'that is a password box' }; Done @{ok=1;box=$x.name;value=$(if($v){$v.Substring(0,[Math]::Min(6000,$v.Length))}else{''});window=$w.title} }
    Front $w; try{ $x.e.SetFocus() }catch{}
    if($act -eq 'clear'){ if($canSet){ $vp.SetValue('') } else { Keys '^a'; Keys '{DEL}' }; Done @{ok=1;did='cleared';box=$x.name;window=$w.title} }
    $find=[string]$arg.find; $with=[string]$arg.with; if($act -in 'append','prepend'){ $with=[string]$(if($arg.text){$arg.text}else{$arg.with}) }; NoCard $with
    if($act -eq 'append'){ if($canSet){ $vp.SetValue($v+$with) } else { Ready $w; Keys '^{END}'; TypeOut $w $with }; Done @{ok=1;did='added at the end';box=$x.name;window=$w.title} }
    if($act -eq 'prepend'){ if($canSet){ $vp.SetValue($with+$v) } else { Ready $w; Keys '^{HOME}'; TypeOut $w $with }; Done @{ok=1;did='added at the start';box=$x.name;window=$w.title} }
    if(-not $find){ throw 'what text should I look for? (find)' }
    if($act -eq 'select_text'){ if(SelectText $x $find){ Done @{ok=1;did='selected';text=$find;box=$x.name;window=$w.title} }; throw ("I can't select inside "+$x.name+"; I can replace the text instead.") }
    if($canSet -and $v -ne $null){ $ix=$v.IndexOf($find,[StringComparison]::OrdinalIgnoreCase); if($ix -lt 0){ throw ("'"+$find+"' is not in "+$(if($x.name){$x.name}else{'that box'})) }
     $nv=$(if($arg.all){ [regex]::Replace($v,[regex]::Escape($find),$with.Replace('$','$$'),'IgnoreCase') }else{ $v.Substring(0,$ix)+$with+$v.Substring($ix+$find.Length) }); $vp.SetValue($nv); Done @{ok=1;did='replaced';find=$find;with=$with;box=$x.name;window=$w.title} }
    if(SelectText $x $find){ Start-Sleep -Milliseconds 120; if($with){ TypeOut $w $with } else { Keys '{DEL}' }; Done @{ok=1;did='replaced';find=$find;with=$with;box=$x.name;window=$w.title} }
    throw ("I couldn't find '"+$find+"' to replace in "+$w.title) }
   '^(check|uncheck)$' {
    $it=Items $w; $x=Find $it ([string]$arg.field) $arg.number @('CheckBox','RadioButton','ListItem','TreeItem','Button'); if(-not $x){ throw ("I can't find the box '"+$arg.field+"'") }
    if($x.name -match $RISKY -and -not $arg.ok){ Done @{needsOk=1;what=$act+' "'+$x.name+'"';window=$w.title} }
    $tg=Pat $x.e ([System.Windows.Automation.TogglePattern]::Pattern); $want=$(if($act -eq 'check'){'On'}else{'Off'})
    if($tg){ for($k=0;$k -lt 3 -and [string]$tg.Current.ToggleState -ne $want;$k++){ $tg.Toggle(); Start-Sleep -Milliseconds 120 }; Done @{ok=1;did=$act;box=$x.name;state=[string]$tg.Current.ToggleState;window=$w.title} }
    $si=Pat $x.e ([System.Windows.Automation.SelectionItemPattern]::Pattern); if($si -and $act -eq 'check'){ $si.Select(); Done @{ok=1;did='selected';box=$x.name;window=$w.title} }
    Front $w; Mouse $x.x $x.y 'left'; Done @{ok=1;did='clicked';box=$x.name;window=$w.title} }
   '^(choose|pick|select_option)$' {
    $opt=[string]$arg.option; if(-not $opt){ throw 'which option? (option)' }
    if($opt -match $RISKY -and -not $arg.ok){ Done @{needsOk=1;what='choose "'+$opt+'"';window=$w.title} }
    $it=Items $w; $x=Find $it ([string]$arg.field) $arg.number @('ComboBox','List','Button','SplitButton','Edit'); if(-not $x){ throw ("I can't find the dropdown '"+$arg.field+"'") }
    Front $w; $ec=Pat $x.e ([System.Windows.Automation.ExpandCollapsePattern]::Pattern); if($ec){ try{ $ec.Expand() }catch{} } else { Mouse $x.x $x.y 'left' }; Start-Sleep -Milliseconds 450
    $li=New-Object System.Windows.Automation.PropertyCondition($A::ControlTypeProperty,$CT::ListItem)
    $cands=New-Object System.Collections.ArrayList
    foreach($root in @($x.e,$A::FromHandle($w.h))){ try{ foreach($e in $root.FindAll([System.Windows.Automation.TreeScope]::Descendants,$li)){ [void]$cands.Add([pscustomobject]@{e=$e;name=([string]$e.Current.Name).Trim();type='ListItem';on=$true}) } }catch{} }
    try{ $pc=New-Object System.Windows.Automation.PropertyCondition($A::ProcessIdProperty,[int]$w.pid); foreach($top in $A::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children,$pc)){ foreach($e in $top.FindAll([System.Windows.Automation.TreeScope]::Descendants,$li)){ [void]$cands.Add([pscustomobject]@{e=$e;name=([string]$e.Current.Name).Trim();type='ListItem';on=$true}) } } }catch{}
    $hit=Match @($cands | Where-Object { $_.name }) $opt
    if($hit){ $si=Pat $hit.e ([System.Windows.Automation.SelectionItemPattern]::Pattern); if($si){ $si.Select() } else { $iv=Pat $hit.e ([System.Windows.Automation.InvokePattern]::Pattern); if($iv){ $iv.Invoke() } else { $r=$hit.e.Current.BoundingRectangle; Mouse ([int]($r.X+$r.Width/2)) ([int]($r.Y+$r.Height/2)) 'left' } }
     Start-Sleep -Milliseconds 200; if($ec){ try{ $ec.Collapse() }catch{} }; Done @{ok=1;did='chose';option=$hit.name;box=$x.name;window=$w.title} }
    $vp=Pat $x.e ([System.Windows.Automation.ValuePattern]::Pattern); if($vp -and -not $vp.Current.IsReadOnly){ try{ $vp.SetValue($opt); Done @{ok=1;did='set';option=$opt;box=$x.name;window=$w.title} }catch{} }
    try{ $x.e.SetFocus() }catch{}; Keys (Esc $opt); Start-Sleep -Milliseconds 150; Keys '{ENTER}'; Done @{ok=1;did='typed the option';option=$opt;box=$x.name;window=$w.title} }
   '^(clip_get|clipboard_get|read_clipboard)$' { $t=[System.Windows.Forms.Clipboard]::GetText(); Done @{ok=1;clipboard=$(if($t){$t.Substring(0,[Math]::Min(4000,$t.Length))}else{''})} }
   '^(clip_set|clipboard_set|set_clipboard)$' { $t=[string]$(if($arg.text){$arg.text}else{$arg.with}); NoCard $t; if(-not $t){ throw 'nothing to put on the clipboard' }; [System.Windows.Forms.Clipboard]::SetText($t); Done @{ok=1;did='copied to clipboard';chars=$t.Length} }
   default { throw ("unknown edit action '"+$arg.action+"'. Use: copy, cut, paste, undo, redo, select_all, delete, clear, replace, append, prepend, select_text, read, check, uncheck, choose, bold, italic, underline, save, find, clip_get, clip_set") } } }
 'key' {
  $raw=([string]$arg.keys).Trim(); $vks=ParseKeys $raw; $k=$raw.ToLower()
  if(($vks -contains 0x11) -and ($vks -contains 0x12) -and ($vks -contains 0x2E)){ throw 'ctrl+alt+delete is his to press' }
  if(($vks -contains 0x5B) -and ($vks -contains [int][char]'L')){ throw 'locking the computer is his call' }
  $isEnter=($vks.Count -eq 1 -and $vks[0] -eq 0x0D)
  if($isEnter -and $w.title -match $PAYWIN -and -not $arg.ok){ Done @{needsOk=1;what='press Enter on '+$w.title;window=$w.title} }
  if(($vks -contains 0x2E) -and (($vks -contains 0x10) -or $w.app -match '^explorer$') -and -not $arg.ok){ Done @{needsOk=1;what='press '+$raw+' (that deletes files)';window=$w.title} }
  $n=[Math]::Max(1,[Math]::Min(30,[int]$(if($arg.times){$arg.times}else{1})))
  Front $w; for($j=0;$j -lt $n;$j++){ PressKeys $vks; Start-Sleep -Milliseconds 70 }
  Start-Sleep -Milliseconds 250; Done @{ok=1;pressed=$k;times=$n;window=$w.title} }
 'focus' { Front $w; Done @{ok=1;window=$w.title;app=$w.app} }
 'winstate' { $s=([string]$arg.state).ToLower(); $c=@{minimize=6;min=6;maximize=3;max=3;restore=9;normal=9}[$s]; if(-not $c){ throw 'state must be minimize, maximize or restore' }
  [void]$W32::ShowWindow($w.h,$c); if($c -ne 6){ [void]$W32::SetForegroundWindow($w.h) }; Done @{ok=1;did=$s;window=$w.title} }
 'handles' { Done @{ok=1;handles=@(Tops | ForEach-Object { $_.h.ToInt64().ToString() })} }
 'waitnew' { # after opening an app: wait until its window is really there (Word can take 10 seconds), then bring it forward
  $old=@($arg.before); $nm=([string]$arg.name).Trim(); $end=(Get-Date).AddSeconds([Math]::Min(30,[Math]::Max(3,[int]$arg.secs))); $last=[IntPtr]::Zero; $since=Get-Date
  while((Get-Date) -lt $end){ $all=@(Tops); $new=@($all | Where-Object { $old -notcontains $_.h.ToInt64().ToString() }); $hit=@($new | Where-Object { $_.title -like ('*'+$nm+'*') })[0]; if(-not $hit){ $hit=$new[0] }
   if(-not $hit -and ((Get-Date) -gt $end.AddSeconds(-[Math]::Max(1,[int]$arg.secs-4)))){ $fg=$W32::GetForegroundWindow(); $hit=@($all | Where-Object { $_.h -eq $fg -and $_.title -like ('*'+$nm+'*') })[0] }
   if($hit){ if($hit.h -ne $last){ $last=$hit.h; $since=Get-Date } elseif(((Get-Date)-$since).TotalMilliseconds -ge 700){ Ready $hit; Done @{ok=1;window=$hit.title} } } else { $last=[IntPtr]::Zero }
   Start-Sleep -Milliseconds 200 }
  throw ($nm+" didn't open in time") }
 'windows' { $h=$W32::GetTopWindow([IntPtr]::Zero); $o=New-Object System.Collections.ArrayList; $n=0
  while($h -ne [IntPtr]::Zero -and $n -lt 600){ $n++; if($W32::IsWindowVisible($h)){ $t=$W32::Title($h); if($t -and $t -notmatch '^(Program Manager|Windows Input Experience)$' -and $o.Count -lt 25 -and -not $o.Contains($t)){ [void]$o.Add($t) } }; $h=$W32::GetWindow($h,2) }
  Done @{ok=1;windows=@($o)} }
 default { throw "unknown op $op" }
}
