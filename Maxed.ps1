# GeddesWorks Maxed: updates the pack, then starts Horizon.
# It needs no administrator rights. It writes only to its own Horizon profile and its own folder, and
# puts one shortcut on the desktop. Every file is checked against the SHA-256 in pack.json, and only
# sandboxed mods, resource packs and shader packs are accepted. It never replaces itself.
param([switch]$NoPlay, [string]$PackUrl)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repo = 'https://raw.githubusercontent.com/GeddesWorks/maxed-friends-pack/main'
$allowed = @("$repo/files/", 'https://github.com/horizon-rust/horizon-mods/releases/download/', 'https://cdn.modrinth.com/data/')
if ($PackUrl) { $repo = $PackUrl.TrimEnd('/'); $allowed += "$repo/files/" }   # only for testing the pack before it is published
$instanceName = 'GeddesWorks Maxed'
$utf8 = New-Object Text.UTF8Encoding $false
$section = [char]0xA7   # some resource packs have this sign in their file name

function Say($text, $color = 'Gray') { Write-Host $text -ForegroundColor $color }
function Launcher { $ErrorActionPreference = 'Continue'; $out = & $script:exe @args 2>&1 | ForEach-Object { "$_" }; $script:code = $LASTEXITCODE; $out }
function Read-Lines($path) { if (Test-Path -LiteralPath $path) { @([IO.File]::ReadAllLines($path, $utf8)) } else { @() } }
function Set-Keys($path, $values) {
    # Sets "key:value" lines and leaves every other line as it is.
    $lines = New-Object Collections.Generic.List[string]
    Read-Lines $path | ForEach-Object { $lines.Add($_) }
    foreach ($p in $values.PSObject.Properties) {
        $at = $lines.FindIndex([Predicate[string]] { param($l) $l.StartsWith($p.Name + ':') })
        if ($at -ge 0) { $lines[$at] = "$($p.Name):$($p.Value)" } else { $lines.Add("$($p.Name):$($p.Value)") }
    }
    [IO.File]::WriteAllLines($path, $lines, $utf8)
}
function Get-Key($path, $key) { Read-Lines $path | Where-Object { $_.StartsWith("${key}:") } | Select-Object -First 1 | ForEach-Object { $_.Substring($key.Length + 1) } }
function Hash($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }

function Download($url, $to) {
    # Some connections to GitHub crawl. Drop a slow one and carry on with a new one from where it stopped.
    # The last try is patient, for a slow internet connection.
    Remove-Item -LiteralPath $to -Force -ErrorAction SilentlyContinue
    $ErrorActionPreference = 'Continue'
    foreach ($try in 1..5) {
        $slow = if ($try -lt 5) { '100000', '4' } else { '1000', '30' }
        $why = & "$env:SystemRoot\System32\curl.exe" -fsSL --proto-redir '=https' --connect-timeout 10 --speed-limit $slow[0] --speed-time $slow[1] -C - -o $to $url 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -eq 0) { return }
    }
    throw "Download failed ($($why | Select-Object -Last 1))"
}
function Find-Launcher {
    $script:exe = Join-Path $env:LOCALAPPDATA 'Programs\Horizon Launcher\horizon-launcher.exe'
    if (-not (Test-Path $exe)) {
        Say 'Horizon is not installed yet. Install it from the page that opens, then run this again.' Yellow
        Start-Process 'https://github.com/horizon-rust/horizon/releases/latest'
        return $false
    }
    $true
}

function Get-Pack {
    $tmp = [IO.Path]::GetTempFileName()
    try { Download "$repo/pack.json" $tmp; $pack = [IO.File]::ReadAllText($tmp, $utf8) | ConvertFrom-Json } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    if ($pack.format -ne 1) { throw 'This pack needs a newer setup file. Ask Collin for it.' }
    if ($pack.horizon -notmatch '^nightly-\d{4}-\d\d-\d\d-[0-9a-f]{7}$') { throw 'pack.json names a Horizon version this script does not accept.' }
    foreach ($f in $pack.files) {
        $okPath = $f.path -cmatch '^horizon-mods/[a-z0-9_]{1,64}\.hmod$' -or ($f.path -match '^(resourcepacks|shaderpacks)/[^/\\:*?"<>|]+\.zip$' -and $f.path -notmatch '/\.')
        $okUrl = @($allowed | Where-Object { $f.url.StartsWith($_, [StringComparison]::Ordinal) }).Count -and $f.url -notmatch '\.\.|\\|%2e'
        if (-not $okPath -or -not $okUrl -or $f.sha256 -cnotmatch '^[0-9a-f]{64}$') { throw "pack.json lists a file this script does not accept: $($f.path)" }
    }
    foreach ($p in $pack.modSettings.PSObject.Properties) { if ($p.Name -cnotmatch '^[a-z0-9_]+/[a-z0-9_]+$') { throw "pack.json has a setting this script does not accept: $($p.Name)" } }
    $pack
}

