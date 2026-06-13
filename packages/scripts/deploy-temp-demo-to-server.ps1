<#
Deploy script: copy built artifacts from packages/temp-demo to packages/server,
backup old server static files, copy configuration templates, add start-dir guard
to server.js and set basic ACLs.

Run from repository root:
  powershell -ExecutionPolicy Bypass -File .\packages\scripts\deploy-temp-demo-to-server.ps1

#>

param(
  [switch]$NoBackup
)

try {
  $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
  $packagesDir = Resolve-Path (Join-Path $scriptDir '..')
  $tempDir = Join-Path $packagesDir 'temp-demo'
  $serverDir = Join-Path $packagesDir 'server'

  if (-not (Test-Path $tempDir)) { throw "Missing temp-demo at $tempDir" }
  if (-not (Test-Path $serverDir)) { throw "Missing server at $serverDir" }

  $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
  $backupDir = Join-Path $serverDir ("backup_deploy_$timestamp")

  if (-not $NoBackup) {
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    if (Test-Path (Join-Path $serverDir 'dist')) {
      Copy-Item -Path (Join-Path $serverDir 'dist') -Destination $backupDir -Recurse -Force
    }
    if (Test-Path (Join-Path $serverDir 'public')) {
      Copy-Item -Path (Join-Path $serverDir 'public') -Destination $backupDir -Recurse -Force
    }
    $templatesToBackup = @('vue.config.js','babel.config.js','.eslintrc.js','.gitignore','README.md')
    foreach ($t in $templatesToBackup) {
      $f = Join-Path $serverDir $t
      if (Test-Path $f) { Copy-Item -Path $f -Destination $backupDir -Force }
    }
    Write-Output "Backup saved to: $backupDir"
  }

  Write-Output "Cleaning old static resources..."
  Remove-Item -Path (Join-Path $serverDir 'dist') -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -Path (Join-Path $serverDir 'public') -Recurse -Force -ErrorAction SilentlyContinue

  Write-Output "Copying dist -> server/dist"
  New-Item -ItemType Directory -Path (Join-Path $serverDir 'dist') -Force | Out-Null
  Copy-Item -Path (Join-Path $tempDir 'dist\*') -Destination (Join-Path $serverDir 'dist') -Recurse -Force

  Write-Output "Copying config templates if present"
  $templates = @('vue.config.js','babel.config.js','.eslintrc.js','.gitignore','README.md')
  foreach ($t in $templates) {
    $src = Join-Path $tempDir $t
    if (Test-Path $src) {
      Copy-Item -Path $src -Destination $serverDir -Recurse -Force
      Write-Output "  Copied: $t"
    }
  }

  # Inject start-dir guard into server.js if not present
  $serverJs = Join-Path $serverDir 'server.js'
  if (Test-Path $serverJs) {
    $content = Get-Content $serverJs -Raw
    if ($content -notmatch 'Please start the service from packages/server') {
      $guardLines = @(
        "if (process.cwd() !== __dirname) {",
        "  console.error('Please start the service from packages/server:', __dirname);",
        "  process.exit(1);",
        "}",
        ""
      )
      $guard = ($guardLines -join "`r`n") + "`r`n"
      Set-Content -Path $serverJs -Value ($guard + $content) -Force
      Write-Output "Added start-dir guard to server.js"
    } else {
      Write-Output "server.js already contains start-dir guard"
    }
  }

  Write-Output "Setting ACLs: grant current user Full, Users Read+Execute (recursive)"
  $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
  try {
    icacls $serverDir /grant "$($currentUser):(OI)(CI)F" /T | Out-Null
    icacls $serverDir /grant "Users:(OI)(CI)RX" /T | Out-Null
    Write-Output "ACLs set: $currentUser (Full), Users (RX)"
  } catch {
    Write-Warning "Failed to set ACLs: $_"
  }

  Write-Output "Deployment complete. Start service from: $serverDir (e.g. 'npm start' or 'node server.js')"
} catch {
  Write-Error "Deployment failed: $_"
  exit 1
}
