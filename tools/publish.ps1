# Makes pack.json from the Maxed profile, shows what changed, and pushes it once you say yes.
# The profile is only read. Run Publish.cmd, or: publish.ps1 [-Notes "what is new"] [-BuildOnly]
param([string]$Notes = '', [switch]$BuildOnly, [string]$ProfileDir, [string]$Tag)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$root = Split-Path $PSScriptRoot; $utf8 = New-Object Text.UTF8Encoding $false
$cfg = [IO.File]::ReadAllText("$PSScriptRoot\pack.config.json", $utf8) | ConvertFrom-Json
$exe = "$env:LOCALAPPDATA\Programs\Horizon Launcher\horizon-launcher.exe"
$instance = (& $exe instance list --json | Out-String | ConvertFrom-Json) | ForEach-Object { $_ } | Where-Object { $_.id -eq $cfg.profile }
if (-not $ProfileDir) { $ProfileDir = $instance.home }
if (-not $Tag) { $Tag = $instance.version }
if (-not $ProfileDir -or -not $Tag) { throw "No Horizon profile called $($cfg.profile)." }

# Horizon withdraws old builds, often within a day or two. Friends then get the newest one it offers.
$offered = @(& $exe versions --json | Out-String | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.available_here })
if (-not $offered) { throw 'Horizon offers no build to download right now. Check your internet connection.' }
if (@($offered.tag) -notcontains $Tag) {
    $newest = (@($offered | Where-Object { -not $_.prerelease }) + $offered)[0].tag
    Write-Host "Maxed plays $Tag, which Horizon no longer offers. The pack will use $newest. Try your mods on it before publishing." -ForegroundColor Yellow
    $Tag = $newest
}
function Lines($name) { $p = Join-Path $ProfileDir $name; if (Test-Path -LiteralPath $p) { [IO.File]::ReadAllLines($p, $utf8) } }
function Pick($name, $keys, $fixed) {
    $o = [ordered]@{}
    foreach ($l in Lines $name) { $i = $l.IndexOf(':'); if ($i -gt 0 -and $keys -contains $l.Substring(0, $i)) { $o[$l.Substring(0, $i)] = $l.Substring($i + 1) } }
    foreach ($p in $fixed.PSObject.Properties) { $o[$p.Name] = $p.Value }
    $o
}
function Sha($path, $kind) { (Get-FileHash -LiteralPath $path -Algorithm $kind).Hash.ToLowerInvariant() }

$client = New-Object Net.WebClient
$index = $utf8.GetString($client.DownloadData('https://horizon-rust.github.io/horizon-mods/index.json')) | ConvertFrom-Json
$known = @{}; foreach ($p in $index.projects) { foreach ($v in $p.versions) { $known[$v.file.sha256] = $v.file.url } }
$revoked = @($index.revoked | Where-Object { $_.sha256 } | ForEach-Object { $_.sha256 })

$files = New-Object Collections.Generic.List[object]; $own = @(); $wanted = @()
$modLines = @(Lines 'horizon-mods.txt' | Where-Object { $_ -match '^mod\.[a-z0-9_]+:true$' -or $_ -match '^key\.horizon_inventory\.' })
foreach ($l in $modLines) {
    if ($l -notmatch '^mod\.([a-z0-9_]+):true$') { continue }
    $id = $Matches[1]; $path = Join-Path $ProfileDir "horizon-mods\$id.hmod"
    if (-not (Test-Path $path)) { if ($id -ne 'horizon_inventory') { Write-Host "Skipping ${id}: it is on in Maxed, but its file is missing." -ForegroundColor Yellow; $modLines = @($modLines | Where-Object { $_ -ne $l }) }; continue }
    $sha = Sha $path SHA256
    if ($revoked -contains $sha) { throw "$id was taken down by Horizon. Remove it from Maxed first." }
    $url = $known[$sha]
    if (-not $url) {
        if (-not $cfg.ownMods.$id) { throw "$id is not in Horizon's list, and tools\pack.config.json has no license for it under ownMods. Add it there if its license allows sharing." }
        $name = "$($sha.Substring(0, 16))-$id.hmod"; $wanted += $name; $own += $id
        New-Item -ItemType Directory -Force "$root\files" | Out-Null
        if (-not (Test-Path "$root\files\$name")) { Copy-Item -LiteralPath $path "$root\files\$name" }
        $url = "https://raw.githubusercontent.com/$($cfg.repo)/main/files/$name"
    }
    $files.Add([ordered]@{ path = "horizon-mods/$id.hmod"; url = $url; sha256 = $sha })
}

