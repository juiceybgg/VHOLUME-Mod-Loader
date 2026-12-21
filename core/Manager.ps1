# The window. Buttons start this same script again with -Do in a console window, so the player sees what
# is happening and can answer any question the mod's installer asks.
param([ValidateSet('', 'install', 'uninstall', 'reset')][string]$Do = '', [string]$Mods = '', [string]$Picture = '')
. (Join-Path $PSScriptRoot 'Core.ps1')

if ($Do) {
    try {
        Update-Catalog
        $ids = @($Mods -split ',' | Where-Object { $_ })
        switch ($Do) {
            'install'   { Install-Mods $ids;   Write-Host "`nDone. Your mods are installed." -ForegroundColor Green }
            'uninstall' { Uninstall-Mods $ids; Write-Host "`nDone. Removed." -ForegroundColor Green }
            'reset'     { Reset-Game;          Write-Host "`nDone. The game is back to normal, with no mods." -ForegroundColor Green }
        }
    }
    catch { Write-Host "`n$_" -ForegroundColor Red }
    Write-Host ''
    Read-Host 'Press Enter to close this window' | Out-Null
    return
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object System.Windows.Forms.Form
$form.Text = 'VHOLUME Mod Loader'
$form.ClientSize = New-Object System.Drawing.Size(752, 520)
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

$head = New-Object System.Windows.Forms.Label
$head.SetBounds(14, 8, 724, 96)
$form.Controls.Add($head)

$list = New-Object System.Windows.Forms.ListView
$list.SetBounds(14, 108, 724, 150)
$list.View = 'Details'; $list.CheckBoxes = $true; $list.FullRowSelect = $true; $list.HeaderStyle = 'Nonclickable'
[void]$list.Columns.Add('Mod', 145)
[void]$list.Columns.Add('Installed', 70)
[void]$list.Columns.Add('Latest', 60)
[void]$list.Columns.Add('Released', 90)
[void]$list.Columns.Add('Status', 165)
[void]$list.Columns.Add('What it does', 190)
$form.Controls.Add($list)

function New-Button([string]$text, [int]$x, [int]$w) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.SetBounds($x, 442, $w, 34); $form.Controls.Add($b); $b
}
$btnInstall = New-Button 'Install / Update' 14 160
$btnRemove  = New-Button 'Uninstall' 184 120
$btnRefresh = New-Button 'Refresh' 314 90
$btnReset   = New-Button 'Reset game (no mods)' 548 190

$foot = New-Object System.Windows.Forms.Label
$foot.SetBounds(14, 486, 724, 24)
$foot.ForeColor = [System.Drawing.Color]::DimGray
$foot.AutoEllipsis = $true
$foot.Text = 'Close VHOLUME first. A game window opens and closes by itself while mods are built.'
$form.Controls.Add($foot)

$details = New-Object System.Windows.Forms.TextBox
$details.SetBounds(14, 266, 724, 164)
$details.Multiline = $true; $details.ReadOnly = $true; $details.ScrollBars = 'Vertical'; $details.BackColor = [System.Drawing.Color]::White
$form.Controls.Add($details)

$btnPage = New-Button 'Mod page' 412 90
$btnSelf = New-Object System.Windows.Forms.Button
$btnSelf.SetBounds(548, 482, 190, 30); $btnSelf.Visible = $false; $form.Controls.Add($btnSelf)

