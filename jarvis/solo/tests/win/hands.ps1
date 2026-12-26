# the hands alone, in a real classic Notepad
$ErrorActionPreference='Continue'; $h='jarvis\learner\hands.ps1'
function Hand($op,$o){ $a=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($o|ConvertTo-Json -Compress))); $t0=Get-Date; $r=powershell -NoProfile -ExecutionPolicy Bypass -File $h -op $op -a64 $a; "$op $($o|ConvertTo-Json -Compress) [$([int]((Get-Date)-$t0).TotalMilliseconds) ms] => $(([string]$r).Substring(0,[math]::Min(500,([string]$r).Length)))" }
"== none"; Start-Process notepad; Start-Sleep 3
"== hands"; Hand 'type' @{text='hello sir this is jarvis'}; Hand 'edit' @{action='select_all'}; Hand 'edit' @{action='copy'}; "clip: $(Get-Clipboard -Raw)"; Hand 'read' @{x=1}; Hand 'click' @{name='File'}

Hand 'key' @{keys='escape'}; Hand 'key' @{keys='escape'}; Hand 'type' @{text='second line';append=$true}; Hand 'edit' @{action='replace';find='hello sir';text='good evening'}; Hand 'edit' @{action='select_all'}; Hand 'edit' @{action='copy'}; "clip: $(Get-Clipboard -Raw)"
Hand 'winstate' @{state='minimize';window='notepad'}; Hand 'winstate' @{state='restore';window='notepad'}; Hand 'scroll' @{direction='down';amount=3}; Hand 'key' @{keys='ctrl+end'}
Get-ChildItem jarvis\learner -Filter jwin* | ForEach-Object { $_.Name }
