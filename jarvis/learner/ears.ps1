# Jarvis ears v4: always-on listener that runs on the laptop itself, no browser, no cloud.
# Main mode: sherpa-onnx (free, open source) = Silero voice detector + Whisper, kept loaded, listening to the mic nonstop.
# Fallback while that downloads: Windows' built-in speech.
$EV=8
$ErrorActionPreference='SilentlyContinue'; $ProgressPreference='SilentlyContinue'
$dir=Join-Path $env:USERPROFILE 'Documents\Jarvis\brain'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
$vd=Join-Path (Split-Path $dir) 'voice'; New-Item -ItemType Directory -Force -Path $vd | Out-Null
$out=Join-Path $dir 'heard.jsonl'; $open=Join-Path $dir 'ears-open'; $st=Join-Path $dir 'ears.json'; $talk=Join-Path $dir 'speaking'; $hush=Join-Path $dir 'hush'
$mx=New-Object System.Threading.Mutex($false,'Global\JarvisEars'); try{ if(-not $mx.WaitOne(0)){exit} }catch{}
$me=$MyInvocation.MyCommand.Path; $meT=$null; try{ $meT=(Get-Item $me).LastWriteTime }catch{}
$script:mode='starting'; $script:err=''; $script:rate=''
function Status($s){ @{at=(Get-Date).ToUniversalTime().ToString('o');state=$s;v=$EV;mode=$script:mode;err=$script:err;rate=$script:rate;whisper=($script:mode -eq 'sherpa')} | ConvertTo-Json -Compress | Set-Content $st -Encoding UTF8 }
function Fresh($f,$sec){ (Test-Path $f) -and (((Get-Date)-(Get-Item $f).LastWriteTime).TotalSeconds -lt $sec) }
function Put($o){ $o.at=(Get-Date).ToUniversalTime().ToString('o'); Add-Content -Path $out -Value ($o | ConvertTo-Json -Compress) -Encoding UTF8 }
function Changed{ if(-not $meT){return $false}; try{ return ((Get-Item $me).LastWriteTime -ne $meT) }catch{ return $false } }

