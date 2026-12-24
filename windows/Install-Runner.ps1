<#
.SYNOPSIS
    Downloads, checksum-verifies, and unpacks the GitHub Actions runner for
    Windows into a slot directory. One slot = one runner identity, the same
    way one container is one runner in the Linux/Docker half of this repo.

.NOTES
    Pinned and checksummed for the same reason as the Linux tarball in the
    Dockerfile: a corrupted or substituted zip should fail loudly, not get
    unpacked and run. Bump -Version and the matching -Sha256Win64/-Sha256WinArm64
    default together; the digests come from the release's own asset list --
        gh api repos/actions/runner/releases/tags/vX.Y.Z --jq '.assets[] | {name,digest}'
    -- not from the release notes body, which does not carry checksums for
    any platform.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$Path,
    [string]$Version = '2.339.1',
    [ValidateSet('x64', 'arm64')] [string]$Arch = 'x64',
    [string]$Sha256Win64   = 'f9db00513c1fd98332b2a58c3a4ddc9598074e90f729f465c71a3057048ec54d',
    [string]$Sha256WinArm64 = '98e8d2782cdd2eb0738d58c721df71dd27bc2fd291c2fc322420d982424f4541',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

if ((Test-Path (Join-Path $Path 'config.cmd')) -and -not $Force) {
    Write-Host "Install-Runner: $Path already has a runner installed, skipping (-Force to reinstall)"
    return
}

$sha256 = if ($Arch -eq 'x64') { $Sha256Win64 } else { $Sha256WinArm64 }
$asset  = "actions-runner-win-$Arch-$Version.zip"
$url    = "https://github.com/actions/runner/releases/download/v$Version/$asset"

New-Item -ItemType Directory -Force -Path $Path | Out-Null
$zipPath = Join-Path $Path $asset

Write-Host "Install-Runner: downloading $url"
Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing

$actual = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash
if ($actual.ToLowerInvariant() -ne $sha256.ToLowerInvariant()) {
    Remove-Item $zipPath -Force
    throw "Install-Runner: SHA256 mismatch for $asset -- expected $sha256, got $actual. Refusing to unpack a runner that does not match its published digest."
}

Write-Host "Install-Runner: checksum OK, unpacking into $Path"
Expand-Archive -Path $zipPath -DestinationPath $Path -Force
Remove-Item $zipPath -Force

Write-Host "Install-Runner: done ($asset -> $Path)"
