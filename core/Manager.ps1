# The window. Buttons start this same script again with -Do in a console window, so the player sees what
# is happening and can answer any question the mod's installer asks.
param([ValidateSet('', 'install', 'uninstall', 'reset')][string]$Do = '', [string]$Mods = '', [string]$Picture = '')
. (Join-Path $PSScriptRoot 'Core.ps1')

if ($Do) {
    try {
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
$form.ClientSize = New-Object System.Drawing.Size(752, 350)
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
[void]$list.Columns.Add('Mod', 130)
[void]$list.Columns.Add('Installed', 90)
[void]$list.Columns.Add('Status', 100)
[void]$list.Columns.Add('Latest', 70)
[void]$list.Columns.Add('What it does', 330)
$form.Controls.Add($list)

function New-Button([string]$text, [int]$x, [int]$w) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.SetBounds($x, 272, $w, 34); $form.Controls.Add($b); $b
}
$btnInstall = New-Button 'Install / Update' 14 160
$btnRemove  = New-Button 'Uninstall' 184 120
$btnRefresh = New-Button 'Refresh' 314 90
$btnReset   = New-Button 'Reset game (no mods)' 548 190

$foot = New-Object System.Windows.Forms.Label
$foot.SetBounds(14, 316, 724, 24)
$foot.ForeColor = [System.Drawing.Color]::DimGray
$foot.Text = 'Close VHOLUME first. A game window opens and closes by itself while mods are built.'
$form.Controls.Add($foot)

$buttons = @($btnInstall, $btnRemove, $btnRefresh, $btnReset)

function Update-View {
    $list.Items.Clear()
    $offline = $false; $newer = $false
    $state = Get-GameState
    foreach ($e in $Catalog) {
        $status = Get-ModStatus $state $e.Id
        $have = Get-InstalledVersion $e.Id
        $rel = Get-LatestRelease $e
        $latest = if ($rel) { $rel.Version } else { $offline = $true; '-' }
        if ($status -eq 'Installed' -and $rel -and $have -ne $rel.Version) { $status = 'Update ready'; $newer = $true }
        $item = New-Object System.Windows.Forms.ListViewItem($e.Title)
        [void]$item.SubItems.Add($(if ($have) { $have } else { '-' }))
        [void]$item.SubItems.Add($(if ($status) { $status } else { '-' }))
        [void]$item.SubItems.Add($latest)
        [void]$item.SubItems.Add($e.About)
        $item.Tag = $e.Id
        $item.Checked = [bool]$status
        [void]$list.Items.Add($item)
    }
    $msg = @(Get-Problems $state)
    if ($newer) { $msg += 'A newer version is available: press Install / Update.' }
    if ($offline) { $msg += 'Could not reach GitHub, so latest versions are unknown. Press Refresh to try again.' }
    if (-not $msg) { $msg = @('No problems found. Tick the mods you want, then press a button.') }
    $btnInstall.Enabled = -not @($msg | Where-Object { $_.StartsWith('CONFLICT') })
    $head.Text = $msg -join "`n"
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
    Update-View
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
$btnRefresh.Add_Click({ Update-View })

if ($Picture) {
    # testing only: draw the window to an image without showing it
    Update-View
    $form.StartPosition = 'Manual'; $form.Location = New-Object System.Drawing.Point(-3000, -3000); $form.ShowInTaskbar = $false
    $form.Show()
    [System.Windows.Forms.Application]::DoEvents()
    $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
    $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
    $bmp.Save($Picture); $form.Close()
    return
}
$form.Add_Shown({ $head.Text = 'Checking for the latest versions...'; $form.Refresh(); Update-View })
[void]$form.ShowDialog()
