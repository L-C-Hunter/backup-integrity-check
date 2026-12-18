#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$script = Join-Path (Split-Path $PSScriptRoot) 'BackupIntegrity.ps1'
$engine = (Get-Process -Id $PID).Path
$tempParent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$name = 'backup-check-' + [guid]::NewGuid().ToString('N')
$space = [IO.Path]::Combine($tempParent, $name)

function Assert-Run([int]$Expected, [string[]]$Arguments, [string[]]$Patterns = @()) {
    # In Windows PowerShell a native process writing stderr can raise ErrorRecord.
    $ErrorActionPreference = 'Continue'
    $result = (& $engine -NoProfile -NonInteractive -File $script @Arguments 2>&1 | Out-String)
    $code = $LASTEXITCODE
    if ($code -ne $Expected) { throw "Expected exit $Expected, got $code. $result" }
    foreach ($pattern in $Patterns) {
        if ($result -notmatch $pattern) { throw "Missing expected output '$pattern': $result" }
    }
}

try {
    $root = [IO.Directory]::CreateDirectory((Join-Path $space 'data')).FullName
    $baseline = Join-Path $space 'baseline.json'
    $common = @('-Root', $root, '-Manifest', $baseline)
    Assert-Run 0 (@('-Create') + $common)
    Assert-Run 0 (@('-Verify') + $common)
    Assert-Run 2 (@('-Create') + $common)
    Assert-Run 2 @('-Create', '-Root', $root, '-Manifest', (Join-Path $root 'bad.json'))
    $baseline = Join-Path $space 'second.json'
    $common = @('-Root', $root, '-Manifest', $baseline)
    $sub = [IO.Directory]::CreateDirectory((Join-Path $root 'nested')).FullName
    [IO.File]::WriteAllText((Join-Path $root 'stay.txt'), 'same')
    [IO.File]::WriteAllText((Join-Path $root 'gone.txt'), 'gone')
    [IO.File]::WriteAllText((Join-Path $sub '[data].txt'), 'before')
    Assert-Run 0 (@('-Create') + $common)
    Assert-Run 0 (@('-Verify') + $common) @('OK\s+nested/\[data\]\.txt')
    [IO.File]::WriteAllText((Join-Path $sub '[data].txt'), 'after')
    Remove-Item -LiteralPath (Join-Path $root 'gone.txt')
    [IO.File]::WriteAllText((Join-Path $root 'new.txt'), 'new')
    Assert-Run 1 (@('-Verify') + $common) @('Changed\s+nested/\[data\]\.txt','Missing\s+gone.txt','Unexpected\s+new.txt','OK\s+stay.txt')
    [IO.File]::WriteAllText($baseline, '{not-json')
    Assert-Run 2 (@('-Verify') + $common)
    Write-Output 'All backup integrity smoke tests passed.'
} finally {
    $resolved = [IO.Path]::GetFullPath($space)
    if (((Split-Path $resolved -Parent).TrimEnd('\','/') -eq $tempParent.TrimEnd('\','/')) -and
        ((Split-Path $resolved -Leaf) -ceq $name) -and (Test-Path -LiteralPath $resolved)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
