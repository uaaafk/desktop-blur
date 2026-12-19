$ErrorActionPreference = 'Stop'

$rc = Get-Command rc.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
if (!$rc) {
    $sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    if (Test-Path -LiteralPath $sdk) {
        $rc = Get-ChildItem -Path (Join-Path $sdk '*\x64\rc.exe') -File |
            Sort-Object { [version]$_.Directory.Parent.Name } -Descending |
            Select-Object -First 1 -ExpandProperty FullName
    }
}
if (!$rc) { throw 'Install the Windows SDK or run this script from Developer PowerShell.' }

Push-Location $PSScriptRoot
try {
    $buildDir = Join-Path $PSScriptRoot 'target\portable'
    New-Item -ItemType Directory -Path $buildDir -Force | Out-Null
    $resource = Join-Path $buildDir 'desktop-blur.res'
    & $rc /nologo /fo $resource desktop-blur.rc
    if ($LASTEXITCODE) { throw "Resource compilation failed with exit code $LASTEXITCODE." }
    cargo rustc --locked --release --features portable --target x86_64-pc-windows-msvc --target-dir $buildDir -- -C target-feature=+crt-static -C "link-arg=$resource"
    if ($LASTEXITCODE) { throw "Portable build failed with exit code $LASTEXITCODE." }
    $releaseDir = Join-Path $buildDir 'x86_64-pc-windows-msvc\release'
    $output = Join-Path $releaseDir 'Desktop Blur.exe'
    Copy-Item -LiteralPath (Join-Path $releaseDir 'desktop-blur.exe') -Destination $output -Force
    Write-Output $output
} finally {
    Pop-Location
}
