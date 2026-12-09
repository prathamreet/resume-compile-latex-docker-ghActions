<#
.SYNOPSIS
    Scan latex/ and compile LaTeX documents inside an isolated lightweight Docker container.

.DESCRIPTION
    Builds (or reuses) a lightweight Debian Bookworm Slim + TinyTeX-1 Docker image
    configured in docker/, mounts latex/ and assets/ read-only, compiles root .tex
    files (containing \documentclass) with latexmk, stores intermediate build files
    in artifacts/, and copies final compiled PDFs to output/.

.PARAMETER Target
    Optional specific .tex file to compile (relative to latex/ or filename).

.PARAMETER Engine
    TeX engine to use: auto (default, reads `% !TEX program = ...` or uses pdflatex),
    pdflatex, xelatex, or lualatex.

.PARAMETER Rebuild
    Force rebuilding the Docker image from scratch (--no-cache).

.PARAMETER Clean
    Clean artifacts/ and output/ (preserving .gitkeep) before compiling.

.PARAMETER CleanOnly
    Clean artifacts/ and output/ (preserving .gitkeep) and exit.

.PARAMETER NoBuild
    Skip building/updating the Docker image (requires the image to already exist).

.PARAMETER Help
    Display detailed usage information.

.EXAMPLE
    .\build.ps1
    Compiles all root .tex documents found in latex\.

.EXAMPLE
    .\build.ps1 ats-resume.tex
    Compiles only latex\ats-resume.tex into output\ats-resume.pdf.

.EXAMPLE
    .\build.ps1 -Engine xelatex -Clean
    Cleans previous outputs and compiles all root documents using xelatex.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Target = "",

    [ValidateSet("auto", "pdflatex", "xelatex", "lualatex")]
    [string]$Engine = "auto",

    [switch]$Rebuild,
    [switch]$Clean,
    [switch]$CleanOnly,
    [switch]$NoBuild,
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($Help) {
    Get-Help $MyInvocation.MyCommand.Path -Detailed
    exit 0
}

$ScriptDir    = $PSScriptRoot
$ImageName    = if ($env:DOCKER_LATEX_IMAGE) { $env:DOCKER_LATEX_IMAGE } else { "docker-latex:latest" }

$DockerDir    = Join-Path $ScriptDir "docker"
$LatexDir     = Join-Path $ScriptDir "latex"
$AssetsDir    = Join-Path $ScriptDir "assets"
$ArtifactsDir = Join-Path $ScriptDir "artifacts"
$OutputDir    = Join-Path $ScriptDir "output"

function Clear-DirectoryKeepGitkeep {
    param([string]$Path)
    if (Test-Path -LiteralPath $Path) {
        Get-ChildItem -LiteralPath $Path -Force |
            Where-Object { $_.Name -ne ".gitkeep" } |
            Remove-Item -Recurse -Force
    }
}

function Test-DockerReady {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $null = & docker info 2>$null
        return ($LASTEXITCODE -eq 0)
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Get-DockerConfigHash {
    param([string[]]$FilePaths)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = New-Object System.IO.MemoryStream
    try {
        foreach ($filePath in $FilePaths) {
            $bytes = [System.IO.File]::ReadAllBytes($filePath)
            $stream.Write($bytes, 0, $bytes.Length)
        }
        $stream.Position = 0
        $hashBytes = $sha.ComputeHash($stream)
        return ([System.BitConverter]::ToString($hashBytes) -replace "-", "").ToLowerInvariant()
    } finally {
        $stream.Dispose()
        $sha.Dispose()
    }
}

function Get-ImageHashLabel {
    param([string]$Image)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = & docker image inspect --format '{{index .Config.Labels "latex.config.hash"}}' $Image 2>$null
        if ($LASTEXITCODE -ne 0) {
            return $null
        }
        return ($out | Out-String).Trim()
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Build-DockerImageIfNeeded {
    $configHash = Get-DockerConfigHash -FilePaths @(
        (Join-Path $DockerDir "Dockerfile"),
        (Join-Path $DockerDir "packages.txt"),
        (Join-Path $DockerDir "entrypoint.sh")
    )

    $existingLabel = Get-ImageHashLabel -Image $ImageName
    $imageExists   = ($null -ne $existingLabel)

    if (-not $imageExists) {
        if (-not (Test-DockerReady)) {
            Write-Error "Docker daemon is not running. Please start Docker Desktop and try again."
            exit 1
        }
    }

    if ($NoBuild) {
        if (-not $imageExists) {
            Write-Error "Docker image '$ImageName' not found and -NoBuild was specified."
            exit 1
        }
        return
    }

    $needBuild = $false
    $buildArgs = @("build", "--label", "latex.config.hash=$configHash", "-t", $ImageName)

    if ($Rebuild) {
        Write-Host "[docker] Rebuilding image '$ImageName' (--no-cache)..."
        $buildArgs += "--no-cache"
        $needBuild = $true
    } elseif (-not $imageExists -or $existingLabel -ne $configHash) {
        Write-Host "[docker] Building lightweight TinyTeX image '$ImageName'..."
        $needBuild = $true
    } else {
        Write-Host "[docker] Image '$ImageName' is up to date."
    }

    if (-not $needBuild) {
        return
    }

    $buildArgs += $DockerDir
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & docker @buildArgs | Out-Host
        $buildExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }

    if ($buildExit -ne 0) {
        Write-Error "Docker image build failed with exit code $buildExit."
        exit $buildExit
    }
}

function Invoke-LatexContainer {
    Write-Host "[run] Compiling LaTeX documents from latex\..."

    $runArgs = @(
        "run", "--rm",
        "-v", "${LatexDir}:/workspace/latex:ro",
        "-v", "${AssetsDir}:/workspace/assets:ro",
        "-v", "${ArtifactsDir}:/workspace/artifacts",
        "-v", "${OutputDir}:/workspace/output",
        $ImageName,
        "--engine", $Engine
    )
    if (-not [string]::IsNullOrWhiteSpace($Target)) {
        $runArgs += @("--target", $Target)
    }

    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & docker @runArgs | Out-Host
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
}

foreach ($dir in @($LatexDir, $AssetsDir, $ArtifactsDir, $OutputDir)) {
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

if ($Clean -or $CleanOnly) {
    Write-Host "[clean] Cleaning artifacts\ and output\ (preserving .gitkeep)..."
    Clear-DirectoryKeepGitkeep -Path $ArtifactsDir
    Clear-DirectoryKeepGitkeep -Path $OutputDir
    if ($CleanOnly) {
        exit 0
    }
}

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Error "The 'docker' command was not found. Please install Docker Desktop and try again."
    exit 1
}

$TexFiles = @(Get-ChildItem -LiteralPath $LatexDir -Filter "*.tex" -File -Recurse -ErrorAction SilentlyContinue)
if ($TexFiles.Count -eq 0 -and -not $Rebuild) {
    Write-Warning "No .tex files found in latex\. Add a .tex file (e.g., latex\my-resume.tex) and re-run."
    exit 0
}

Build-DockerImageIfNeeded

if ($TexFiles.Count -eq 0) {
    Write-Warning "Image built, but no .tex files found in latex\."
    exit 0
}

$exitCode = Invoke-LatexContainer
$stopwatch.Stop()
if ($exitCode -eq 0) {
    Write-Host ("[done] Completed in {0:N1}s" -f $stopwatch.Elapsed.TotalSeconds)
}
exit $exitCode
