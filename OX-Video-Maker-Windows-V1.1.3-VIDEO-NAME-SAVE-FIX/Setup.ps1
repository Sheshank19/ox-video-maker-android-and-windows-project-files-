$ErrorActionPreference='Stop'
$Root=Split-Path -Parent $MyInvocation.MyCommand.Path
$Tools=Join-Path $Root 'tools';$Config=Join-Path $Root 'config';New-Item -ItemType Directory -Force $Tools,$Config|Out-Null
function Say($m){Write-Host "[OX Video Maker] $m" -ForegroundColor Cyan}
function Find-Python {
  try{$x=& py -3.13 -c "import sys;print(sys.executable)" 2>$null;if($LASTEXITCODE -eq 0 -and (Test-Path $x.Trim())){return $x.Trim()}}catch{}
  foreach($p in @("$env:LOCALAPPDATA\Programs\Python\Python313\python.exe","$env:LOCALAPPDATA\Programs\Python\Python314\python.exe")){if(Test-Path $p){return $p}}
  $c=Get-Command python.exe -ErrorAction SilentlyContinue;if($c -and $c.Source -notlike '*WindowsApps*'){return $c.Source}
  return $null
}
$python=Find-Python
if(-not $python){
  Say 'Python runtime is missing. Installing it automatically...'
  if(-not (Get-Command winget.exe -ErrorAction SilentlyContinue)){throw 'Windows Package Manager (winget) is required for first-time setup.'}
  & winget install --id Python.Python.3.13 -e --accept-package-agreements --accept-source-agreements --silent
  if($LASTEXITCODE -ne 0){throw 'Python automatic installation failed.'}
  Start-Sleep 2;$python=Find-Python
  if(-not $python){throw 'Python was installed but could not be located. Restart Windows and run this file again.'}
}
Set-Content -Encoding ASCII (Join-Path $Config 'python_path.txt') $python
Say "Python ready: $python"

$ff=Join-Path $Tools 'ffmpeg.exe';$fp=Join-Path $Tools 'ffprobe.exe'
if(-not (Test-Path $ff) -or -not (Test-Path $fp)){
  $fc=Get-Command ffmpeg.exe -ErrorAction SilentlyContinue;$pc=Get-Command ffprobe.exe -ErrorAction SilentlyContinue
  if($fc -and $pc){Copy-Item -Force $fc.Source $ff;Copy-Item -Force $pc.Source $fp}
}
if(-not (Test-Path $ff) -or -not (Test-Path $fp)){
  Say 'FFmpeg is missing. Installing it automatically...'
  if(-not (Get-Command winget.exe -ErrorAction SilentlyContinue)){throw 'Windows Package Manager (winget) is required for first-time setup.'}
  & winget install --id Gyan.FFmpeg -e --accept-package-agreements --accept-source-agreements --silent
  if($LASTEXITCODE -ne 0){ & winget install --id Gyan.FFmpeg.Essentials -e --accept-package-agreements --accept-source-agreements --silent }
  Start-Sleep 2
  $found=$null
  foreach($base in @("$env:LOCALAPPDATA\Microsoft\WinGet\Packages","$env:ProgramFiles")){
    if(Test-Path $base){$candidate=Get-ChildItem $base -Filter ffmpeg.exe -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1;if($candidate){$found=$candidate;break}}
  }
  if($found){$bin=$found.Directory.FullName;$probe=Join-Path $bin 'ffprobe.exe';Copy-Item -Force $found.FullName $ff;if(Test-Path $probe){Copy-Item -Force $probe $fp}}
}
if(-not (Test-Path $ff) -or -not (Test-Path $fp)){throw 'FFmpeg installation finished, but ffmpeg.exe/ffprobe.exe could not be located. Restart Windows and run OX Video Maker.bat again.'}
Say 'FFmpeg ready.'
Say 'Setup complete.'
