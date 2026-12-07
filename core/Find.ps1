# Finds the VHOLUME folder through Steam without ever prompting (the installers do their own asking).
function Find-GameQuiet {
    foreach ($k in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try { $v = Get-ItemProperty $k -ErrorAction Stop } catch { continue }
        foreach ($n in 'SteamPath', 'InstallPath') {
            if (-not $v.$n) { continue }
            $s = $v.$n -replace '/', '\'
            $libs = @($s)
            $vdf = "$s\steamapps\libraryfolders.vdf"
            if (Test-Path $vdf) { foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') } }
            foreach ($l in $libs) {
                if ((Test-Path "$l\steamapps\appmanifest_4131730.acf") -and (Test-Path "$l\steamapps\common\VHOLUME\VHOLUME\Binaries\Win64")) { return "$l\steamapps\common\VHOLUME" }
            }
        }
    }
    $null
}