function Show-Details {
    $item = @($list.SelectedItems) | Select-Object -First 1
    if (-not $item) { $details.Text = 'Click a mod to see what is new in it.'; return }
    $e = Get-CatalogEntry ([string]$item.Tag)
    $r = if ($e -and $script:Releases.ContainsKey($e.Repo)) { $script:Releases[$e.Repo] } else { $null }   # no network from a click
    if (-not $r) { $details.Text = "$($e.Title)`r`nNo release information (GitHub not reached)."; return }
    $kind = if ($r.PreRelease) { ' (test build)' } else { '' }
    $notes = $r.Notes -replace '\[([^\]]+)\]\([^)]+\)', '$1' -replace '(?m)^#+\s*', '' -replace '\*\*|`', ''
    $details.Text = "$($e.Title) $($r.Version)$kind`r`nReleased $($r.Date)  |  $([math]::Round($r.Size / 1MB, 1)) MB  |  downloaded $($r.Downloads) times`r`n`r`n" + (($notes -split "`r?`n") -join "`r`n")
}
$list.Add_SelectedIndexChanged({ Show-Details })
$btnPage.Add_Click({
    $item = @($list.SelectedItems) | Select-Object -First 1
    if ($item) { Start-Process "https://github.com/$((Get-CatalogEntry ([string]$item.Tag)).Repo)" }
    else { Start-Process "https://github.com/$LoaderRepo" }
})
$btnSelf.Add_Click({
    $r = Get-LoaderUpdate
    if (-not $r) { return }
    if ([System.Windows.Forms.MessageBox]::Show("Update the loader to $($r.Version)?`nIt downloads from github.com/$LoaderRepo and reopens.", $form.Text, 'YesNo') -ne 'Yes') { return }
    try { Update-Loader }
    catch { [void][System.Windows.Forms.MessageBox]::Show("$_", $form.Text); return }
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File `"$PSCommandPath`""
    $form.Close()
})

$buttons = @($btnInstall, $btnRemove, $btnRefresh, $btnReset)

# GitHub must never be asked on the window thread: it answers slowly and the window would freeze.
$script:RefreshPs = $null; $script:RefreshRun = $null
function Start-CatalogRefresh([bool]$Force) {
    if ($script:RefreshRun -and -not $script:RefreshRun.IsCompleted) { return }    # one at a time
    $btnInstall.Enabled = $false; $btnRemove.Enabled = $false; $btnRefresh.Enabled = $false
    $head.Text = 'Checking GitHub for the latest versions... (the window stays usable)'
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($root, $force)
        . (Join-Path $root 'Core.ps1')
        Update-Catalog -Force:$force
        [pscustomobject]@{ Catalog = @($script:Catalog); Releases = $script:Releases; FromCache = $script:FromCache; CacheWhy = $script:CacheWhy }
    }).AddArgument($PSScriptRoot).AddArgument($Force)
    $script:RefreshPs = $ps; $script:RefreshRun = $ps.BeginInvoke()
    $refreshTimer.Start()
}
$refreshTimer = New-Object System.Windows.Forms.Timer
$refreshTimer.Interval = 200
$refreshTimer.Add_Tick({
    if (-not $script:RefreshRun -or -not $script:RefreshRun.IsCompleted) { return }
    $refreshTimer.Stop()
    $r = $null
    try { $r = $script:RefreshPs.EndInvoke($script:RefreshRun) | Select-Object -First 1 }
    catch { $script:FromCache = $true }
    finally { if ($script:RefreshPs) { $script:RefreshPs.Dispose() }; $script:RefreshPs = $null; $script:RefreshRun = $null }
    if ($r) { $script:Catalog = $r.Catalog; $script:Releases = $r.Releases; $script:FromCache = $r.FromCache; $script:CacheWhy = $r.CacheWhy }
    Update-View
    $btnRemove.Enabled = $true; $btnRefresh.Enabled = $true
})

