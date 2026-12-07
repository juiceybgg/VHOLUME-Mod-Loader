# Mod manager logic (no window code here). It downloads each mod's latest public release and drives that
# mod's own installer (scripts\Build.ps1), so install / remove / reset behave exactly like the mod's own .cmd files.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Catalog = @(
    @{ Id = 'ShufflePercent'; Title = 'Shuffle%';        Repo = 'juiceybgg/ShufflePercent'; About = 'Random runs, challenges and playlists'; Cls = 'UShufflePercentSubsystem' }
    @{ Id = 'GhostView';      Title = 'GhostView';       Repo = 'juiceybgg/GhostView';      About = 'Keep leaderboard ghosts, watch two side by side'; Cls = 'UGvSubsystem' }
    @{ Id = 'VholumeRanked';  Title = 'VHOLUME Ranked';  Repo = 'juiceybgg/VHOLUME-Ranked'; About = 'Ranked 1v1 and Open matches (test build)'; Cls = 'URankedSubsystem' }
)

$Kit      = Join-Path $env:LOCALAPPDATA 'VHOLUME-Mods'
$ModsDir  = Join-Path $Kit 'mods'
$Home_    = Join-Path $Kit 'manager'
$Packages = Join-Path $Home_ 'packages'

function Get-CatalogEntry([string]$id) { $Catalog | Where-Object { $_.Id -eq $id } | Select-Object -First 1 }

function Get-InstalledNames {
    @(Get-ChildItem $ModsDir -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'mod.json') } | ForEach-Object Name)
}
function Get-InstalledVersion([string]$id) {
    $f = Join-Path $ModsDir "$id\VERSION"
    if (Test-Path $f) { return (Get-Content $f -Raw).Trim() }
    if (Test-Path (Join-Path $ModsDir "$id\mod.json")) { return '?' }
    ''
}
# Mods in the shared installer that this manager does not know about: left alone.
function Get-OtherMods { @(Get-InstalledNames | Where-Object { -not (Get-CatalogEntry $_) }) }

function Get-GameBuild {
    try {
        . (Join-Path $PSScriptRoot 'Find.ps1')
        $game = Find-GameQuiet
        if (-not $game) { return '' }
        $acf = Join-Path (Split-Path (Split-Path $game)) 'appmanifest_4131730.acf'
        $m = [regex]::Match((Get-Content $acf -Raw), '"buildid"\s+"(\d+)"')
        if ($m.Success) { return $m.Groups[1].Value }
    } catch { }
    ''
}
# True when mods were installed for an older game build (the game has updated since).
function Test-GameUpdated {
    $f = Join-Path $Kit 'stock\state.json'
    if (-not (Test-Path $f) -or -not (Get-InstalledNames).Count) { return $false }
    $s = Get-Content $f -Raw | ConvertFrom-Json
    $b = Get-GameBuild
    [bool]($b -and $s.installedBuildId -and $s.installedBuildId -ne $b)
}

# ---- Detection: what is really in the game right now -------------------------------------------------
# Other tools known to change the same game file: name and a class they add.
$ForeignMods = @(@{ Title = 'InfiniRace'; Cls = 'UInfiniRaceBootSubsystem' })

function Get-GameScriptFile {
    if ($env:VMM_GAME_FILE) { return $env:VMM_GAME_FILE }      # testing only
    . (Join-Path $PSScriptRoot 'Find.ps1')
    $game = Find-GameQuiet
    if ($game) { return "$game\VHOLUME\Script\PrecompiledScript.Cache" }
    $null
}

# Reads the game's script file and the installer's records. Nothing is changed.
function Get-GameState {
    $st = [pscustomobject]@{ Found = $false; InFile = @(); Registered = @(Get-InstalledNames); Foreign = @(); Changed = $false; GameUpdated = $false }
    $f = Get-GameScriptFile
    if (-not $f -or -not (Test-Path $f)) { return $st }
    $st.Found = $true
    $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($f))
    $st.InFile = @($Catalog | Where-Object { $text.Contains($_.Cls) } | ForEach-Object { $_.Id })
    $st.Foreign = @($ForeignMods | Where-Object { $text.Contains($_.Cls) } | ForEach-Object { $_.Title })
    $sf = Join-Path $Kit 'stock\state.json'
    if (Test-Path $sf) {
        $s = Get-Content $sf -Raw | ConvertFrom-Json
        $h = (Get-FileHash $f -Algorithm SHA256).Hash
        $st.GameUpdated = Test-GameUpdated
        # neither the original nor what we built, and none of our mods in it: something else wrote it
        $st.Changed = (-not $st.GameUpdated) -and $h -ne $s.stockSha -and $h -ne $s.mergedSha -and -not $st.InFile.Count
    }
    $st
}

