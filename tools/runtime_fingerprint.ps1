function Get-RuntimeFingerprint([string]$Repository) {
    . (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
    $source = Get-FrameworkFingerprint $Repository
    $entries = @($source.files | Where-Object {
        ($_.path -match '^(scripts/|example/)' -and $_.path -notmatch '\.md$') -or $_.path -in @('plugin.cfg', 'light_probe.tscn', 'octa.obj', 'octa.mtl')
    })
    $lines = ($entries | ForEach-Object { $_.path + ' ' + $_.sha256 }) -join "`n"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $digest = [Convert]::ToHexString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($lines))).ToLowerInvariant() }
    finally { $sha.Dispose() }
    return [pscustomobject]@{ digest = $digest; files = $entries }
}
