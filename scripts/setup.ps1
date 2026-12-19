<#
.SYNOPSIS
    One-time setup for a new developer: checks tools, restores dependencies and creates the local database.
.EXAMPLE
    ./scripts/setup.ps1
#>
. "$PSScriptRoot/_common.ps1"

Invoke-Step 'Checking required tools' {
    foreach ($tool in 'dotnet', 'flutter', 'git') {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "'$tool' was not found on PATH. See docs/setup.md (Prerequisites)."
        }
    }
    $sdks = dotnet --list-sdks
    if (-not ($sdks -match '^10\.')) {
        throw '.NET 10 SDK is required. See docs/setup.md.'
    }
    # The default connection uses LocalDB; skip the check when another SQL Server is configured.
    if (-not $env:ConnectionStrings__Database -and -not (Get-Command sqllocaldb -ErrorAction SilentlyContinue)) {
        throw "SQL Server LocalDB was not found ('sqllocaldb'). Install it, or set ConnectionStrings__Database. See docs/setup.md (Prerequisites)."
    }
}

Invoke-Step 'Restoring backend packages and tools' {
    Push-Location $BackendRoot
    try { dotnet tool restore; dotnet restore } finally { Pop-Location }
}

Invoke-Step 'Ensuring a local JWT signing key (stored in user-secrets, never in the repo)' {
    $existing = dotnet user-secrets list --project $ApiProject 2>$null | Select-String -SimpleMatch 'Jwt:SigningKey'
    if (-not $existing) {
        $bytes = New-Object byte[] 48
        # Create().GetBytes works in Windows PowerShell 5.1 (.NET Framework) and PowerShell 7; ::Fill only in 7.
        $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $generator.GetBytes($bytes) } finally { $generator.Dispose() }
        $key = [Convert]::ToBase64String($bytes)
        dotnet user-secrets set 'Jwt:SigningKey' $key --project $ApiProject | Out-Null
        Write-Host '    Created a new random development signing key.'
    }
    else {
        Write-Host '    Signing key already configured.'
    }
}

Invoke-Step 'Creating/updating the local database (migrations + reference data)' {
    Invoke-Ef @('database', 'update')
}

Invoke-Step 'Fetching Flutter packages and generating localizations' {
    Push-Location $MobileRoot
    try { flutter pub get } finally { Pop-Location }
}

Write-Host "`nSetup complete. Next: ./scripts/run-api.ps1, then run the app (docs/setup.md)." -ForegroundColor Green
