# Create the private ops bucket for Batch Operations manifests and reports, if it does not exist.
# Its name is "ops_bucket" from config.json when set, otherwise pta-ops-<account id>.
# Safe to run again. -DryRun only reports what it would do.
param([switch]$DryRun)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ops-bucket.ps1')
$Config = Get-Content (Join-Path $PSScriptRoot '..\..\config.json') -Raw | ConvertFrom-Json
$OpsBucket = Initialize-OpsBucket -Config $Config -DryRun:$DryRun
Write-Host "Ops bucket: $OpsBucket (use this name for OPS_BUCKET in infra/batchops/policy.json)"