# ---------- free voice files (one-time download, about 600 MB, all from GitHub) ----------
$GETV=@'
$ErrorActionPreference='SilentlyContinue'; $ProgressPreference='SilentlyContinue'
$vd=$args[0]; New-Item -ItemType Directory -Force -Path $vd | Out-Null
$m=New-Object System.Threading.Mutex($false,'Global\JarvisVoiceGet'); try{ if(-not $m.WaitOne(0)){exit} }catch{}
$sf=Join-Path $vd 'download.json'
function S($s,$e){ @{at=(Get-Date).ToUniversalTime().ToString('o');stage=$s;err=$e} | ConvertTo-Json -Compress | Set-Content $sf -Encoding UTF8 }
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
$R='https://github.com/k2-fsa/sherpa-onnx/releases/download/'
function Get($url,$file,$min){
 if((Test-Path $file) -and (Get-Item $file).Length -ge $min){ return $true }
 $part="$file.part"; Remove-Item $part -Force -ErrorAction SilentlyContinue
 $c=Get-Command curl.exe -ErrorAction SilentlyContinue
 if($c){ & curl.exe -sL --retry 3 -o $part $url } else { Invoke-WebRequest $url -OutFile $part -UseBasicParsing }
 if((Test-Path $part) -and (Get-Item $part).Length -ge $min){ Move-Item $part $file -Force; return $true }
 return $false
}
function Unpack($file,$check){
 $mk="$file.unpacking"
 if((Test-Path (Join-Path $vd $check)) -and -not (Test-Path $mk)){ return $true }
 Set-Content $mk (Get-Date)                                  # if the laptop shuts off mid-unpack, this makes it redo the unpack
 & tar.exe -xf $file -C $vd 2>$null
 $ok=($LASTEXITCODE -eq 0) -and (Test-Path (Join-Path $vd $check))
 if($ok){ Remove-Item $mk -Force; Remove-Item $file -Force }; return $ok
}
$jobs=@(
 @{s='engine';u=$R+'v1.13.8/sherpa-onnx-v1.13.8-win-x64-shared-MT-Release.tar.bz2';f='engine.tar.bz2';min=10MB;chk='sherpa-onnx-v1.13.8-win-x64-shared-MT-Release'},
 @{s='detector';u=$R+'asr-models/silero_vad.onnx';f='silero_vad.onnx';min=500KB;chk=''},
 @{s='whisper';u=$R+'asr-models/sherpa-onnx-whisper-base.en.tar.bz2';f='whisper.tar.bz2';min=100MB;chk='sherpa-onnx-whisper-base.en\base.en-tokens.txt'},
 @{s='voice';u=$R+'tts-models/kokoro-multi-lang-v1_0.tar.bz2';f='kokoro.tar.bz2';min=200MB;chk='kokoro-multi-lang-v1_0\voices.bin'}
)
foreach($j in $jobs){
 if($j.chk -and (Test-Path (Join-Path $vd $j.chk)) -and -not (Test-Path (Join-Path $vd ($j.f+'.unpacking')))){ continue }
 S ('downloading '+$j.s) ''
 $f=Join-Path $vd $j.f
 if(-not (Get $j.u $f $j.min)){ S ('failed '+$j.s) 'download failed'; exit }
 if($j.chk){ S ('unpacking '+$j.s) ''; if(-not (Unpack $f $j.chk)){ S ('failed '+$j.s) 'unpack failed'; Remove-Item $f -Force; exit } }
 if($j.s -eq 'whisper'){ Get-ChildItem (Join-Path $vd 'sherpa-onnx-whisper-base.en') -Filter '*.onnx' | Where-Object { $_.Name -notlike '*int8*' } | Remove-Item -Force; Remove-Item (Join-Path $vd 'sherpa-onnx-whisper-base.en\test_wavs') -Recurse -Force }
}
S 'ready' ''
'@
$lastGet=[datetime]::MinValue
function GetVoice{
 if(((Get-Date)-$script:lastGet).TotalMinutes -lt 20){return}; $script:lastGet=Get-Date
 $f=Join-Path $env:TEMP 'jarvis-get-voice.ps1'; Set-Content $f $GETV -Encoding UTF8
 Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',"`"$f`"","`"$vd`"" -WindowStyle Hidden
}
function Sherpa{
 $eng=Join-Path $vd 'sherpa-onnx-v1.13.8-win-x64-shared-MT-Release'
 $dll=Get-ChildItem $eng -Recurse -Filter 'sherpa-onnx-c-api.dll' -ErrorAction SilentlyContinue | Select-Object -First 1
 $w=Join-Path $vd 'sherpa-onnx-whisper-base.en'; $vad=Join-Path $vd 'silero_vad.onnx'
 if($dll -and (Test-Path $vad) -and (Test-Path "$w\base.en-encoder.int8.onnx") -and (Test-Path "$w\base.en-decoder.int8.onnx") -and (Test-Path "$w\base.en-tokens.txt")){ return @{dll=$dll.FullName;w=$w;vad=$vad} }
 return $null
}
$EARSCS=@'
using System; using System.Runtime.InteropServices; using System.Text; using System.Collections.Generic;
public static class JEars {
 const string L = "sherpa-onnx-c-api";
 [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibraryExW(string p, IntPtr h, uint f);
 [DllImport(L)] static extern IntPtr SherpaOnnxCreateVoiceActivityDetector(IntPtr cfg, float buf);
 [DllImport(L)] static extern void SherpaOnnxVoiceActivityDetectorAcceptWaveform(IntPtr v, float[] s, int n);
 [DllImport(L)] static extern int SherpaOnnxVoiceActivityDetectorEmpty(IntPtr v);
 [DllImport(L)] static extern IntPtr SherpaOnnxVoiceActivityDetectorFront(IntPtr v);
 [DllImport(L)] static extern void SherpaOnnxVoiceActivityDetectorPop(IntPtr v);
 [DllImport(L)] static extern int SherpaOnnxVoiceActivityDetectorDetected(IntPtr v);
 [DllImport(L)] static extern void SherpaOnnxDestroySpeechSegment(IntPtr s);
 [DllImport(L)] static extern IntPtr SherpaOnnxCreateOfflineRecognizer(IntPtr cfg);
 [DllImport(L)] static extern IntPtr SherpaOnnxCreateOfflineStream(IntPtr r);
 [DllImport(L)] static extern void SherpaOnnxAcceptWaveformOffline(IntPtr s, int sr, float[] x, int n);
 [DllImport(L)] static extern void SherpaOnnxDecodeOfflineStream(IntPtr r, IntPtr s);
 [DllImport(L)] static extern IntPtr SherpaOnnxGetOfflineStreamResult(IntPtr s);
 [DllImport(L)] static extern void SherpaOnnxDestroyOfflineRecognizerResult(IntPtr r);
 [DllImport(L)] static extern void SherpaOnnxDestroyOfflineStream(IntPtr s);
 static IntPtr vad = IntPtr.Zero, rec = IntPtr.Zero;
 public static double LastSecs = 0;
 static IntPtr S(string s) { byte[] b = Encoding.UTF8.GetBytes(s + "\0"); IntPtr p = Marshal.AllocHGlobal(b.Length); Marshal.Copy(b, 0, p, b.Length); return p; }
 static IntPtr Z(int n) { IntPtr p = Marshal.AllocHGlobal(n); for (int i = 0; i < n; i++) Marshal.WriteByte(p, i, 0); return p; }
 static void F(IntPtr p, int off, float v) { Marshal.WriteInt32(p, off, BitConverter.ToInt32(BitConverter.GetBytes(v), 0)); }
 static string U(IntPtr p) { if (p == IntPtr.Zero) return ""; List<byte> b = new List<byte>(); for (int i = 0; ; i++) { byte c = Marshal.ReadByte(p, i); if (c == 0) break; b.Add(c); } return Encoding.UTF8.GetString(b.ToArray()); }
 public static void Preload(string dll) { try { LoadLibraryExW(dll, IntPtr.Zero, 8); } catch { } }
 public static bool Init(string vadModel, string enc, string dec, string tokens, int threads, float threshold) {
  IntPtr v = Z(88);
  Marshal.WriteIntPtr(v, 0, S(vadModel)); F(v, 8, threshold); F(v, 12, 0.8f); F(v, 16, 0.25f);   // 0.8 s of quiet ends a piece (was 0.6: cut him off mid-thought)
  Marshal.WriteInt32(v, 20, 512); F(v, 24, 20f); Marshal.WriteInt32(v, 32, 16000); Marshal.WriteInt32(v, 36, 1); Marshal.WriteIntPtr(v, 40, S("cpu"));
  vad = SherpaOnnxCreateVoiceActivityDetector(v, 60f);
  IntPtr r = Z(608);
  Marshal.WriteInt32(r, 0, 16000); Marshal.WriteInt32(r, 4, 80);
  Marshal.WriteIntPtr(r, 48, S(enc)); Marshal.WriteIntPtr(r, 56, S(dec)); Marshal.WriteIntPtr(r, 64, S("en")); Marshal.WriteIntPtr(r, 72, S("transcribe"));
  Marshal.WriteIntPtr(r, 104, S(tokens)); Marshal.WriteInt32(r, 112, threads); Marshal.WriteIntPtr(r, 120, S("cpu"));
  Marshal.WriteIntPtr(r, 528, S("greedy_search")); Marshal.WriteInt32(r, 536, 4);
  rec = SherpaOnnxCreateOfflineRecognizer(r);
  return vad != IntPtr.Zero && rec != IntPtr.Zero;
 }
 // Keep the last 60 s of audio so each sentence can start a little early (so "hey jarvis" never gets clipped).
 const int RING = 16000 * 60; static float[] ring = new float[RING]; static long fed = 0;
 public static double PreRoll = 0.5;
 // true while the voice detector hears speech right now (he is still talking)
 public static bool Speaking() { try { return vad != IntPtr.Zero && SherpaOnnxVoiceActivityDetectorDetected(vad) != 0; } catch { return false; } }
 public static void Feed(float[] x) {
  if (x == null || x.Length == 0) return;
  for (int i = 0; i < x.Length; i++) ring[(int)((fed + i) % RING)] = x[i];
  fed += x.Length;
  SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, x, x.Length);
 }
 // Words in the last few seconds of the mic, even mid-sentence (used to hear him cut in while Jarvis talks).
 public static string Peek(double secs) {
  long n = (long)(secs * 16000); if (n > fed) n = fed; if (n < 8000) return "";
  float[] x = new float[n]; long from = fed - n; for (long i = 0; i < n; i++) x[i] = ring[(int)((from + i) % RING)];
  IntPtr st = SherpaOnnxCreateOfflineStream(rec);
  SherpaOnnxAcceptWaveformOffline(st, 16000, x, (int)n);
  SherpaOnnxDecodeOfflineStream(rec, st);
  IntPtr res = SherpaOnnxGetOfflineStreamResult(st);
  string t = U(Marshal.ReadIntPtr(res, 0));
  SherpaOnnxDestroyOfflineRecognizerResult(res); SherpaOnnxDestroyOfflineStream(st);
  return t.Trim();
 }
 // Returns null when no finished sentence is waiting; "" when one was skipped; otherwise the words.
 public static string Next(bool decode, double maxSecsIfNoDecode) {
  if (SherpaOnnxVoiceActivityDetectorEmpty(vad) != 0) return null;
  IntPtr seg = SherpaOnnxVoiceActivityDetectorFront(vad);
  int start = Marshal.ReadInt32(seg, 0); int n = Marshal.ReadInt32(seg, 16); IntPtr sp = Marshal.ReadIntPtr(seg, 8);
  float[] x;
  long from = start - (long)(PreRoll * 16000); if (from < 0) from = 0; if (from < fed - RING + 1) from = fed - RING + 1;
  long to = (long)start + n; if (to > fed) to = fed;
  if (start >= 0 && to > from && to - from >= n) { x = new float[to - from]; for (long i = from; i < to; i++) x[i - from] = ring[(int)(i % RING)]; }
  else { x = new float[n]; if (n > 0) Marshal.Copy(sp, x, 0, n); }
  n = x.Length;
  SherpaOnnxDestroySpeechSegment(seg); SherpaOnnxVoiceActivityDetectorPop(vad);
  LastSecs = n / 16000.0;
  if (!decode && LastSecs > maxSecsIfNoDecode) return "";
  if (LastSecs < 0.3) return "";
  IntPtr st = SherpaOnnxCreateOfflineStream(rec);
  SherpaOnnxAcceptWaveformOffline(st, 16000, x, n);
  SherpaOnnxDecodeOfflineStream(rec, st);
  IntPtr res = SherpaOnnxGetOfflineStreamResult(st);
  string t = U(Marshal.ReadIntPtr(res, 0));
  SherpaOnnxDestroyOfflineRecognizerResult(res); SherpaOnnxDestroyOfflineStream(st);
  return t.Trim();
 }
 // ---- microphone (Windows waveIn, 16 kHz mono) ----
 [StructLayout(LayoutKind.Sequential, Pack = 2)] struct WFX { public ushort tag, ch; public uint rate, bps; public ushort align, bits, cb; }
 [DllImport("winmm.dll")] static extern int waveInOpen(out IntPtr h, uint dev, ref WFX f, IntPtr cb, IntPtr inst, uint flags);
 [DllImport("winmm.dll")] static extern int waveInPrepareHeader(IntPtr h, IntPtr hdr, int size);
 [DllImport("winmm.dll")] static extern int waveInAddBuffer(IntPtr h, IntPtr hdr, int size);
 [DllImport("winmm.dll")] static extern int waveInStart(IntPtr h);
 [DllImport("winmm.dll")] static extern int waveInReset(IntPtr h);
 [DllImport("winmm.dll")] static extern int waveInUnprepareHeader(IntPtr h, IntPtr hdr, int size);
 [DllImport("winmm.dll")] static extern int waveInClose(IntPtr h);
 static IntPtr mic = IntPtr.Zero; static IntPtr[] hdrs; static int nextBuf = 0; const int HS = 48; static int bufBytes = 3200;
 public static float Gain = 1.0f; public static float Level = 0;
 public static int MicStart(int nbuf) {
  WFX f = new WFX(); f.tag = 1; f.ch = 1; f.rate = 16000; f.bits = 16; f.align = 2; f.bps = 32000; f.cb = 0;
  int r = waveInOpen(out mic, 0xFFFFFFFF, ref f, IntPtr.Zero, IntPtr.Zero, 0);
  if (r != 0) return r;
  hdrs = new IntPtr[nbuf];
  for (int i = 0; i < nbuf; i++) {
   IntPtr h = Z(HS); IntPtr d = Marshal.AllocHGlobal(bufBytes);
   Marshal.WriteIntPtr(h, 0, d); Marshal.WriteInt32(h, 8, bufBytes);
   r = waveInPrepareHeader(mic, h, HS); if (r != 0) return 100 + r;
   r = waveInAddBuffer(mic, h, HS); if (r != 0) return 200 + r;
   hdrs[i] = h;
  }
  r = waveInStart(mic); return r == 0 ? 0 : 300 + r;
 }
 public static float[] MicRead() {
  List<float> o = new List<float>(); if (mic == IntPtr.Zero) return o.ToArray();
  float peak = 0;
  for (int k = 0; k < hdrs.Length; k++) {
   IntPtr h = hdrs[nextBuf];
   int flags = Marshal.ReadInt32(h, 24);
   if ((flags & 1) == 0) break;                        // WHDR_DONE not set yet
   int got = Marshal.ReadInt32(h, 12); IntPtr d = Marshal.ReadIntPtr(h, 0);
   byte[] b = new byte[got]; Marshal.Copy(d, b, 0, got);
   for (int i = 0; i + 1 < got; i += 2) { float s = BitConverter.ToInt16(b, i) / 32768f * Gain; if (s > 1) s = 1; if (s < -1) s = -1; o.Add(s); float a = Math.Abs(s); if (a > peak) peak = a; }
   Marshal.WriteInt32(h, 24, flags & ~1); Marshal.WriteInt32(h, 12, 0);
   waveInAddBuffer(mic, h, HS);
   nextBuf = (nextBuf + 1) % hdrs.Length;
  }
  if (o.Count > 0) Level = peak;
  return o.ToArray();
 }
 public static void MicStop() { if (mic == IntPtr.Zero) return; waveInReset(mic); foreach (IntPtr h in hdrs) waveInUnprepareHeader(mic, h, HS); waveInClose(mic); mic = IntPtr.Zero; }
}

