#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Verify')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Create')][switch]$Create,
    [Parameter(Mandatory, ParameterSetName = 'Verify')][switch]$Verify,
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Manifest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Inventory([System.IO.DirectoryInfo]$Directory, [string]$Prefix) {
    foreach ($item in $Directory.EnumerateFileSystemInfos()) {
        $path = $Prefix + $item.Name
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Links and reparse points are not supported: $path"
        }
        if ($item -is [IO.DirectoryInfo]) {
            Get-Inventory $item ($path + '/')
        } else {
            $stream = $item.OpenRead()
            $sha = [Security.Cryptography.SHA256]::Create()
            try {
                $sum = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '').ToLowerInvariant()
                [pscustomobject]@{ path = $path; sha256 = $sum }
            } finally {
                $sha.Dispose()
                $stream.Dispose()
            }
        }
    }
}

try {
    $directory = Get-Item -LiteralPath $Root -Force
    if ($directory -isnot [IO.DirectoryInfo] -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Root must be a directory, not a link.'
    }
    $manifestPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Manifest)
    $sep = [IO.Path]::DirectorySeparatorChar
    $rootPrefix = $directory.FullName.TrimEnd($sep) + $sep
    if ($manifestPath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Keep the manifest outside the data directory.'
    }
    $inventory = @(Get-Inventory $directory '' | Sort-Object path)
    if ($Create) {
        $json = [ordered]@{ version = 1; algorithm = 'SHA256'; files = $inventory } | ConvertTo-Json -Depth 5
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream = [IO.File]::Open($manifestPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
        Write-Output "Created manifest for $($inventory.Count) files."
        exit 0
    }

    $baseline = [IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json
    if ($baseline.version -ne 1 -or $baseline.algorithm -cne 'SHA256' -or $baseline.files -isnot [array]) {
        throw 'Unsupported manifest format.'
    }
    # Compare to discovered paths only. Never open a path supplied by the manifest.
    $expected = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($file in $baseline.files) {
        if ($file.path -isnot [string] -or [string]::IsNullOrEmpty($file.path) -or
            $file.path -match '(^|/)(\.{1,2}|)(/|$)' -or $file.sha256 -notmatch '^[0-9a-fA-F]{64}$') {
            throw 'Invalid manifest entry.'
        }
        $expected.Add($file.path, $file.sha256)
    }
    $different = $false
    foreach ($file in $inventory) {
        if (!$expected.ContainsKey($file.path)) {
            $status = 'Unexpected'
        } elseif ($expected[$file.path] -ne $file.sha256) {
            $status = 'Changed'
        } else {
            $status = 'OK'
        }
        [void]$expected.Remove($file.path)
        if ($status -ne 'OK') { $different = $true }
        Write-Output ("{0}`t{1}" -f $status, $file.path)
    }
    foreach ($path in ($expected.Keys | Sort-Object)) {
        $different = $true
        Write-Output ("Missing`t{0}" -f $path)
    }
    if ($different) { exit 1 }
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 2
}
