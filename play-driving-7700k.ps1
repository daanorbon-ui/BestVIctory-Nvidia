# Experimental driving profile: i7-7700K, RTX 3060 12 GB, 16 GB RAM.
param(
    [string]$Exe,
    [ValidateRange(15, 20)][int]$Fps = 20,
    [ValidateRange(1, 16)][int]$TextureFrameMs = 6,
    [switch]$Check,
    [switch]$WarmOnly,
    [switch]$SkipWarm,
    [switch]$StockWorkers,
    [switch]$NoSharedTextureBudget
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$victory = Join-Path $repo 'target\release\victory.exe'
$more = @{
    VICTORY_TEXTURE_FRAME_MS = [string]$TextureFrameMs
    VICTORY_TEXTURE_STAGE_MS = [string]$TextureFrameMs
    VICTORY_TEXTURE_CATCHUP = '0'
    VICTORY_FRAMEGEN = '0'; VICTORY_FRAMEGEN_X = '0'; VICTORY_MFG_X = '0'
    VICTORY_NATIVE_1440P = '0'; VICTORY_RENDER_1080P = '0'
    VICTORY_PORT_CONSTANTS = '1'; VICTORY_TIMER_LOG = '1'
}
if (-not $StockWorkers) {
    $more.VICTORY_THIN_THREADS = '4'; $more.VICTORY_UNDER_THREADS = '2'
    $more.VICTORY_LAND_THREADS = '2'; $more.VICTORY_VIEW_THREADS = '2'
    $more.VICTORY_PIPELINE_WORKERS = '2'
}
if ($NoSharedTextureBudget) { $more.Remove('VICTORY_TEXTURE_FRAME_MS') }
Write-Host "Driving test: Series S, DLSS Quality if installed, FG off, $Fps fps cap"
if ($NoSharedTextureBudget) { Write-Host 'Shared texture budget disabled for comparison.' }
else { Write-Host "Shared retryable texture staging budget: $TextureFrameMs ms/frame (soft limit)." }
Write-Host 'Experimental: performance and visual quality still need an in-game test.'
if ($Check) {
    Write-Host "Release executable present: $(Test-Path -LiteralPath $victory)"
    Write-Host 'Settings:'
    $more.GetEnumerator() | Sort-Object Name | ForEach-Object { Write-Host "$($_.Name)=$($_.Value)" }
    return
}
if (-not $Exe -or -not (Test-Path -LiteralPath $Exe -PathType Leaf)) {
    throw 'Pass -Exe with the full path to your game_scarlett_master.exe.'
}
if (-not (Test-Path -LiteralPath $victory)) {
    throw 'Build the changed code first: cargo build --release --locked -p victory -j 2'
}
$Exe = (Get-Item -LiteralPath $Exe).FullName
$env:VICTORY_GAME_DIR = [IO.Path]::GetDirectoryName($Exe)
Push-Location $repo
try {
    if (-not $SkipWarm) {
        # Re-run incrementally: no global marker that survives shader/driver changes.
        $targets = @()
        foreach ($name in @('shaders.rpf', 'XboxBvhBuilder.dll', 'amd_fidelityfx_upscaler_xbox.dll', 'game_scarlett_master.exe')) {
            $path = Join-Path $env:VICTORY_GAME_DIR $name
            if (Test-Path -LiteralPath $path) { $targets += $path }
        }
        & $victory shaders --jobs 2 @targets
        if ($LASTEXITCODE -ne 0) { throw "Shader prewarm failed: $LASTEXITCODE" }
        & $victory warm --used --jobs 2
        if ($LASTEXITCODE -ne 0) { throw "Pipeline prewarm failed: $LASTEXITCODE" }
    }
    if ($WarmOnly) { return }
    & "$PSScriptRoot\play-foxhound.ps1" -Exe $Exe -SeriesS -Dlss quality -NoFrameGenReady -IgnoreSavedSettings -Fps $Fps -More $more
} finally { Pop-Location }