'@
# ---------- turn the laptop mic up (only raises it, never lowers) ----------
try{
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolume { int a(); int b(); int c(); int d();
 int SetMasterVolumeLevelScalar(float f, Guid g); int e(); int GetMasterVolumeLevelScalar(out float f);
 int h(); int i(); int j(); int k(); int SetMute([MarshalAs(UnmanagedType.Bool)] bool m, Guid g); int GetMute(out bool m); }
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice { int Activate(ref Guid id, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator { int f(); int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice d); }
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDE {}
public static class JMic {
 public static float Boost(float want){
  var en=(IMMDeviceEnumerator)(new MMDE()); IMMDevice d; en.GetDefaultAudioEndpoint(1,0,out d);
  var iid=typeof(IAudioEndpointVolume).GUID; object o; d.Activate(ref iid,23,IntPtr.Zero,out o);
  var v=(IAudioEndpointVolume)o; float cur; v.GetMasterVolumeLevelScalar(out cur);
  v.SetMute(false,Guid.Empty); if(cur<want){ v.SetMasterVolumeLevelScalar(want,Guid.Empty); }
  return cur; }
}
"@
[void][JMic]::Boost(1.0)
}catch{}

# ---------- what to do with each sentence heard ----------
$WAKE='(?i)\b(hey|hi|okay|ok|yo|a)?[\s,]*(jarvis|jarvus|jarvas|jervis|javis|jarviss|travis|charvis|garvis)\b[\s,\.!?]*'
$STOPW='^(?i)\W*(jarvis\W*)?(stop|stop talking|shut up|be quiet|quiet|enough|okay stop|ok stop|cancel|never ?mind)\W*$'
function Clean($t){ $t=[regex]::Replace([string]$t,'\[[^\]]*\]|\([^\)]*\)|\*[^\*]*\*',' '); $t=($t -replace '\s+',' ').Trim(); if($t -match '^(?i)(thank you\.?|thanks for watching\.?|you\.?|bye\.?|\.+|okay\.?)$'){ return '' }; return $t }
# ---------- cutting in: he talks over Jarvis -> Jarvis stops right away and listens ----------
$CUTW='(?i)\b(stop|wait|hold on|hang on|shut up|be quiet|enough|never ?mind)\b'
$script:bargeAt=[datetime]::MinValue
function Barging{ ((Get-Date)-$script:bargeAt).TotalSeconds -lt 12 }
function NowMs{ [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
function Saying{ $f=Join-Path $dir 'saying.txt'; if(Test-Path $f){ try{ return [IO.File]::ReadAllText($f) }catch{} }; return '' }
function TryBarge($pk){
 $pk=Clean $pk; if($pk.Length -lt 3 -or ((Get-Date)-$script:bargeAt).TotalSeconds -lt 3){ return }
 $said=Saying
 $wm=[regex]::Match($pk,$WAKE); $wake=($wm.Success -and $wm.Groups[2].Value -match '^(?i)j' -and -not ($said -match '(?i)\bjarvis\b'))
 $cm=[regex]::Match($pk,$CUTW); $cut=($cm.Success -and -not ($said -match ('(?i)\b'+[regex]::Escape($cm.Value)+'\b')))
 if(-not ($wake -or $cut)){ return }
 Set-Content $hush (NowMs)                     # stop the voice now (the mouth checks every 60 ms)
 $script:bargeAt=Get-Date; Set-Content $open (Get-Date).Ticks
 Put @{text='';conf=1;wake=$true;barge=$true}
}
# ---------- let him finish: short pauses don't end his turn ----------
# A finished piece waits a moment before it goes to Jarvis. If he starts talking again, the pieces join into one.
# Sounds finished (ends in . ? !): wait 0.6 s more. Sounds unfinished (ends on "and", "so", "um", "the"..., or no end mark): 1.6 s.
# Never holds longer than 10 s, so a TV or noise can't block it.
$FILLER='(?i)\b(and|so|but|or|because|cause|like|um+|uh+|hmm+|the|a|an|to|of|for|with|my|your|if|then|that|is|was|were|i|me|can you|could you|what|how|when|where|why|who|also|plus|maybe|just)\W*$'
$script:pend=''; $script:pendAt=[datetime]::MinValue; $script:pendFirst=[datetime]::MinValue
function Hold($t){ $t=Clean $t; if($t.Length -lt 2){ return }; if(-not $script:pend){ $script:pendFirst=Get-Date }; $script:pend=(($script:pend+' '+$t).Trim()); $script:pendAt=Get-Date }
function HoldWait{ $p=$script:pend
 if($p -match ('^'+$WAKE+'$')){ return 1.3 }                    # just "jarvis": give him a beat to say the rest
 if($p -match $FILLER -or $p -notmatch '[\.\?\!]["'']?\s*$'){ return 1.6 }
 return 0.6 }
function FlushHold{ if(-not $script:pend){ return }
 $age=((Get-Date)-$script:pendFirst).TotalSeconds
 if($age -lt 10 -and [JEars]::Speaking()){ $script:pendAt=Get-Date; return }   # he's still talking: keep waiting
 if($age -ge 10 -or ((Get-Date)-$script:pendAt).TotalSeconds -ge (HoldWait)){ $p=$script:pend; $script:pend=''; Handle $p 1 } }
function Handle($txt,$c){
 $txt=Clean $txt; if($txt.Length -lt 2){ return }
 if(Barging){                                   # right after he cut in: keep only his words (what comes after "jarvis")
  $ms=@([regex]::Matches($txt,$WAKE) | Where-Object { $_.Groups[2].Value -match '^(?i)j' })
  if($ms.Count){ $last=$ms[$ms.Count-1]; $rest=$txt.Substring($last.Index+$last.Length).Trim(' ','.',',','!','?'); if($rest.Length -lt 2){ return } ; $txt=$rest }
  elseif($txt -match $CUTW -and $txt.Split(' ').Count -le 4){ return }
  $script:bargeAt=[datetime]::MinValue; Set-Content $open (Get-Date).Ticks; Put @{text=$txt;conf=$c;wake=$true}; return
 }
 if(Fresh $talk 1.5){ $wm0=[regex]::Match($txt,$WAKE); if($txt -match $STOPW -or ($wm0.Success -and $wm0.Index -lt 3)){ Put @{text='stop';conf=$c;wake=$false;echo=$true} }; return }   # Jarvis is talking: only "stop" or "jarvis" cuts in
 $wm=[regex]::Match($txt,$WAKE); $isWake=($wm.Success -and ($wm.Groups[2].Value -match '^(?i)j' -or $wm.Index -lt 3))
 if($isWake){
  $ms=@([regex]::Matches($txt,$WAKE) | Where-Object { $_.Groups[2].Value -match '^(?i)j' -or $_.Index -lt 3 }); $last=$ms[$ms.Count-1]
  $rest=$txt.Substring($last.Index+$last.Length).Trim(' ','.',',','!','?'); if($rest.Length -lt 2){ $rest=$txt.Substring(0,$last.Index).Trim(' ','.',',','!','?') }
  if($rest.Length -gt 1){ Put @{text=$rest;conf=$c;wake=$true} } else { Put @{text='';conf=$c;wake=$true} }
  Set-Content $open (Get-Date).Ticks; return
 }
 if(Fresh $open 30){ Put @{text=$txt;conf=$c;wake=$false} }
}
function Housekeep{
 Status 'listening'
 if(Test-Path $out){ $l=@(Get-Content $out -Encoding UTF8); if($l.Count -gt 300){ $l[($l.Count-60)..($l.Count-1)] | Set-Content $out -Encoding UTF8 } }
 # Jarvis closed and he's talking to it? Open it so it can answer.
 if(-not (Fresh (Join-Path $dir 'alive') 120) -and ((Get-Date)-$script:lastReopen).TotalMinutes -gt 2 -and (Fresh $out 5)){
  $roots=@((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),(Join-Path $env:USERPROFILE 'Desktop'),(Join-Path $env:USERPROFILE 'OneDrive\Desktop'))
  foreach($rt in $roots){ if(Test-Path $rt){ $lnk=Get-ChildItem $rt -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -like 'Jarvis*' -and $_.BaseName -notlike '*Learner*' } | Select-Object -First 1; if($lnk){ Start-Process $lnk.FullName; $script:lastReopen=Get-Date; break } } }
 }
}
$lastReopen=[datetime]::MinValue

# ---------- main mode: Silero voice detector + Whisper, kept loaded, reading the mic directly ----------
$script:asrReady=$false; $script:lastPeek=Get-Date
function RunSherpa($sp){
 if(-not $script:asrReady){
  $env:PATH=(Split-Path $sp.dll)+';'+$env:PATH
  try{ Add-Type -TypeDefinition $EARSCS -ErrorAction Stop }catch{ if(-not ('JEars' -as [type])){ $script:err='compile: '+$_; return $false } }
  [JEars]::Preload($sp.dll)
  $th=[math]::Max(2,[math]::Min(4,[int]([Environment]::ProcessorCount/2)))
  try{ $ok=[JEars]::Init($sp.vad,"$($sp.w)\base.en-encoder.int8.onnx","$($sp.w)\base.en-decoder.int8.onnx","$($sp.w)\base.en-tokens.txt",$th,0.45) }catch{ $script:err='init: '+$_; return $false }
  if(-not $ok){ $script:err='init failed'; return $false }
  $script:asrReady=$true
 }
 $r=[JEars]::MicStart(50)
 if($r -ne 0){ $script:err="mic error $r"; Status 'no-mic'; try{[JEars]::MicStop()}catch{}; return $false }
 $script:mode='sherpa'; $script:err=''; $script:rate='16000'; Status 'listening'
 $n=0; $lastAudio=Get-Date
 while($true){
  Start-Sleep -Milliseconds 100; $n++
  $x=[JEars]::MicRead()
  if($x.Length -gt 0){ $lastAudio=Get-Date; [JEars]::Feed($x) }
  if((Fresh $talk 1.0) -and -not (Barging) -and ((Get-Date)-$script:lastPeek).TotalMilliseconds -ge 700){ $script:lastPeek=Get-Date; try{ TryBarge ([JEars]::Peek(2.2)) }catch{} }
  elseif(((Get-Date)-$lastAudio).TotalSeconds -gt 6){ $script:err='mic went quiet, restarting it'; try{[JEars]::MicStop()}catch{}; return $true }
  while($true){
   $talking=(Fresh $talk 1.0)
   $t=[JEars]::Next(((-not $talking) -or (Barging)),2.5)       # while Jarvis talks, only check short bits, unless he just cut in
   if($null -eq $t){ break }
   if($t){ if($talking -and -not (Barging)){ Handle $t 1 } else { Hold $t } }   # "stop" over his voice still goes at once
  }
  FlushHold
  if($n % 90 -eq 0){ $script:rate=[string][math]::Round([JEars]::Level,2); Housekeep; if(Changed){ try{[JEars]::MicStop()}catch{}; exit } }
 }
}

# ---------- fallback mode: Windows speech (only until the free files are downloaded) ----------
function RunWindows{
 try{ Add-Type -AssemblyName System.Speech }catch{ $script:err='no windows speech'; Status 'no-speech'; Start-Sleep 30; return }
 $ri=[System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers() | Where-Object { $_.Culture.Name -like 'en-*' } | Select-Object -First 1
 if(-not $ri){ Status 'no-recognizer'; Start-Sleep 30; return }
 $rec=New-Object System.Speech.Recognition.SpeechRecognitionEngine($ri)
 try{ $rec.SetInputToDefaultAudioDevice() }catch{ Status 'no-mic'; Start-Sleep 30; return }
 $names=New-Object System.Speech.Recognition.Choices
 foreach($w in @('hey jarvis','jarvis','okay jarvis','yo jarvis','hi jarvis')){ [void]$names.Add($w) }
 $b1=New-Object System.Speech.Recognition.GrammarBuilder; $b1.Culture=$ri.Culture; $b1.Append($names); $b1.AppendDictation()
 $g1=New-Object System.Speech.Recognition.Grammar($b1); $rec.LoadGrammar($g1)
 $b2=New-Object System.Speech.Recognition.GrammarBuilder; $b2.Culture=$ri.Culture; $b2.Append($names)
 $g2=New-Object System.Speech.Recognition.Grammar($b2); $rec.LoadGrammar($g2)
 $sw=New-Object System.Speech.Recognition.Choices; foreach($w in @('stop','stop talking','jarvis stop','be quiet','shut up','quiet','enough','cancel')){ [void]$sw.Add($w) }
 $b3=New-Object System.Speech.Recognition.GrammarBuilder; $b3.Culture=$ri.Culture; $b3.Append($sw); $g3=New-Object System.Speech.Recognition.Grammar($b3); $g3.Name='stop'; $rec.LoadGrammar($g3)
 $dg=New-Object System.Speech.Recognition.DictationGrammar; $rec.LoadGrammar($dg)
 Register-ObjectEvent -InputObject $rec -EventName SpeechRecognized -SourceIdentifier 'jheard' | Out-Null
 $rec.RecognizeAsync([System.Speech.Recognition.RecognizeMode]::Multiple)
 $script:mode='windows'; Status 'listening'; $n=0
 while($true){
  $e=Wait-Event -SourceIdentifier 'jheard' -Timeout 1; $n++
  if($e){ Remove-Event -EventIdentifier $e.EventIdentifier; $r=$e.SourceEventArgs.Result
   if($r -and $r.Grammar.Name -eq 'stop' -and $r.Confidence -ge 0.4){ Put @{text='stop';conf=[math]::Round($r.Confidence,2);wake=$false;echo=$true} }
   elseif($r -and $r.Confidence -ge 0.3){ Handle ([string]$r.Text) ([math]::Round($r.Confidence,2)) } }
  if($n % 10 -eq 0){ Housekeep; if(Changed){ exit } }
  if($n % 30 -eq 0){ if(Sherpa){ break }; GetVoice }
 }
 try{ $rec.RecognizeAsyncCancel(); Unregister-Event -SourceIdentifier 'jheard'; $rec.Dispose() }catch{}
}

Status 'starting'
$sherpaFails=0
while($true){
 try{
  if(Changed){ exit }
  $sp=Sherpa
  if($sp -and $sherpaFails -lt 3){ if(-not (RunSherpa $sp)){ $sherpaFails++ } else { $sherpaFails=0 } }
  else{ if(-not $sp){ GetVoice }; RunWindows; if($sherpaFails -ge 3){ $sherpaFails=0 } }
 }catch{ $script:err=[string]$_; Start-Sleep 2 }
}
