# setup-v1.ps1 — OpenMix v1.0 Bootstrapper & Cleanup Utility
$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "  ╔══════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "  ║         OpenMix v1.0 — Project Setup             ║" -ForegroundColor Cyan
Write-Host "  ╚══════════════════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host ""

# 1. Clean up stray duplicate & starter template files
$strayFiles = @(
    "src/audio.rs",
    "src/assets/javascript.svg",
    "src/assets/tauri.svg"
)
foreach ($f in $strayFiles) {
    if (Test-Path $f) {
        Remove-Item $f -Force
        Write-Host "  [CLEAN] Removed stray file: $f" -ForegroundColor Yellow
    }
}

# 2. Verify toolchains
foreach ($cmd in @("node", "npm", "cargo")) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
        Write-Host "  [ERROR] Missing required command: $cmd" -ForegroundColor Red
        exit 1
    }
}
Write-Host "  [OK] Node $(node -v) | Cargo $(cargo --version)" -ForegroundColor Green

# 3. Install frontend dependencies
Write-Host "  [NPM] Checking frontend packages..." -ForegroundColor Cyan
npm install

Write-Host ""
Write-Host "  Select an action:" -ForegroundColor White
Write-Host "    [1] Launch OpenMix v1.0 in Live Dev Mode (npm run tauri dev)" -ForegroundColor Green
Write-Host "    [2] Build Production Windows Installer   (npm run tauri build)" -ForegroundColor Magenta
Write-Host "    [3] Run Rust Cargo Check Only            (cargo check)" -ForegroundColor Gray
Write-Host ""
$choice = Read-Host "  Enter 1, 2, or 3"

switch ($choice) {
    "1" { npm run tauri dev }
    "2" { npm run tauri build }
    "3" { Push-Location src-tauri; cargo check; Pop-Location }
    default { Write-Host "  Setup complete! Run 'npm run tauri dev' anytime." -ForegroundColor Cyan }
}