function Update-View {          # draws only: reads $Catalog / $Releases, never the network
    $list.Items.Clear()
    $updates = @()
    $state = Get-GameState
    foreach ($e in $Catalog) {
        $status = Get-ModStatus $state $e.Id
        $have = Get-InstalledVersion $e.Id
        $rel = if ($script:Releases.ContainsKey($e.Repo)) { $script:Releases[$e.Repo] } else { $null }
        $latest = if ($rel) { $rel.Version } else { '-' }
        $old = $status -and $have -and $rel -and (Test-NewerRelease $have $rel.Version)
        $gone = $status -eq 'Needs update'          # recorded, but the game file no longer contains it
        if ($old) { $updates += "$($e.Title) $have -> $($rel.Version)" }
        if ($gone) { $status = 'Not installed' + $(if ($have) { " (had $have)" }) } elseif ($old) { $status = 'UPDATE READY' }
        $item = New-Object System.Windows.Forms.ListViewItem($e.Title)
        [void]$item.SubItems.Add($(if ($have -and -not $gone) { $have } else { '-' }))
        [void]$item.SubItems.Add($latest)
        [void]$item.SubItems.Add($(if ($rel) { $rel.Date } else { '-' }))
        [void]$item.SubItems.Add($(if ($status) { $status } else { 'Not installed' }))
        [void]$item.SubItems.Add($e.About)
        $item.Tag = $e.Id
        $item.Checked = [bool]$status
        if ($old) { $item.BackColor = [System.Drawing.Color]::Moccasin }
        if ($gone) { $item.BackColor = [System.Drawing.Color]::MistyRose }
        [void]$list.Items.Add($item)
    }
    $msg = @()
    if ($updates -and -not $state.GameUpdated) { $msg += "UPDATE AVAILABLE: $($updates -join ', '). Press Install / Update." }
    $msg += @(Get-Problems $state)
    $self = Get-LoaderUpdate
    $btnSelf.Visible = [bool]$self
    if ($self) { $btnSelf.Text = "Update loader to $($self.Version)"; $msg += "A newer Mod Loader is available ($($self.Version))." }
    if ($FromCache) { $msg += $(if ($CacheWhy) { $CacheWhy } else { 'Could not reach GitHub: showing the last known list. Press Refresh to try again.' }) }
    if (-not $msg) { $msg = @('Everything is up to date. Tick the mods you want, then press Install / Update or Uninstall.') }
    $btnInstall.Enabled = -not @($msg | Where-Object { $_.StartsWith('CONFLICT') })
    $head.Text = $msg -join "`n"
    $foot.Text = "Close VHOLUME first. A game window opens and closes while mods are built.   Loader $(Get-LoaderVersion)"
    Show-Details
}

function Get-Ticked { @($list.CheckedItems | ForEach-Object { [string]$_.Tag }) }

function Start-Operation([string]$op, [string[]]$ids) {
    foreach ($b in $buttons) { $b.Enabled = $false }
    $head.Text = 'Working... follow the other window.'
    $argText = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Do $op"
    if ($ids) { $argText += " -Mods $($ids -join ',')" }
    $p = Start-Process powershell.exe -ArgumentList $argText -PassThru
    while (-not $p.HasExited) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
    foreach ($b in $buttons) { $b.Enabled = $true }
    Start-CatalogRefresh $false
}

$btnInstall.Add_Click({
    $ids = Get-Ticked
    if (-not $ids) { [void][System.Windows.Forms.MessageBox]::Show('Tick at least one mod first.', $form.Text); return }
    Start-Operation 'install' $ids
})
$btnRemove.Add_Click({
    $state = Get-GameState
    $ids = @(Get-Ticked | Where-Object { Get-ModStatus $state $_ })
    if (-not $ids) { [void][System.Windows.Forms.MessageBox]::Show('Tick an installed mod first.', $form.Text); return }
    $names = ($ids | ForEach-Object { (Get-CatalogEntry $_).Title }) -join ', '
    if ([System.Windows.Forms.MessageBox]::Show("Uninstall $names ?`nYour saved data is kept.", $form.Text, 'YesNo') -eq 'Yes') { Start-Operation 'uninstall' $ids }
})
$btnReset.Add_Click({
    if ([System.Windows.Forms.MessageBox]::Show("Remove ALL mods and put the normal game back?`nYour saved data is kept.", $form.Text, 'YesNo') -eq 'Yes') { Start-Operation 'reset' @() }
})
$btnRefresh.Add_Click({ Start-CatalogRefresh $true })

if ($Picture) {
    # testing only: draw the window to an image without showing it
    Update-Catalog
    Update-View
    if ($list.Items.Count) { $list.Items[0].Selected = $true }
    $form.StartPosition = 'Manual'; $form.Location = New-Object System.Drawing.Point(-3000, -3000); $form.ShowInTaskbar = $false
    $form.Show()
    [System.Windows.Forms.Application]::DoEvents()
    Show-Details
    $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
    $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
    $bmp.Save($Picture); $form.Close()
    return
}
$form.Add_Shown({ Read-Cache; Update-View; Start-CatalogRefresh $false })
[void]$form.ShowDialog()
