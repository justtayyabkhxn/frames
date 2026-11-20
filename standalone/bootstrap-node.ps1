# First run of frames.cmd on a PC without Frames' portable Node.js: show the banner, fetch Node 24 LTS
# into tools\node (live progress, checksum-verified). Everything else is installed by standalone\install.mjs.
$ErrorActionPreference = 'Stop'
# A failure is one red line (frames.cmd then offers to try again), not PowerShell's error record
trap { Write-Host "   x $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
$root = Split-Path $PSScriptRoot
$tools = Join-Path $root 'tools'

$colors = 'Cyan', 'Cyan', 'Blue', 'Magenta', 'Magenta'
$i = 0
Write-Host ''
Get-Content -LiteralPath (Join-Path $PSScriptRoot 'banner.txt') | ForEach-Object { Write-Host "  $_" -ForegroundColor $colors[[Math]::Min($i++, 4)] }
Write-Host ''
Write-Host '  photos  -  people  -  places   ' -ForegroundColor Green -NoNewline
Write-Host 'your whole library, offline on this PC' -ForegroundColor DarkGray
Write-Host ''
Write-Host '  First-time setup. ' -NoNewline
Write-Host 'Everything is kept inside this Frames folder.' -ForegroundColor DarkGray
Write-Host ''
Write-Host ' == [0] Node.js runtime ==' -ForegroundColor Magenta

New-Item -ItemType Directory -Force $tools | Out-Null
# curl and tar run inside tools with relative names (Windows' tar reads its arguments in the ANSI code page),
# PowerShell cmdlets get full -LiteralPath paths: a Frames folder named like "Frames [1]", or with letters
# outside the ANSI code page, works
Push-Location -LiteralPath $tools
try {
  # The newest Node 24 (LTS) and its checksum, from one small file
  $sums = curl.exe -fsSL https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt
  if ($LASTEXITCODE) { throw 'Could not reach nodejs.org. Check your internet connection.' }
  $line = $sums | Where-Object { $_ -match '  (node-(v24[.0-9]+)-win-x64[.]zip)$' } | Select-Object -First 1
  $null = $line -match '^(\w+)  (node-(v24[.0-9]+)-win-x64[.]zip)$'
  $expected, $zip, $v = $Matches[1], $Matches[2], $Matches[3]
  $file = Join-Path $tools $zip
  Write-Host "   Downloading Node.js $v" -ForegroundColor DarkGray
  curl.exe -fL --progress-bar -o $zip "https://nodejs.org/dist/$v/$zip"
  if ($LASTEXITCODE) { throw 'Node.js download failed. Check your internet connection.' }
  if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected.ToUpper()) {
    Remove-Item -LiteralPath $file
    throw 'Node.js download is corrupt (checksum mismatch). Try again.'
  }
  # Windows' own tar (Git's tar, if first on PATH, can't read drive letters)
  & "$env:SystemRoot\System32\tar.exe" -xf $zip
  if ($LASTEXITCODE) { throw 'Could not unpack Node.js.' }
  Remove-Item -LiteralPath $file
  Rename-Item -LiteralPath (Join-Path $tools "node-$v-win-x64") 'node'
} finally {
  Pop-Location
}
Write-Host "   OK Node.js $v ready" -ForegroundColor Green