function Get-Instance { @((Launcher instance list --json) -join "`n" | ConvertFrom-Json | ForEach-Object { $_ }) | Where-Object { $_.name -eq $instanceName -and $_.kind -eq 'own' } | Select-Object -First 1 }

function Install-Game($instance, $tag) {
    $installed = @(((Launcher versions --installed --json) -join "`n" | ConvertFrom-Json).installed)
    if ($installed -notcontains $tag) {
        Say "Getting Horizon $tag. This can take a few minutes."
        $out = Launcher install $tag
        if ($code -ne 0) {
            if ($instance.pinned -and $installed -contains $instance.pinned) { Say "Staying on Horizon $($instance.pinned)."; return }
            Say "Horizon $tag cannot be downloaded: $($out | Select-Object -Last 1)" Yellow
            Say 'Using the newest Horizon instead. If a mod is missing in the game, tell Collin.' Yellow
            $out = Launcher install latest
            if ($code -ne 0) { throw "Horizon could not be installed: $($out | Select-Object -Last 1)" }
            $tag = ((Launcher versions --installed --json) -join "`n" | ConvertFrom-Json).installed | Sort-Object -Descending | Select-Object -First 1
        }
    }
    if ($instance.pinned -ne $tag) {
        $out = Launcher instance version $instance.id $tag
        if ($code -ne 0) { throw "Horizon $tag could not be selected: $($out | Select-Object -Last 1)" }
    }
}

function Update-Files($gameDir, $pack) {
    $statePath = Join-Path $gameDir '.geddesworks-pack.json'
    $state = if (Test-Path $statePath) { [IO.File]::ReadAllText($statePath, $utf8) | ConvertFrom-Json } else { $null }
    $before = @(if ($state) { $state.files })
    $stage = Join-Path $gameDir '.geddesworks-download'
    if (Test-Path $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    New-Item -ItemType Directory $stage | Out-Null
    try {
        # Download and check everything first, so a failed download changes nothing.
        $todo = @($pack.files | Where-Object { $t = Join-Path $gameDir $_.path; -not (Test-Path -LiteralPath $t) -or (Hash $t) -ne $_.sha256 })
        $n = 0
        foreach ($f in $todo) {
            $n++; Say "  $n of $($todo.Count): $((Split-Path $f.path -Leaf) -replace "$section.", '')"
            $tmp = Join-Path $stage $f.sha256
            Download $f.url $tmp
            if ((Hash $tmp) -ne $f.sha256) { throw "$($f.path) did not match its checksum, so nothing was changed." }
        }
        foreach ($f in $todo) {
            $to = Join-Path $gameDir $f.path
            New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
            Copy-Item -LiteralPath (Join-Path $stage $f.sha256) -Destination $to -Force
        }
    } finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }

    $now = @($pack.files | ForEach-Object { $_.path })
    # Only files this script put here are ever removed.
    $gone = @($before | Where-Object { $now -notcontains $_ -and $_ -match '^(horizon-mods|resourcepacks|shaderpacks)/[^/\\:]+$' })
    foreach ($p in $gone) { $t = Join-Path $gameDir $p; if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Force } }

    $mods = Join-Path $gameDir 'horizon-mods.txt'; $options = Join-Path $gameDir 'options.txt'; $graphics = Join-Path $gameDir 'horizon-graphics.txt'
    # Mods: a new one is turned on, one the player turned off stays off, a removed one goes.
    $lines = @(Read-Lines $mods | Where-Object { $l = $_; -not @($gone | Where-Object { $_ -like 'horizon-mods/*' -and $l.StartsWith('mod.' + [IO.Path]::GetFileNameWithoutExtension($_) + ':') }).Count })
    foreach ($l in $pack.modLines) { $key = $l.Substring(0, $l.IndexOf(':') + 1); if (-not @($lines | Where-Object { $_.StartsWith($key) }).Count) { $lines += $l } }
    [IO.File]::WriteAllLines($mods, [string[]]$lines, $utf8)
    # Settings: once per setting, so the player's own changes stay.
    $done = @(if ($state) { $state.modSettings })
    foreach ($p in $pack.modSettings.PSObject.Properties) {
        if ($done -contains $p.Name) { continue }
        $t = Join-Path $gameDir "horizon-mods/.horizon-mod-data/$($p.Name)"
        New-Item -ItemType Directory -Force (Split-Path $t) | Out-Null
        [IO.File]::WriteAllText($t, $p.Value, $utf8)
    }
    if (-not $state) { Set-Keys $options $pack.options; Set-Keys $graphics $pack.graphics }
    # Resource packs: new ones go on top, removed ones leave, the player's order stays.
    $listed = Get-Key $options 'resourcePacks'
    $on = @(if ($listed) { $listed | ConvertFrom-Json | ForEach-Object { $_ } } else { 'vanilla' })
    $on = @($on | Where-Object { $id = $_; -not @($gone | Where-Object { "file/$(Split-Path $_ -Leaf)" -eq $id }).Count })
    foreach ($id in $pack.resourcePacks) { if ($on -notcontains $id -and $before -notcontains "resourcepacks/$($id.Substring(5))") { $on += $id } }
    Set-Keys $options ([pscustomobject]@{ resourcePacks = '[' + (($on | ForEach-Object { '"' + ($_ -replace '\\', '\\' -replace '"', '\"') + '"' }) -join ',') + ']' })
    # Shader: its settings once, and a replaced shader pack is picked again.
    if ($pack.shader) {
        $sets = Join-Path $gameDir "shaderpacks/$($pack.shader).txt"
        if (-not (Test-Path -LiteralPath $sets)) { [IO.File]::WriteAllLines($sets, [string[]]$pack.shaderSettings, $utf8) }
        if ($gone -contains "shaderpacks/$(Get-Key $graphics 'pickedShaderPack')") { Set-Keys $graphics ([pscustomobject]@{ pickedShaderPack = $pack.shader }) }
    }
    $allSettings = @(@($done) + @($pack.modSettings.PSObject.Properties | ForEach-Object { $_.Name }) | Where-Object { $_ } | Select-Object -Unique)
    [IO.File]::WriteAllText($statePath, (ConvertTo-Json @{ version = $pack.version; files = $now; modSettings = $allSettings } -Depth 5), $utf8)
    if (-not $state) { Say "Installed version $($pack.version)." Green } elseif ($state.version -ne $pack.version) { Say "Updated to version $($pack.version)." Green; if ($pack.notes) { Say "  $($pack.notes)" } } else { Say "Up to date ($($pack.version))." Green }
}

