function Get-FrameworkFingerprint([string]$Repository) {
    $files = [Collections.Generic.List[IO.FileInfo]]::new()
    foreach ($folder in @('scripts', 'tools', 'tests', 'docs')) {
        Get-ChildItem -LiteralPath (Join-Path $Repository $folder) -Recurse -File | ForEach-Object { $files.Add($_) }
    }
    # Never follow the example/addons repository link.
    Get-ChildItem -LiteralPath (Join-Path $Repository 'example') | Where-Object Name -ne 'addons' | ForEach-Object {
        if ($_.PSIsContainer) { Get-ChildItem -LiteralPath $_.FullName -Recurse -File | ForEach-Object { $files.Add($_) } }
        else { $files.Add($_) }
    }
    Get-ChildItem -LiteralPath $Repository -File | Where-Object {
        $_.Extension -in '.gd', '.tscn', '.cfg', '.svg', '.png', '.obj', '.mtl', '.md' -or $_.Name -eq 'LICENSE'
    } | ForEach-Object { $files.Add($_) }
    $entries = @($files | Where-Object { $_.Name -notlike '*.gd.uid' } | Sort-Object FullName | ForEach-Object {
        [ordered]@{ path = [IO.Path]::GetRelativePath($Repository, $_.FullName).Replace('\', '/'); sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
    })
    $text = ($entries | ForEach-Object { $_.path + ' ' + $_.sha256 }) -join "`n"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $digest = [Convert]::ToHexString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant() }
    finally { $sha.Dispose() }
    return [pscustomobject]@{ digest = $digest; files = $entries }
}
