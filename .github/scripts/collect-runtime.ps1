$ErrorActionPreference = 'Stop'
$bin = (Resolve-Path 'build/bin').Path
$search = @($bin)
$search += ($env:PATH -split ';' | Where-Object { $_ -and (Test-Path $_ -PathType Container) })
$search += @(
  'C:\Program Files\Git\mingw64\bin',
  'C:\Program Files\Git\usr\bin',
  'C:\Program Files\OpenSSL\bin',
  'C:\Program Files\OpenSSL-Win64\bin',
  'C:\Strawberry\c\bin',
  'C:\vcpkg\installed\x64-windows\bin',
  'C:\msys64\mingw64\bin'
)
if ($env:VCToolsRedistDir) {
  $search += Get-ChildItem "$env:VCToolsRedistDir\x64" -Directory -ErrorAction SilentlyContinue |
    ForEach-Object { $_.FullName }
}
$search = @($search | Where-Object { (Test-Path $_ -PathType Container) -and !$_.StartsWith($env:WINDIR, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -Unique)
$queue = [System.Collections.Generic.Queue[string]]::new()
$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$queue.Enqueue("$bin\aseprite.exe")
while ($queue.Count -gt 0) {
  $file = $queue.Dequeue()
  if (!$seen.Add((Split-Path $file -Leaf))) { continue }
  $deps = & dumpbin /nologo /dependents $file
  if ($LASTEXITCODE -ne 0) { throw "dumpbin failed: $file" }
  foreach ($line in $deps) {
    if ($line -notmatch '^\s*([\w.+-]+\.dll)\s*$') { continue }
    $name = $Matches[1]
    if ($name -match '^(api-ms-|ext-ms-)') { continue }
    $dest = Join-Path $bin $name
    if (Test-Path $dest) { $queue.Enqueue($dest); continue }
    $found = $null
    foreach ($dir in $search) {
      $candidate = Join-Path $dir $name
      if (Test-Path $candidate -PathType Leaf) { $found = $candidate; break }
    }
    if (!$found -and (Test-Path "$env:WINDIR\System32\$name") -and
        $name -notmatch '^(libcrypto|libssl|vcruntime|msvcp|concrt)') { continue }
    if (!$found -and (Test-Path "$env:WINDIR\System32\$name") -and
        $name -match '^(vcruntime|msvcp|concrt)') {
      $found = "$env:WINDIR\System32\$name"
    }
    if (!$found) { throw "Missing runtime dependency: $name (required by $file)" }
    Write-Host "Bundling $name from $found"
    Copy-Item $found $dest
    $queue.Enqueue($dest)
  }
}