try {
    if (-not (Find-Launcher)) { if (-not $NoPlay) { Read-Host 'Press Enter to close' | Out-Null }; exit 1 }
    if (-not $NoPlay -and -not @((Launcher account list --json) -join "`n" | Select-String -SimpleMatch '"name"').Count) {
        Say 'First sign in with the Microsoft account that owns Minecraft: Java Edition.' Yellow
        & $exe account sign-in | Out-Host
    }
    $instance = Get-Instance
    $playing = @(Get-Process horizon-client -ErrorAction SilentlyContinue).Count -gt 0
    if ($playing -and $instance) { Say 'Horizon is already open, so updates wait until next time.' Yellow }
    else {
        $pack = $null
        try { Say 'Looking for updates...'; $pack = Get-Pack }
        catch { if (-not $instance) { throw }; Say "Could not get updates, starting what you have: $($_.Exception.Message)" Yellow }
        if ($pack) {
            if (-not $instance) {
                $out = Launcher instance create $instanceName
                $instance = Get-Instance
                if (-not $instance) { throw "The profile could not be made: $($out | Select-Object -Last 1)" }
            }
            $first = -not (Test-Path (Join-Path $instance.home '.geddesworks-pack.json'))
            try { Install-Game $instance $pack.horizon; Update-Files $instance.home $pack }
            catch { if ($first) { throw }; Say "The update did not finish, starting what you have: $($_.Exception.Message)" Yellow }
            if ($first) {
                Launcher multiplayer add $pack.server.address --name $pack.server.name --instance $instance.id | Out-Null
                if ($code -ne 0) { Say "Add the server yourself in Multiplayer: $($pack.server.address)" Yellow }
            }
        }
    }
    if ($NoPlay) { exit 0 }
    Say 'Starting Horizon...'
    & $exe play --instance $instance.id | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Horizon did not start. Open the Horizon launcher, pick GeddesWorks Maxed and press Play to see why.' }
} catch {
    Say $_.Exception.Message Red
    if (-not $NoPlay) { Read-Host 'Press Enter to close' | Out-Null }
    exit 1
}