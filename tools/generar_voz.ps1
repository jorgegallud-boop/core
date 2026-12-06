param([string]$ListFile, [string]$OutDir, [string]$Voice = 'Pablo', [double]$Rate = 1.1)
# Genera las frases de voz de la app con una voz de Windows (AAC mono 24 kHz).
# ListFile: lineas "id|texto". Crea OutDir\id.m4a. Uso (desde la carpeta del proyecto):
#   powershell -ExecutionPolicy Bypass -File tools\generar_voz.ps1 -ListFile tools\voz.txt -OutDir voz
# Si cambias el nombre o la descripción de un ejercicio en index.html, cámbialo también en voz.txt y vuelve a generar.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
[void][Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]
[void][Windows.Media.Transcoding.MediaTranscoder, Windows.Media.Transcoding, ContentType = WindowsRuntime]
[void][Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media.MediaProperties, ContentType = WindowsRuntime]
[void][Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
[void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]

$ext = [System.WindowsRuntimeSystemExtensions].GetMethods()
$asTaskOp = ($ext | ? { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
$asTaskActProg = ($ext | ? { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' })[0]
function AwaitOp($op, [type]$t){ $task = $asTaskOp.MakeGenericMethod($t).Invoke($null, @($op)); $task.Wait(-1) | Out-Null; $task.Result }
function AwaitActProg($op, [type]$t){ $task = $asTaskActProg.MakeGenericMethod($t).Invoke($null, @($op)); $task.Wait(-1) | Out-Null }

$synth = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
$v = [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices | ? { $_.DisplayName -like "*$Voice*" -and $_.Language -like 'es-*' } | Select-Object -First 1
if(-not $v){ throw "Voz $Voice no encontrada" }
$synth.Voice = $v
$synth.Options.SpeakingRate = $Rate

$profile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateM4a([Windows.Media.MediaProperties.AudioEncodingQuality]::Low)
$profile.Audio = [Windows.Media.MediaProperties.AudioEncodingProperties]::CreateAac(24000, 1, 32000)
$transcoder = New-Object Windows.Media.Transcoding.MediaTranscoder

New-Item -ItemType Directory -Force $OutDir | Out-Null
$folder = AwaitOp ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync((Resolve-Path $OutDir).Path)) ([Windows.Storage.StorageFolder])

foreach($line in [IO.File]::ReadAllLines($ListFile, [Text.Encoding]::UTF8)){
  if(-not $line.Trim()){ continue }
  $parts = $line.Split('|', 2); $id = $parts[0]; $text = $parts[1]
  $src = AwaitOp ($synth.SynthesizeTextToStreamAsync($text)) ([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])
  $file = AwaitOp ($folder.CreateFileAsync("$id.m4a", [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
  $dst = AwaitOp ($file.OpenAsync([Windows.Storage.FileAccessMode]::ReadWrite)) ([Windows.Storage.Streams.IRandomAccessStream])
  $prep = AwaitOp ($transcoder.PrepareStreamTranscodeAsync($src, $dst, $profile)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
  if(-not $prep.CanTranscode){ throw "No se puede transcodificar $id ($($prep.FailureReason))" }
  AwaitActProg ($prep.TranscodeAsync()) ([double])
  $dst.Dispose(); $src.Dispose()
  Write-Host "$id ok"
}
