<#
.SYNOPSIS
    Publish USTC: BREACH local Git repository to GitHub and optionally push a release tag.
.DESCRIPTION
    Supports PowerShell 5.1+. Uses GitHub CLI (`gh`) when authenticated, or a custom `-RemoteUrl`.
    Pushes `master` (or current branch) to `origin` and optionally creates/pushes a `v*.*.*` tag
    to trigger `.github/workflows/release.yml`.
.EXAMPLE
    .\tools\publish_github.ps1 -RepoName "USTC-Breach" -Tag "v4.0.0"
.EXAMPLE
    .\tools\publish_github.ps1 -RemoteUrl "https://github.com/<user>/USTC-Breach.git" -Tag "v4.0.0"
#>

param(
    [string]$RepoName = "USTC-Breach",
    [ValidateSet("public", "private")]
    [string]$Visibility = "public",
    [string]$RemoteUrl = "",
    [string]$Tag = "",
    [switch]$AllowDirty,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Invoke-Step {
    param([string]$Display, [scriptblock]$Action)
    Write-Host ">> $Display" -ForegroundColor Cyan
    if ($DryRun) {
        Write-Host "   [DryRun] skipped execution" -ForegroundColor DarkGray
        return
    }
    & $Action
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $repoRoot

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "git is not installed or not in PATH."
}

$branch = ("$((git rev-parse --abbrev-ref HEAD) -join '')").Trim()
if (-not $branch -or $branch -eq "HEAD") {
    throw "Repository is in detached HEAD state. Checkout master/main before publishing."
}

$statusLines = @(git status --porcelain)
if ($statusLines.Count -gt 0 -and -not $AllowDirty) {
    Write-Host "Working tree has uncommitted changes:" -ForegroundColor Yellow
    $statusLines | ForEach-Object { Write-Host "  $_" }
    throw "Commit your changes first (or re-run with -AllowDirty)."
}

$existingOrigin = ""
try {
    $existingOrigin = ("$((git remote get-url origin 2>$null) -join '')").Trim()
} catch {
    $existingOrigin = ""
}

if ($existingOrigin -ne "") {
    Write-Host "Using existing remote 'origin': $existingOrigin" -ForegroundColor Green
} elseif ($RemoteUrl -ne "") {
    Invoke-Step "git remote add origin $RemoteUrl" {
        git remote add origin $RemoteUrl
        if ($LASTEXITCODE -ne 0) { throw "Failed to add remote origin." }
    }
    $existingOrigin = $RemoteUrl
} else {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        throw "No 'origin' remote configured and 'gh' CLI not found. Pass -RemoteUrl <url> or install GitHub CLI."
    }

    Write-Host "Checking GitHub CLI authentication..." -ForegroundColor Cyan
    $ghExit = 1
    $oldEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        & gh auth status *> $null
        $ghExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $oldEap
    }
    if ($ghExit -ne 0) {
        Write-Host ""
        Write-Host "GitHub CLI is not authenticated yet." -ForegroundColor Yellow
        Write-Host "Run one of the following, then re-run this script:" -ForegroundColor Yellow
        Write-Host "  1) gh auth login -h github.com -p https -w" -ForegroundColor White
        Write-Host "  2) Or create an empty repo on github.com and run:" -ForegroundColor White
        Write-Host "     .\tools\publish_github.ps1 -RemoteUrl https://github.com/<your-name>/$RepoName.git" -ForegroundColor White
        exit 1
    }

    $visFlag = if ($Visibility -eq "private") { "--private" } else { "--public" }
    Invoke-Step "gh repo create $RepoName $visFlag --source=. --remote=origin" {
        gh repo create $RepoName $visFlag --source=. --remote=origin
        if ($LASTEXITCODE -ne 0) { throw "gh repo create failed." }
    }
    if (-not $DryRun) {
        $existingOrigin = (git remote get-url origin).Trim()
    }
}

Invoke-Step "git push -u origin $branch" {
    git push -u origin $branch
    if ($LASTEXITCODE -ne 0) { throw "git push failed." }
}

if ($Tag -ne "") {
    if ($Tag -notmatch '^v\d+\.\d+\.\d+$') {
        throw "Release tag '$Tag' must match vX.Y.Z (e.g. v4.0.0) to trigger .github/workflows/release.yml."
    }
    $tagExists = ("$((git tag --list $Tag) -join '')").Trim()
    if ($tagExists -eq "") {
        Invoke-Step "git tag -a $Tag -m 'Release $Tag'" {
            git tag -a $Tag -m "Release $Tag"
            if ($LASTEXITCODE -ne 0) { throw "git tag failed." }
        }
    } else {
        Write-Host "Tag '$Tag' already exists locally; pushing it to origin." -ForegroundColor Yellow
    }

    Invoke-Step "git push origin $Tag" {
        git push origin $Tag
        if ($LASTEXITCODE -ne 0) { throw "git push origin $Tag failed." }
    }
}

Write-Host ""
Write-Host "Publish complete!" -ForegroundColor Green
if ($existingOrigin -ne "") {
    $webUrl = $existingOrigin -replace '\.git$', ''
    Write-Host "  Repository : $webUrl"
    Write-Host "  Actions CI : $webUrl/actions"
    Write-Host "  Releases   : $webUrl/releases"
}