# '' = not installed. A mod can be recorded but missing from the game (update / verify wiped it), or be in the
# game without a record (an older download's own installer).
function Get-ModStatus($state, [string]$id) {
    $reg = $state.Registered -contains $id
    $in = $state.InFile -contains $id
    if ($reg -and ($in -or -not $state.Found)) { return 'Installed' }
    if ($reg) { return 'Needs update' }
    # an unmanaged mod that bundles ours also puts their classes in the file: that is not an old install of ours
    if ($in -and -not @($state.Registered | Where-Object { -not (Get-CatalogEntry $_) }).Count) { return 'Old install' }
    ''
}
function Get-PresentIds($state) { @($Catalog | Where-Object { Get-ModStatus $state $_.Id } | ForEach-Object { $_.Id }) }

# Plain-language list of things that are wrong or will clash.
function Get-Problems($state) {
    $out = @()
    if (-not $state.Found) { $out += 'VHOLUME was not found through Steam. The installer will ask you where it is.' }
    $other = @($state.Registered | Where-Object { -not (Get-CatalogEntry $_) })
    if ($other) { $out += "CONFLICT: $($other -join ', ') is installed and is not managed here. Press Reset game before installing." }
    if ($state.Foreign) { $out += "CONFLICT: $($state.Foreign -join ', ') has changed the game file. Press Reset game before installing." }
    elseif ($state.Changed) { $out += 'The game file was changed by something this manager does not know. Reset game puts the original back.' }
    if ($state.GameUpdated) { $out += 'VHOLUME has updated since your mods were installed: press Install / Update.' }
    $lost = @($Catalog | Where-Object { (Get-ModStatus $state $_.Id) -eq 'Needs update' } | ForEach-Object { $_.Title })
    if ($lost -and -not $state.GameUpdated) { $out += "$($lost -join ', ') is no longer in the game: press Install / Update." }
    $old = @($Catalog | Where-Object { (Get-ModStatus $state $_.Id) -eq 'Old install' } | ForEach-Object { $_.Title })
    if ($old) { $out += "$($old -join ', ') was installed by an older download: Install / Update replaces it with the latest." }
    $out
}

# Two mods declaring the same stand-in file differently cannot be built together (unless one contains the other).
function Get-StubLines([string]$p) { @(Get-Content $p | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('//') }) }
function Test-Covers([string[]]$a, [string[]]$b) {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($l in $a) { [void]$set.Add($l) }
    foreach ($l in $b) { if (-not $set.Contains($l)) { return $false } }
    $true
}
function Find-Conflicts([hashtable]$roots) {
    $seen = @{}
    $out = @()
    foreach ($id in @($roots.Keys | Sort-Object)) {
        $dir = Join-Path $roots[$id] 'stubs'
        if (-not (Test-Path $dir)) { continue }
        $dir = (Resolve-Path $dir).Path
        foreach ($f in (Get-ChildItem $dir -Recurse -File)) {
            $rel = $f.FullName.Substring($dir.Length + 1)
            $lines = Get-StubLines $f.FullName
            if (-not $seen.ContainsKey($rel)) { $seen[$rel] = @{ Id = $id; Lines = $lines }; continue }
            $have = $seen[$rel]
            if (Test-Covers $lines $have.Lines) { $seen[$rel] = @{ Id = $id; Lines = $lines } }
            elseif (-not (Test-Covers $have.Lines $lines)) { $out += "$($have.Id) and $id disagree about $rel" }
        }
    }
    $out
}

# Latest release of one mod (pre-releases count: Ranked is one). $null when GitHub cannot be reached.
function Get-LatestRelease($entry) {
    try {
        $list = Invoke-RestMethod -Uri "https://api.github.com/repos/$($entry.Repo)/releases" -Headers @{ 'User-Agent' = 'vholume-mod-manager' } -TimeoutSec 20
        foreach ($r in @($list)) {
            if ($r.draft) { continue }
            $a = @($r.assets) | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
            if (-not $a) { continue }
            return [pscustomobject]@{ Version = ([string]$r.tag_name).TrimStart('v'); Name = [string]$a.name; Url = [string]$a.browser_download_url; Digest = [string]$a.digest; Size = [long]$a.size }
        }
    } catch { }
    $null
}

