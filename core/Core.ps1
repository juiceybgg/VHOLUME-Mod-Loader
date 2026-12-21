# Mod manager logic (no window code here). It downloads each mod's latest public release and drives that
# mod's own installer (scripts\Build.ps1), so install / remove / reset behave exactly like the mod's own .cmd files.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# The mod list is not built in: it is every public repo of $Owner with the topic $Topic. Each such repo has a
# mod.json at its top (name, cls, title, about) and a release with the mod's zip. The built-in rows below are
# only used when GitHub has never been reached.
$Owner      = 'juiceybgg'
$Topic      = 'vholume-mod'
$LoaderRepo = "$Owner/VHOLUME-Mod-Loader"
$BuiltIn = @(
    @{ Id = 'ShufflePercent'; Title = 'Shuffle%';       Repo = "$Owner/ShufflePercent"; About = 'Random runs, challenges and playlists'; Cls = 'UShufflePercentSubsystem' }
    @{ Id = 'GhostView';      Title = 'GhostView';      Repo = "$Owner/GhostView";      About = 'Keep leaderboard ghosts, watch two side by side'; Cls = 'UGvSubsystem' }
    @{ Id = 'Routebook';      Title = 'Routebook';      Repo = "$Owner/Routebook";      About = 'Routes, checkpoints, splits and run history'; Cls = 'URoutebookSubsystem' }
    @{ Id = 'RunClipper';     Title = 'Run Clipper';    Repo = "$Owner/RunClipper";     About = 'Cuts a clip of every finished run out of your OBS recording'; Cls = 'URcSubsystem' }
    @{ Id = 'CoopRun';        Title = 'Co-op Speedrun'; Repo = "$Owner/CoopRun";        About = 'Run the campaign together in a lobby'; Cls = 'UCrSubsystem' }
)
$Catalog = $BuiltIn
$Releases = @{}          # repo -> latest release, filled by Update-Catalog
$FromCache = $false      # true when the last refresh got no list from GitHub
$CacheWhy = ''           # why not, in plain words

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
# $true when the GitHub release is newer than the installed copy. Falls back to "they differ"
# when either side is not a plain numeric version (a '?' placeholder or a 'x.y.z-beta' tag).
function Test-NewerRelease([string]$have, [string]$latest) {
    try { return ([version]$latest -gt [version]$have) } catch { return $have -ne $latest }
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
    if ($state.GameUpdated) { $out += 'VHOLUME has updated and your mods are NOT in the game right now: press Install / Update.' }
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

$Headers = @{ 'User-Agent' = 'vholume-mod-loader' }
function Invoke-GitHub([string]$url) { $answer = Invoke-RestMethod -Uri $url -Headers $Headers -TimeoutSec 20; $answer }   # the variable makes PS 5.1 hand back one item per entry

# Latest release of one repo (pre-releases count). $null when there is none; throws when unreachable.
function Request-Release([string]$repo) {
    foreach ($r in @(Invoke-GitHub "https://api.github.com/repos/$repo/releases?per_page=10")) {
        if ($r.draft) { continue }
        $a = @($r.assets) | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
        if (-not $a) { continue }
        return [pscustomobject]@{
            Version = ([string]$r.tag_name).TrimStart('v'); Name = [string]$a.name; Url = [string]$a.browser_download_url
            Digest = [string]$a.digest; Size = [long]$a.size; Downloads = [int]$a.download_count
            Date = ([datetime]$r.published_at).ToString('yyyy-MM-dd'); Notes = [string]$r.body; Page = [string]$r.html_url
            PreRelease = [bool]$r.prerelease
        }
    }
    $null
}

$CacheFile = Join-Path $Home_ 'catalog.json'
function Read-Cache {
    if (-not (Test-Path $CacheFile)) { return }
    try {
        $c = Get-Content $CacheFile -Raw | ConvertFrom-Json
        $mods = @($c.mods | ForEach-Object { @{ Id = $_.Id; Title = $_.Title; Repo = $_.Repo; About = $_.About; Cls = $_.Cls } })
        if ($mods) { $script:Catalog = $mods }
        foreach ($p in $c.releases.PSObject.Properties) { $script:Releases[$p.Name] = $p.Value }
    } catch { }
}

# Ask GitHub which mods exist and what their latest releases are. Falls back to the last answer.
# Why GitHub gave no answer: it allows about 60 questions an hour per connection, which is not the same as being offline.
function Get-GitHubProblem($err) {
    $r = $err.Exception.Response
    if ($r -and [int]$r.StatusCode -in 403, 429) {
        $when = 'in an hour at most'
        try { $when = 'after ' + [DateTimeOffset]::FromUnixTimeSeconds([long]$r.Headers['X-RateLimit-Reset']).ToLocalTime().ToString('HH:mm') } catch { }
        return "GitHub only answers so many questions an hour and that is used up: showing the last known list. Press Refresh again $when."
    }
    if ($r) { return "GitHub answered with an error ($([int]$r.StatusCode)): showing the last known list. Press Refresh to try again." }
    'Could not reach GitHub: showing the last known list. Press Refresh to try again.'
}
function Update-Catalog([switch]$Force) {
    # GitHub allows about 60 questions an hour: reuse a recent answer unless the player pressed Refresh
    if (-not $Force -and (Test-Path $CacheFile) -and ((Get-Date) - (Get-Item $CacheFile).LastWriteTime).TotalMinutes -lt 10) { Read-Cache; $script:FromCache = $false; return }
    try {
        $mods = @()
        $rels = @{}
        foreach ($repo in @(Invoke-GitHub "https://api.github.com/users/$Owner/repos?per_page=100")) {
            if (@($repo.topics) -notcontains $Topic) { continue }
            try { $m = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/$($repo.full_name)/$($repo.default_branch)/mod.json" -Headers $Headers -TimeoutSec 20 }
            catch { continue }
            if ($m -is [string]) { $m = $m.TrimStart([char]0xFEFF) | ConvertFrom-Json }
            if ($m.name -notmatch '^[A-Za-z0-9_\-]+$' -or -not $m.cls) { continue }     # the name becomes a folder name
            $rel = Request-Release $repo.full_name
            if (-not $rel) { continue }
            $title = if ($m.title) { [string]$m.title } else { [string]$repo.name }
            $about = if ($m.about) { [string]$m.about } else { [string]$repo.description }
            $mods += @{ Id = [string]$m.name; Title = $title; Repo = [string]$repo.full_name; About = $about; Cls = [string]$m.cls }
            $rels[[string]$repo.full_name] = $rel
        }
        if (-not $mods) { throw 'no mods listed' }
        try { $self = Request-Release $LoaderRepo; if ($self) { $rels[$LoaderRepo] = $self } } catch { }
        $script:Catalog = @($mods | Sort-Object { $_.Title })
        $script:Releases = $rels
        $script:FromCache = $false
        New-Item -ItemType Directory -Force $Home_ | Out-Null
        @{ mods = @($script:Catalog | ForEach-Object { [pscustomobject]$_ }); releases = $rels } | ConvertTo-Json -Depth 5 | Set-Content $CacheFile -Encoding UTF8
    }
    catch { $script:FromCache = $true; $script:CacheWhy = Get-GitHubProblem $_; Read-Cache }
}

function Get-LatestRelease($entry) {
    if (-not $entry) { return $null }
    if ($script:Releases.ContainsKey($entry.Repo)) { return $script:Releases[$entry.Repo] }
    try { $r = Request-Release $entry.Repo; if ($r) { $script:Releases[$entry.Repo] = $r }; return $r } catch { }
    $null
}

# ---- The loader updating itself -------------------------------------------------------------------
$LoaderDir = Split-Path -Parent $PSScriptRoot
function Get-LoaderVersion { $f = Join-Path $LoaderDir 'VERSION'; if (Test-Path $f) { (Get-Content $f -Raw).Trim() } else { '0.0.0' } }
function Get-LoaderUpdate {
    $r = $script:Releases[$LoaderRepo]
    if (-not $r) { return $null }
    try { if ([version]$r.Version -gt [version](Get-LoaderVersion)) { return $r } } catch { }
    $null
}
function Save-Download($rel, [string]$zip) {
    if ($env:VMM_LOCAL_ZIPS) { Copy-Item (Join-Path $env:VMM_LOCAL_ZIPS $rel.Name) $zip -Force }
    else { $ProgressPreference = 'SilentlyContinue'; Invoke-WebRequest -UseBasicParsing -Uri $rel.Url -OutFile $zip -Headers $Headers }
    if ($rel.Digest -like 'sha256:*') {
        if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $rel.Digest.Substring(7)) {
            Remove-Item -LiteralPath $zip -Force
            throw 'The download does not match the published file. Nothing was changed. Try again.'
        }
    }
    else { Write-Host 'WARNING: no checksum published for this release, skipped verification.' }
}
# Replaces the loader's own files with the newest release (its scripts are already loaded, so this is safe).
function Update-Loader {
    $rel = Get-LoaderUpdate
    if (-not $rel) { throw 'The loader is already up to date.' }
    $work = Join-Path $Home_ 'self-update'
    if (Test-Path $work) { Remove-Item -LiteralPath $work -Recurse -Force }
    New-Item -ItemType Directory -Force $work | Out-Null
    $zip = Join-Path $work $rel.Name
    Save-Download $rel $zip
    Expand-Archive -LiteralPath $zip -DestinationPath "$work\new" -Force
    $new = Get-ChildItem "$work\new" -Recurse -Filter Manager.ps1 | Select-Object -First 1
    if (-not $new) { throw 'The download does not contain the loader. Nothing was changed.' }
    Copy-Item (Join-Path (Split-Path -Parent $new.Directory.FullName) '*') $LoaderDir -Recurse -Force
}

function Find-PackageRoot([string]$dir) {
    $b = Get-ChildItem $dir -Recurse -Filter Build.ps1 -ErrorAction SilentlyContinue | Where-Object { $_.Directory.Name -eq 'scripts' } | Select-Object -First 1
    if ($b) { return (Split-Path (Split-Path $b.FullName)) }
    $null
}

# The shared installer's own version, from the "# installer-version: N" line in its Build.ps1: the newest copy drives the build.
# A package without the line counts as 0, so it never wins over a marked one.
function Get-InstallerVersion([string]$root) {
    if (-not $root) { return 0.0 }
    $f = Join-Path $root 'scripts\Build.ps1'
    if (-not (Test-Path $f)) { return 0.0 }
    $m = [regex]::Match((Get-Content $f -Raw), 'installer-version:\s*([0-9]+(?:\.[0-9]+)?)')
    if ($m.Success) { return [double]$m.Groups[1].Value }
    0.0
}

# Folder (the one holding mod.json, src, scripts) of the newest copy of a mod, downloading it if needed.
# $env:VMM_LOCAL_ZIPS (testing only): folder holding the release zips, used instead of downloading.
function Get-Package([string]$id) {
    $e = Get-CatalogEntry $id
    if (-not $e) { throw "Unknown mod: $id. Check the name and try again." }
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
    # A release without a digest is recorded as such, never as an empty marker a later run would trust.
    $stamp = if ($rel.Digest) { $rel.Digest } else { 'no checksum published' }
    $marked = if (Test-Path $mark) { ([string](Get-Content $mark -Raw)).Trim() } else { '' }
    if ($root -and $marked -eq $stamp) { return $root }

    New-Item -ItemType Directory -Force $base | Out-Null
    $zip = Join-Path $base $rel.Name
    Write-Host ("Downloading {0} {1} ({2:N1} MB) from github.com/{3}..." -f $e.Title, $rel.Version, ($rel.Size / 1MB), $e.Repo)
    Save-Download $rel $zip
    if (Test-Path $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force
    Remove-Item -LiteralPath $zip -Force
    $root = Find-PackageRoot $dest
    if (-not $root) { throw "The $($e.Title) download has no installer in it." }
    Set-Content $mark $stamp -Encoding ASCII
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
    # Only this run's lines count: a trailing warning must not decide the result. A fixed RESULT=<value>
    # marker wins when the installer writes one; otherwise Build.ps1's "date  mod  result  action" line.
    $new = @($lines | Select-Object -Skip $before)
    $mark = @($new | ForEach-Object { if ($_ -match '^\s*RESULT=(.+?)\s*$') { $Matches[1] } })
    if ($mark) { return $mark[-1] }
    $row = @($new | ForEach-Object { ,@($_ -split '\s{2,}') } | Where-Object { $_.Count -ge 4 -and $_[3] -eq $action })[-1]
    if (-not $row) { return 'FAILED' }
    $row[2]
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
    $unknown = @($ids | Where-Object { -not (Get-CatalogEntry $_) })
    if ($unknown) { throw "Unknown mod: $($unknown -join ', ')." }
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
    # The newest installer drives the build: each package declares its version in its Build.ps1. The id breaks ties.
    $driver = @($all | Sort-Object { Get-InstallerVersion $roots[$_] }, { $_ })[-1]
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
    if (-not $ids) {
        # Putting the original file back removes every other mod too: ask before doing that.
        $titles = ($old | ForEach-Object { (Get-CatalogEntry $_).Title }) -join ', '
        $answer = Read-Host "`n$titles came from an older download and cannot be removed on its own.`nPutting the original game file back removes ALL mods (your saved data is kept).`nType YES to continue, or press Enter to cancel"
        if ($answer -ne 'YES') { Write-Host 'Nothing was changed.'; return }
        Reset-Game; return
    }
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
    # The original script file saved by the installer (stock) is enough on its own: restore it without a download.
    $stock = Join-Path $Kit 'stock\PrecompiledScript.Cache'
    $stateFile = Join-Path $Kit 'stock\state.json'
    $live = Get-GameScriptFile
    # Only when the live file is exactly the one our installer built (no game update or other tool since) and the
    # saved original is intact. Anything else goes through the installer, which checks the game version.
    $saved = if (Test-Path $stateFile) { Get-Content $stateFile -Raw | ConvertFrom-Json }
    if ($live -and (Test-Path $live) -and (Test-Path $stock) -and $saved -and $saved.mergedSha -and
        (Get-FileHash $live -Algorithm SHA256).Hash -eq $saved.mergedSha -and (Get-FileHash $stock -Algorithm SHA256).Hash -eq $saved.stockSha) {
        Copy-Item $stock $live -Force
        $s = Get-Content $stateFile -Raw | ConvertFrom-Json
        $s.mergedSha = ''; $s.installedBuildId = ''
        $s | ConvertTo-Json | Set-Content $stateFile -Encoding UTF8
        $launchDir = Join-Path $env:LOCALAPPDATA 'VHOLUME\Saved\VHOLUME-Mods'
        foreach ($d in (Get-ChildItem $ModsDir -Directory -ErrorAction SilentlyContinue)) {
            Remove-Item (Join-Path $launchDir "Remove-$($d.Name).cmd") -Force -ErrorAction SilentlyContinue
            Remove-Item $d.FullName -Recurse -Force
        }
        Remove-Item (Join-Path $launchDir 'Reset-Game.cmd') -Force -ErrorAction SilentlyContinue
        Write-Host 'All mods are removed. The original game script file is back.'
        return
    }
    $id = if (Get-CatalogEntry 'GhostView') { 'GhostView' } else { $Catalog[0].Id }     # GhostView: smallest download
    $root = Get-Package $id
    $result = Invoke-Installer $root 'Reset'
    if ($result -ne 'RESET') { throw 'The reset did not finish (see above). In Steam: VHOLUME > Properties > Installed Files > Verify integrity of game files.' }
}

Read-Cache
