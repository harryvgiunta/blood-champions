#Requires -RunAsAdministrator
param(
    [ValidateRange(1024, 65535)][int]$Port = 7777,
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'

$ruleName = "BloodChampions-Tailscale-UDP$Port"
$legacyRule = "IronwoodArena-Git-Tailscale-UDP$Port"

if ($Remove) {
    foreach ($name in @($ruleName, $legacyRule)) {
        if (Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue) {
            Remove-NetFirewallRule -Name $name
            Write-Host "Removed firewall rule $name."
        }
    }
    exit 0
}

# Detect exported executable next to this script first, then GODOT_PATH, then pinned repo runtime.
$candidates = @(
    (Join-Path $PSScriptRoot 'Blood Champions.exe'),
    $env:GODOT_PATH,
    (Join-Path $PSScriptRoot '.runtime\godot\Godot_v4.7.2-stable_win64.exe'),
    (Join-Path $PSScriptRoot '.runtime\godot\Godot_v4.7.2-stable_win64_console.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

if (-not $candidates) {
    throw "Could not find 'Blood Champions.exe' or Godot runtime next to this script. Run Setup.cmd first or place this script beside Blood Champions.exe."
}
$engine = (Resolve-Path -LiteralPath $candidates[0]).Path

# Match Tailscale adapter by description or name (handles 'Tailscale', 'Tailscale 2', localized aliases).
$tsAdapter = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
    $_.InterfaceDescription -like '*Tailscale*' -or $_.Name -like '*Tailscale*'
} | Sort-Object -Property @{Expression = { $_.Status -eq 'Up' }; Descending = $true} | Select-Object -First 1

if (-not $tsAdapter) {
    throw 'Start Tailscale first. No Tailscale network adapter was found.'
}
$ifaceAlias = $tsAdapter.Name

# Warn about (and offer to disable) conflicting Windows Firewall inbound Block rules for this executable.
$blockRules = Get-NetFirewallRule -Direction Inbound -Action Block -Enabled True -ErrorAction SilentlyContinue | Where-Object {
    $appFilter = $_ | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
    $appFilter -and $appFilter.Program -and ($appFilter.Program -ieq $engine)
}
if ($blockRules) {
    Write-Warning "Found $($blockRules.Count) Windows Firewall inbound BLOCK rule(s) targeting '$engine' (these override Allow rules)."
    foreach ($br in $blockRules) {
        Disable-NetFirewallRule -Name $br.Name
        Write-Host "  Disabled conflicting block rule: $($br.DisplayName) ($($br.Name))"
    }
}

# Remove stale legacy rule if present.
if (Get-NetFirewallRule -Name $legacyRule -ErrorAction SilentlyContinue) {
    Remove-NetFirewallRule -Name $legacyRule
}

# Allow both Tailscale IPv4 CGNAT (100.64.0.0/10) and Tailscale IPv6 ULA (fd7a:115c:a1e0::/48).
$remoteSubnets = @('100.64.0.0/10', 'fd7a:115c:a1e0::/48')
if (Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue) {
    Set-NetFirewallRule -Name $ruleName -DisplayName "Blood Champions - Tailscale UDP $Port" `
        -Enabled True -Direction Inbound -Action Allow -Profile Any `
        -Program $engine -Protocol UDP -LocalPort $Port -InterfaceAlias $ifaceAlias -RemoteAddress $remoteSubnets
} else {
    New-NetFirewallRule -Name $ruleName -DisplayName "Blood Champions - Tailscale UDP $Port" `
        -Enabled True -Direction Inbound -Action Allow -Profile Any -Program $engine `
        -Protocol UDP -LocalPort $Port -InterfaceAlias $ifaceAlias -RemoteAddress $remoteSubnets | Out-Null
}

Write-Host ""
Write-Host "Allowed Blood Champions ($engine) on UDP $Port through Tailscale adapter '$ifaceAlias'." -ForegroundColor Green

$tsIps = Get-NetIPAddress -InterfaceAlias $ifaceAlias -ErrorAction SilentlyContinue | Where-Object {
    ($_.AddressFamily -eq 'IPv4' -and $_.IPAddress -like '100.*') -or
    ($_.AddressFamily -eq 'IPv6' -and $_.IPAddress -like 'fd7a:115c:a1e0:*')
}
foreach ($ip in $tsIps) {
    if ($ip.AddressFamily -eq 'IPv4') {
        Write-Host "  Friends can join at: $($ip.IPAddress):$Port" -ForegroundColor Cyan
    } else {
        Write-Host "  IPv6 join address:   [$($ip.IPAddress)]:$Port" -ForegroundColor DarkCyan
    }
}
Write-Host "Undo anytime: powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Port $Port -Remove"