function Find-PackageRoot([string]$dir) {
    $b = Get-ChildItem $dir -Recurse -Filter Build.ps1 -ErrorAction SilentlyContinue | Where-Object { $_.Directory.Name -eq 'scripts' } | Select-Object -First 1
    if ($b) { return (Split-Path (Split-Path $b.FullName)) }
    $null
}

# Folder (the one holding mod.json, src, scripts) of the newest copy of a mod, downloading it if needed.
# $env:VMM_LOCAL_ZIPS (testing only): folder holding the release zips, used instead of downloading.
function Get-Package([string]$id) {
    $e = Get-CatalogEntry $id
    $rel = Get-LatestRelease $e
    $base = Join-Path $Packages $id
    if (-not $rel) {
        $cached = Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($cached) { Write-Host "Cannot reach GitHub: using the downloaded $($e.Title) $($cached.Name)."; return (Find-PackageRoot $cached.FullName) }
        throw "Cannot reach GitHub to download $($e.Title). Check your internet connection and try again."
    }
    $dest = Join-Path $base $rel.Version
    $root = if (Test-Path $dest) { Find-PackageRoot $dest }
    $mark = Join-Path $dest 'complete.txt'
    if ($root -and (Test-Path $mark) -and (Get-Content $mark -Raw).Trim() -eq $rel.Digest) { return $root }

    New-Item -ItemType Directory -Force $base | Out-Null
    $zip = Join-Path $base $rel.Name
    if ($env:VMM_LOCAL_ZIPS) { Copy-Item (Join-Path $env:VMM_LOCAL_ZIPS $rel.Name) $zip -Force }
    else {
        Write-Host ("Downloading {0} {1} ({2:N1} MB) from github.com/{3}..." -f $e.Title, $rel.Version, ($rel.Size / 1MB), $e.Repo)
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri $rel.Url -OutFile $zip -Headers @{ 'User-Agent' = 'vholume-mod-manager' }
    }
    if ($rel.Digest -like 'sha256:*') {
        $h = (Get-FileHash $zip -Algorithm SHA256).Hash
        if ($h -ne $rel.Digest.Substring(7)) { Remove-Item $zip -Force; throw "The download of $($e.Title) does not match the published file. Nothing was installed. Try again." }
    }
    if (Test-Path $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force
    Remove-Item -LiteralPath $zip -Force
    $root = Find-PackageRoot $dest
    if (-not $root) { throw "The $($e.Title) download has no installer in it." }
    Set-Content $mark $rel.Digest -Encoding ASCII
    $root
}

# Run one mod's installer and report what it recorded (INSTALLED / REMOVED / RESET / FAILED ...).
# $env:VMM_FAKE_INSTALLER (testing only): a script run instead of the real installer.
function Invoke-Installer([string]$root, [string]$action) {
    $script = if ($env:VMM_FAKE_INSTALLER) { $env:VMM_FAKE_INSTALLER } else { Join-Path $root 'scripts\Build.ps1' }
    $log = Join-Path $Kit 'build\last-result.txt'
    $before = @(Get-Content $log -ErrorAction SilentlyContinue).Count
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Action $action | Out-Host
    $lines = @(Get-Content $log -ErrorAction SilentlyContinue)
    if ($lines.Count -le $before) { return 'FAILED' }
    ($lines[-1] -split '\s{2,}')[2]
}

# The installer's registry of mods (what a rebuild includes). Saved first so a failed run changes nothing.
function Backup-Registry {
    $b = Join-Path $Home_ 'registry-backup'
    if (Test-Path $b) { Remove-Item -LiteralPath $b -Recurse -Force }
    New-Item -ItemType Directory -Force $b | Out-Null
    foreach ($n in (Get-InstalledNames)) { Copy-Item (Join-Path $ModsDir $n) (Join-Path $b $n) -Recurse }
    $b
}
function Restore-Registry([string]$backup, [string[]]$touched) {
    foreach ($n in $touched) {
        $d = Join-Path $ModsDir $n
        if (Test-Path $d) { Remove-Item -LiteralPath $d -Recurse -Force }
        $s = Join-Path $backup $n
        if (Test-Path $s) { Copy-Item $s $d -Recurse }
    }
}
function Add-ToRegistry([string]$root, [string]$id) {
    $d = Join-Path $ModsDir $id
    if (Test-Path $d) { Remove-Item -LiteralPath $d -Recurse -Force }
    New-Item -ItemType Directory -Force $d | Out-Null
    Copy-Item (Join-Path $root 'src') (Join-Path $d 'src') -Recurse
    if (Test-Path (Join-Path $root 'stubs')) { Copy-Item (Join-Path $root 'stubs') (Join-Path $d 'stubs') -Recurse }
    Copy-Item (Join-Path $root 'mod.json') $d
    if (Test-Path (Join-Path $root 'VERSION')) { Copy-Item (Join-Path $root 'VERSION') $d }
    if (Test-Path (Join-Path $root 'scripts\Prebuild.ps1')) { Copy-Item (Join-Path $root 'scripts\Prebuild.ps1') (Join-Path $d 'Prebuild.ps1') }
}

function Assert-GameClosed {
    if (Get-Process 'VHOLUME-Win64-Shipping' -ErrorAction SilentlyContinue) { throw 'VHOLUME is running. Close it first.' }
}

# Install or update the chosen mods, together with every other installed mod we know brought up to date.
# One game compile for the whole set: all but one are put in the registry, the last one's installer builds them all.
function Install-Mods([string[]]$ids) {
    Assert-GameClosed
    $state = Get-GameState
    $blockers = @(Get-Problems $state | Where-Object { $_.StartsWith('CONFLICT') })
    if ($blockers) { throw ($blockers -join "`n") }
    $all = @(@($ids) + @(Get-PresentIds $state) | Select-Object -Unique)
    if (-not $all) { throw 'Nothing selected.' }
    $roots = @{}
    foreach ($id in $all) { $roots[$id] = Get-Package $id }
    $check = @{}
    foreach ($k in $roots.Keys) { $check[$k] = $roots[$k] }
    $clash = @(Find-Conflicts $check)
    if ($clash) { throw ("These mods cannot be installed together yet:`n  " + ($clash -join "`n  ") + "`nNothing was changed.") }
    # Shuffle% / GhostView carry the newest installer, so one of them runs the build when present.
    $order = @('VholumeRanked', 'GhostView', 'ShufflePercent') | Where-Object { $all -contains $_ }
    $driver = @($order)[-1]
    $backup = Backup-Registry
    $result = 'FAILED'
    try {
        foreach ($id in $all) { if ($id -ne $driver) { Add-ToRegistry $roots[$id] $id } }
        $result = Invoke-Installer $roots[$driver] 'Install'
    }
    finally { if ($result -ne 'INSTALLED') { Restore-Registry $backup $all } }
    if ($result -ne 'INSTALLED') { throw 'The install did not finish (see above). Nothing was changed.' }
}

function Uninstall-Mods([string[]]$ids) {
    Assert-GameClosed
    $state = Get-GameState
    $ids = @($ids | Where-Object { Get-ModStatus $state $_ })
    if (-not $ids) { throw 'None of the selected mods are installed.' }
    # A mod from an older download has no record to take out: the original file goes back instead.
    $old = @($ids | Where-Object { (Get-ModStatus $state $_) -eq 'Old install' })
    $ids = @($ids | Where-Object { $old -notcontains $_ })
    if (-not $ids) { Reset-Game; return }
    $driver = $ids[-1]
    $root = Get-Package $driver
    $backup = Backup-Registry
    $result = 'FAILED'
    try {
        foreach ($id in $ids) { if ($id -ne $driver) { Remove-Item -LiteralPath (Join-Path $ModsDir $id) -Recurse -Force } }
        $result = Invoke-Installer $root 'Remove'
    }
    finally { if ($result -ne 'REMOVED') { Restore-Registry $backup $ids } }
    if ($result -ne 'REMOVED') { throw 'The uninstall did not finish (see above). Nothing was changed.' }
}

# Every mod out, the game's original file back.
function Reset-Game {
    Assert-GameClosed
    $root = Get-Package 'GhostView'          # smallest download, has the reset action
    $result = Invoke-Installer $root 'Reset'
    if ($result -ne 'RESET') { throw 'The reset did not finish (see above). In Steam: VHOLUME > Properties > Installed Files > Verify integrity of game files.' }
}