$options = Pick 'options.txt' $cfg.optionKeys $cfg.optionValues
$graphics = Pick 'horizon-graphics.txt' $cfg.graphicsKeys $cfg.graphicsValues
$list = Lines 'options.txt' | Where-Object { $_.StartsWith('resourcePacks:') } | Select-Object -First 1
$packs = @($list.Substring(14) | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.StartsWith('file/') })
$zips = @($packs | ForEach-Object { "resourcepacks/$($_.Substring(5))" }); $shader = $graphics['pickedShaderPack']
if ($shader) { $zips += "shaderpacks/$shader" }
$sha1 = @{}; foreach ($z in $zips) { $sha1[$z] = Sha (Join-Path $ProfileDir $z) SHA1 }
$body = @{ hashes = @($sha1.Values); algorithm = 'sha1' } | ConvertTo-Json
$found = Invoke-RestMethod 'https://api.modrinth.com/v2/version_files' -Method Post -ContentType 'application/json' -Body $body -UserAgent 'horizon-pack-tool'
foreach ($z in $zips) {
    $file = $found.($sha1[$z]).files | Where-Object { $_.hashes.sha1 -eq $sha1[$z] } | Select-Object -First 1
    if (-not $file) { throw "$z is not on Modrinth, so friends cannot download it. Turn it off in Maxed or use the Modrinth version." }
    $files.Add([ordered]@{ path = $z; url = $file.url; sha256 = (Sha (Join-Path $ProfileDir $z) SHA256) })
}
$shaderSettings = @(if ($shader) { Lines "shaderpacks/$shader.txt" })

$pack = [ordered]@{ format = 1; version = ''; notes = ''; horizon = $Tag; server = [ordered]@{ name = $cfg.serverName; address = $cfg.serverAddress }
    files = $files.ToArray(); modLines = $modLines; modSettings = $cfg.modSettings; options = $options; graphics = $graphics; resourcePacks = $packs; shader = $shader; shaderSettings = $shaderSettings }
$packPath = "$root\pack.json"; $old = if (Test-Path $packPath) { [IO.File]::ReadAllText($packPath, $utf8) | ConvertFrom-Json }
$text = { param($x) $c = $x | ConvertTo-Json -Depth 8 | ConvertFrom-Json; $c.version = ''; $c.notes = ''; $c | ConvertTo-Json -Depth 8 -Compress }
if ($old -and (& $text $old) -eq (& $text $pack)) { Write-Host 'Maxed has not changed since the last pack.'; $pack.version = $old.version; $pack.notes = $old.notes }
else {
    $day = Get-Date -Format 'yyyy.MM.dd'; $n = 1; if ($old -and $old.version -match "^$([regex]::Escape($day))\.(\d+)$") { $n = [int]$Matches[1] + 1 }
    $pack.version = "$day.$n"; $pack.notes = $Notes
    if ($old) {
        $was = @{}; $old.files | ForEach-Object { $was[$_.path] = $_.sha256 }
        foreach ($f in $files) { if (-not $was.ContainsKey($f.path)) { "  new:     $($f.path)" } elseif ($was[$f.path] -ne $f.sha256) { "  changed: $($f.path)" }; $was.Remove($f.path) }
        $was.Keys | ForEach-Object { "  removed: $_" }
        if ($old.horizon -ne $Tag) { "  Horizon: $($old.horizon) to $Tag" }
    }
    [IO.File]::WriteAllText($packPath, ($pack | ConvertTo-Json -Depth 8), $utf8)
}
Get-ChildItem "$root\files" -File -ErrorAction Ignore | Where-Object { $wanted -notcontains $_.Name } | Remove-Item -Confirm:$false
# The source of our own mods goes along, as their licenses ask.
$current = Join-Path (Split-Path $root) 'horizon-mods\current'
foreach ($id in $own) {
    $to = "$root\source\$id"; if (Test-Path $to) { Remove-Item -LiteralPath $to -Recurse -Force -Confirm:$false }; New-Item -ItemType Directory -Force $to | Out-Null
    $take = if ($id -eq 'jei_horizon') { 'local-fix.patch', 'LICENSE' } else { 'src', 'assets', 'Cargo.toml', 'Cargo.lock', 'horizon-mod.toml', 'LICENSE' }
    foreach ($t in $take) { if (Test-Path "$current\$id\$t") { Copy-Item "$current\$id\$t" $to -Recurse } }
}
"Pack $($pack.version): $($files.Count) files, Horizon $Tag"
if ($BuildOnly) { return }
Push-Location $root
try {
    if ((Read-Host 'Publish this to your friends? (y/n)') -ne 'y') { 'Not published.'; return }
    git add -A; if ($LASTEXITCODE) { throw 'git add failed' }
    git diff --cached --quiet; if ($LASTEXITCODE) { git commit -q -m "Pack $($pack.version)"; if ($LASTEXITCODE) { throw 'git commit failed' } }
    git push -u origin main; if ($LASTEXITCODE) { throw 'git push failed, so friends still get the previous version.' }
    'Published. Friends get it the next time they open Maxed (it can take five minutes to show up).'
} finally { Pop-Location }