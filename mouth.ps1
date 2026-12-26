# Jarvis's voice v3: speaks out loud through the laptop speakers.
# Main voice: Kokoro (free, open source, runs offline on the laptop), calm British male "George", kept loaded so it answers fast.
# Until the voice files are downloaded (the ears download them), or if anything fails, it uses Windows' built-in voice.
$MV=8
$ErrorActionPreference='SilentlyContinue'
$dir=Join-Path $env:USERPROFILE 'Documents\Jarvis\brain'; $q=Join-Path $dir 'mouth'; New-Item -ItemType Directory -Force -Path $q | Out-Null
$talk=Join-Path $dir 'speaking'; $hush=Join-Path $dir 'hush'; $st=Join-Path $dir 'mouth.json'; $vf=Join-Path $dir 'voice.txt'
$vd=Join-Path (Split-Path $dir) 'voice'
$mx=New-Object System.Threading.Mutex($false,'Global\JarvisMouth'); try{ if(-not $mx.WaitOne(0)){exit} }catch{}
$me=$MyInvocation.MyCommand.Path; $meT=$null; try{ $meT=(Get-Item $me).LastWriteTime }catch{}
function Changed{ if(-not $meT){return $false}; try{ return ((Get-Item $me).LastWriteTime -ne $meT) }catch{ return $false } }
try{ Add-Type -AssemblyName System.Speech }catch{}
$s=$null; try{ $s=New-Object System.Speech.Synthesis.SpeechSynthesizer; $s.SetOutputToDefaultAudioDevice(); $s.Volume=100; $s.Rate=0 }catch{}
$win=''
if($s){
 $vs=@($s.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name -like 'en-*' } | ForEach-Object { $_.VoiceInfo })
 $pick=$vs | Where-Object { $_.Culture.Name -eq 'en-GB' -and $_.Gender -eq 'Male' } | Select-Object -First 1
 if(-not $pick){ $pick=$vs | Where-Object { $_.Gender -eq 'Male' } | Select-Object -First 1 }
 if(-not $pick){ $pick=$vs | Select-Object -First 1 }
 if($pick){ $s.SelectVoice($pick.Name); $win=$pick.Name }
}
$SIDS=@{george=26;lewis=27;daniel=24;fable=25}
$TTSCS=@'
using System; using System.Runtime.InteropServices; using System.Text;
public static class JTts {
 const string L = "sherpa-onnx-c-api";
 [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibraryExW(string p, IntPtr h, uint f);
 [DllImport(L)] static extern IntPtr SherpaOnnxCreateOfflineTts(IntPtr cfg);
 [DllImport(L)] static extern IntPtr SherpaOnnxOfflineTtsGenerate(IntPtr tts, byte[] text, int sid, float speed);
 [DllImport(L)] static extern void SherpaOnnxDestroyOfflineTtsGeneratedAudio(IntPtr a);
 [DllImport(L)] static extern int SherpaOnnxWriteWave(IntPtr samples, int n, int sr, byte[] file);
 static IntPtr tts = IntPtr.Zero;
 static IntPtr S(string s) { byte[] b = Encoding.UTF8.GetBytes(s + "\0"); IntPtr p = Marshal.AllocHGlobal(b.Length); Marshal.Copy(b, 0, p, b.Length); return p; }
 static IntPtr Z(int n) { IntPtr p = Marshal.AllocHGlobal(n); for (int i = 0; i < n; i++) Marshal.WriteByte(p, i, 0); return p; }
 static void F(IntPtr p, int off, float v) { Marshal.WriteInt32(p, off, BitConverter.ToInt32(BitConverter.GetBytes(v), 0)); }
 public static void Preload(string dll) { try { LoadLibraryExW(dll, IntPtr.Zero, 8); } catch { } }
 public static bool Init(string dir, string sep, int threads) {
  IntPtr c = Z(448);
  Marshal.WriteInt32(c, 56, threads); Marshal.WriteIntPtr(c, 64, S("cpu"));
  Marshal.WriteIntPtr(c, 128, S(dir + sep + "model.onnx")); Marshal.WriteIntPtr(c, 136, S(dir + sep + "voices.bin"));
  Marshal.WriteIntPtr(c, 144, S(dir + sep + "tokens.txt")); Marshal.WriteIntPtr(c, 152, S(dir + sep + "espeak-ng-data"));
  F(c, 160, 1.0f); Marshal.WriteIntPtr(c, 168, S(dir + sep + "dict"));
  Marshal.WriteIntPtr(c, 176, S(dir + sep + "lexicon-gb-en.txt"));
  Marshal.WriteInt32(c, 424, 1);
  tts = SherpaOnnxCreateOfflineTts(c);
  return tts != IntPtr.Zero;
 }
 // Makes one wav file; returns its length in seconds (0 = failed).
 public static double Say(string text, int sid, float speed, string wav) {
  if (tts == IntPtr.Zero) return 0;
  IntPtr a = SherpaOnnxOfflineTtsGenerate(tts, Encoding.UTF8.GetBytes(text + "\0"), sid, speed);
  if (a == IntPtr.Zero) return 0;
  IntPtr samples = Marshal.ReadIntPtr(a, 0); int n = Marshal.ReadInt32(a, 8); int sr = Marshal.ReadInt32(a, 12);
  double secs = 0;
  if (n > 0 && sr > 0) { SherpaOnnxWriteWave(samples, n, sr, Encoding.UTF8.GetBytes(wav + "\0")); secs = (double)n / sr; }
  SherpaOnnxDestroyOfflineTtsGeneratedAudio(a);
  return secs;
 }
}

'@
$script:kok=$false; $script:err=''; $lastTry=[datetime]::MinValue
function Kokoro{
 if($script:kok){ return $true }
 if(((Get-Date)-$script:lastTry).TotalSeconds -lt 20){ return $false }; $script:lastTry=Get-Date
 $kd=Join-Path $vd 'kokoro-multi-lang-v1_0'
 if(-not (Test-Path (Join-Path $kd 'voices.bin')) -or -not (Test-Path (Join-Path $kd 'model.onnx'))){ return $false }
 $dll=Get-ChildItem (Join-Path $vd 'sherpa-onnx-v1.13.8-win-x64-shared-MT-Release') -Recurse -Filter 'sherpa-onnx-c-api.dll' -ErrorAction SilentlyContinue | Select-Object -First 1
 if(-not $dll){ return $false }
 $env:PATH=(Split-Path $dll.FullName)+';'+$env:PATH
 try{ Add-Type -TypeDefinition $TTSCS -ErrorAction Stop }catch{ if(-not ('JTts' -as [type])){ $script:err='compile: '+$_; return $false } }
 [JTts]::Preload($dll.FullName)
 $th=[math]::Max(2,[math]::Min(4,[int]([Environment]::ProcessorCount/2)))
 try{ $script:kok=[JTts]::Init($kd,'\',$th) }catch{ $script:err='init: '+$_ }
 if(-not $script:kok -and -not $script:err){ $script:err='init failed' }
 return $script:kok
}
function WantVoice{ $v='george'; if(Test-Path $vf){ $x=([IO.File]::ReadAllText($vf)).Trim().ToLower(); if($x){$v=$x} }; if($v -ne 'windows' -and -not $SIDS.ContainsKey($v)){ $v='george' }; return $v }
# hush holds a time (ms). Everything queued BEFORE it is dropped; a new answer queued after it still plays. That's what lets him interrupt and get the new answer.
function Hushed{
 if(-not (Test-Path $hush)){ return $false }
 $h=[int64]0; try{ $h=[int64](([IO.File]::ReadAllText($hush)).Trim()) }catch{}; if($h -lt 1000000000000){ $h=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
 Remove-Item $hush -Force -ErrorAction SilentlyContinue; Remove-Item $talk -Force -ErrorAction SilentlyContinue
 Get-ChildItem $q -Filter '*.txt' -ErrorAction SilentlyContinue | Where-Object { $k=[int64]0; -not [int64]::TryParse($_.BaseName,[ref]$k) -or $k -lt $h } | Remove-Item -Force -ErrorAction SilentlyContinue
 return $true }
function Prep($t){
 $t=[regex]::Replace($t,'https?://\S+',' '); $t=$t -replace '[\*#_`>\|~]',' ' -replace '\s+',' '
 $t=$t -replace '\$(\d[\d,\.]*)k\b','$1 thousand dollars' -replace '\$(\d[\d,\.]*)','$1 dollars'
 return $t.Trim()
}
# Lines queued after the one playing (the next sentences of the same answer). They're read now and deleted after they're spoken.
$script:used=@()
function MoreLines{
 $more=@()
 foreach($g in @(Get-ChildItem $q -Filter '*.txt' -ErrorAction SilentlyContinue | Sort-Object Name)){
  if($g.FullName -eq $script:cur -or $script:used -contains $g.FullName){ continue }
  try{ $x=[IO.File]::ReadAllText($g.FullName) }catch{ continue }
  $script:used+=$g.FullName
  try{ Add-Content (Join-Path $dir 'saying.txt') $x -Encoding UTF8 }catch{}
  $more+=@([regex]::Split((Prep $x),'(?<=[\.\!\?;:])\s+') | Where-Object { $_.Trim().Length -gt 0 })
 }
 return $more }
function SayKokoro($text,$sid){
 # One sentence at a time: the next one is made while the current one plays, so there's no waiting.
 $parts=@([regex]::Split((Prep $text),'(?<=[\.\!\?;:])\s+') | Where-Object { $_.Trim().Length -gt 0 })
 if(-not $parts.Count){ return $true }
 $wav=@((Join-Path $env:TEMP 'jarvis-say-0.wav'),(Join-Path $env:TEMP 'jarvis-say-1.wav'))
 Set-Content $talk (Get-Date).Ticks
 $len=[JTts]::Say($parts[0],$sid,0.95,$wav[0]); if($len -le 0){ return $false }
 for($i=0;$i -lt $parts.Count;$i++){
  if(Hushed){ return $true }
  $sp=New-Object System.Media.SoundPlayer $wav[$i%2]; $sp.Load(); $sp.Play(); $t1=Get-Date
  Set-Content $talk (Get-Date).Ticks
  if($i+1 -ge $parts.Count){ $parts=@($parts)+@(MoreLines) }   # the rest of the answer arrives while it talks: keep going with no gap
  $nlen=0; if($i+1 -lt $parts.Count){ $nlen=[JTts]::Say($parts[$i+1],$sid,0.95,$wav[($i+1)%2]) }
  $chk=Get-Date
  while(((Get-Date)-$t1).TotalSeconds -lt $len+0.05){ Set-Content $talk (Get-Date).Ticks; if(Hushed){ $sp.Stop(); return $true }
   if($i+1 -ge $parts.Count -and ((Get-Date)-$chk).TotalMilliseconds -ge 200){ $chk=Get-Date; $mo=@(MoreLines); if($mo.Count){ $parts=@($parts)+$mo; $nlen=[JTts]::Say($parts[$i+1],$sid,0.95,$wav[($i+1)%2]) } }   # next sentence arrived while this one plays
   Start-Sleep -Milliseconds 60 }
  $sp.Dispose(); $len=$nlen; if($i+1 -lt $parts.Count -and $len -le 0){ return $false }
 }
 return $true
}
function SayWin($text){
 if(-not $s){ return }
 $p=$s.SpeakAsync((Prep $text))
 while(-not $p.IsCompleted){ Set-Content $talk (Get-Date).Ticks; if(Hushed){ $s.SpeakAsyncCancelAll(); break }; Start-Sleep -Milliseconds 100 }
}
$n=0
while($true){
 try{
  $n++
  if($n % 100 -eq 1){
   if(Changed){ exit }
   $v=WantVoice; $k=$false; if($v -ne 'windows'){ $k=Kokoro }
   $using=$win; if($k){ $using="kokoro:$v" }
   @{at=(Get-Date).ToUniversalTime().ToString('o');v=$MV;voice=$using;windowsVoice=$win;want=$v;err=$script:err} | ConvertTo-Json -Compress | Set-Content $st -Encoding UTF8
  }
  $all=@(Get-ChildItem $q -Filter '*.txt' -ErrorAction SilentlyContinue | Sort-Object Name)
  if($all.Count -gt 8){ $all[0..($all.Count-9)] | Remove-Item -Force; $all=$all[($all.Count-8)..($all.Count-1)] }   # never pile up: keep only the newest 8
  $f=$all | Select-Object -First 1
  if(-not $f){ Start-Sleep -Milliseconds 100; continue }
  if(((Get-Date)-$f.LastWriteTime).TotalSeconds -gt 90){ Remove-Item $f.FullName -Force; continue }   # too old to still matter
  if(Hushed){ if(-not (Test-Path $f.FullName)){ continue } }
  $t=[IO.File]::ReadAllText($f.FullName)
  Set-Content (Join-Path $dir 'saying.txt') $t -Encoding UTF8   # the ears use this to tell his voice from Jarvis's
  $v=WantVoice; $ok=$false; $script:cur=$f.FullName; $script:used=@()
  if($v -ne 'windows' -and (Kokoro)){ try{ $ok=SayKokoro $t $SIDS[$v] }catch{ $script:err='speak: '+$_ } }
  if(-not $ok){ SayWin $t }
  Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue
  foreach($u in $script:used){ Remove-Item $u -Force -ErrorAction SilentlyContinue }; $script:used=@()
  $n=99
 }catch{ Start-Sleep 1 }
}
