<#
    DEvM - scripts/common/management.ps1
    Profiles (built-in and custom), tool search, configuration backup and restore,
    settings editor, read-only PATH report.
    Depends on: config.ps1

    Not implemented (documented honestly): offline installation; editing PATH or
    environment variables. DEvM only reports PATH; it never changes it.
    Nothing here deletes user data. Restore and settings changes make a safety copy first.
#>

# ---------------------------------------------------------------- profiles

function Get-DEvMProfileToolIds {
    <#
    .SYNOPSIS
        Returns the tool ids of a profile ("*" expands to every tool). Throws if unknown.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$ProfileName)
    $p = $Config.Profiles | Where-Object { [string]$_.name -eq $ProfileName } | Select-Object -First 1
    if (-not $p) { throw "Unknown profile: '$ProfileName'" }
    if ($p.tools -is [string]) { return @($Config.Tools | ForEach-Object { [string]$_.id }) }
    return @($p.tools | ForEach-Object { [string]$_ })
}

function Get-DEvMCustomProfilePath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    return (Join-Path (Join-Path $Root 'config') 'profiles.local.json')
}

function Read-DEvMCustomProfileList {
    # Returns the profile objects stored in profiles.local.json (empty when the file is missing).
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)
    $path = Get-DEvMCustomProfilePath -Root $Root
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @() }
    $doc = Read-DEvMJsonFile -Path $path
    return @($doc.profiles | Where-Object { $null -ne $_ })
}

function Write-DEvMCustomProfileList {
    # Writes the custom profile file; an existing file is copied to .bak-<time> first.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root, [object[]]$Profiles = @())
    $path = Get-DEvMCustomProfilePath -Root $Root
    if (Test-Path -LiteralPath $path) {
        Copy-Item -LiteralPath $path -Destination ($path + '.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -ErrorAction Stop
    }
    $list = @()
    foreach ($p in $Profiles) { $list += [ordered]@{ name = [string]$p.name; tools = [string[]]@($p.tools) } }
    $doc = [ordered]@{ schemaVersion = 1; profiles = $list }
    [System.IO.File]::WriteAllText($path, ($doc | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
}

function Test-DEvMProfileName {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Name)
    return (-not [string]::IsNullOrWhiteSpace($Name) -and $Name -cmatch '^[A-Za-z0-9][A-Za-z0-9 \-_/\.]{0,47}$')
}

function Save-DEvMCustomProfile {
    <#
    .SYNOPSIS
        Creates or replaces a custom profile. Built-in profile names cannot be used.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string[]]$ToolIds)
    if (-not (Test-DEvMProfileName -Name $Name)) { throw "Invalid profile name '$Name' (letters, digits, space, - _ / . ; up to 48 characters)." }
    $builtin = @($Config.Profiles | Where-Object { -not $_.custom } | ForEach-Object { [string]$_.name })
    if ($builtin -contains $Name) { throw "'$Name' is a built-in profile name. Choose another name." }
    $ids = @($ToolIds | Where-Object { $_ } | Select-Object -Unique)
    if ($ids.Count -eq 0) { throw 'A profile needs at least one tool.' }
    $known = @($Config.Tools | ForEach-Object { [string]$_.id })
    foreach ($id in $ids) { if ($known -notcontains $id) { throw "Unknown tool id: '$id'" } }

    $existing = @(Read-DEvMCustomProfileList -Root $Config.Root | Where-Object { [string]$_.name -ne $Name })
    $new = [pscustomobject]@{ name = $Name; tools = $ids }
    Write-DEvMCustomProfileList -Root $Config.Root -Profiles (@($existing) + $new)
}

function Remove-DEvMCustomProfile {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Name)
    $all = @(Read-DEvMCustomProfileList -Root $Config.Root)
    if (@($all | Where-Object { [string]$_.name -eq $Name }).Count -eq 0) { throw "No custom profile named '$Name'." }
    Write-DEvMCustomProfileList -Root $Config.Root -Profiles @($all | Where-Object { [string]$_.name -ne $Name })
}

function Export-DEvMCustomProfiles {
    # Copies the custom profile file to Path. Refuses to overwrite an existing file.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Path)
    $src = Get-DEvMCustomProfilePath -Root $Config.Root
    if (-not (Test-Path -LiteralPath $src)) { throw 'There are no custom profiles to export.' }
    if (Test-Path -LiteralPath $Path) { throw "Target already exists, not overwriting: $Path" }
    Copy-Item -LiteralPath $src -Destination $Path -ErrorAction Stop
}

function Import-DEvMCustomProfiles {
    <#
    .SYNOPSIS
        Imports profiles from a JSON file. Profiles with invalid content or a name that already
        exists (built-in or custom) are skipped, never overwritten.
    .OUTPUTS
        PSCustomObject: Added (string[]), Skipped (string[])
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Path)
    $doc = Read-DEvMJsonFile -Path $Path
    $incoming = @($doc.profiles | Where-Object { $null -ne $_ })
    $existing = @(Read-DEvMCustomProfileList -Root $Config.Root)
    $taken = @($Config.Profiles | ForEach-Object { [string]$_.name })
    $added = @(); $skipped = @(); $keep = @($existing)
    foreach ($p in $incoming) {
        $name = [string](Get-DEvMProp $p 'name' '')
        $errs = @(Test-DEvMProfiles -Profiles @($p) -Tools $Config.Tools)
        if (-not (Test-DEvMProfileName -Name $name)) { $skipped += "$name (invalid name)"; continue }
        if ($errs.Count -gt 0) { $skipped += "$name ($($errs[0]))"; continue }
        if ($p.tools -is [string]) { $skipped += "$name (use an explicit tool list)"; continue }
        if ($taken -contains $name) { $skipped += "$name (name already exists)"; continue }
        $keep += [pscustomobject]@{ name = $name; tools = @($p.tools) }
        $taken += $name
        $added += $name
    }
    if ($added.Count -gt 0) { Write-DEvMCustomProfileList -Root $Config.Root -Profiles $keep }
    return [pscustomobject]@{ Added = $added; Skipped = $skipped }
}

function Sync-DEvMConfigProfiles {
    # Reloads profiles (and warnings) into an already loaded config object.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $fresh = Import-DEvMConfig -Root $Config.Root
    $Config.Profiles = $fresh.Profiles
    $Config.Warnings = $fresh.Warnings
}

# ---------------------------------------------------------------- tool search

function Search-DEvMTool {
    <#
    .SYNOPSIS
        Case-insensitive search over id, name, description, category and support. All words must match.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [AllowNull()][AllowEmptyString()][string]$Query)
    $words = @($Query -split '\s+' | Where-Object { $_ })
    if ($words.Count -eq 0) { return @() }
    $catNames = @{}
    foreach ($c in $Config.Categories) { $catNames[[string]$c.id] = [string]$c.name }
    $out = @()
    foreach ($t in $Config.Tools) {
        $hay = ('{0} {1} {2} {3} {4}' -f $t.id, $t.name, $t.description, $catNames[[string]$t.category], $t.support).ToLowerInvariant()
        $all = $true
        foreach ($w in $words) {
            if (-not $hay.Contains($w.ToLowerInvariant())) { $all = $false; break }
        }
        if ($all) { $out += $t }
    }
    return $out
}

# ---------------------------------------------------------------- backup and restore

function Backup-DEvMConfig {
    <#
    .SYNOPSIS
        Copies DEvM's own config files (and a few safe user files) into a new timestamped folder.
        Never overwrites and never deletes. Credential files are deliberately excluded
        (SSH keys, ~/.kube/config, cloud CLI credentials, .git-credentials).
    .OUTPUTS
        PSCustomObject: Destination, Copied (string[]), Skipped (string[])
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$BackupDirectory,
        [string]$UserHome = $HOME,
        [switch]$IncludeUserConfigs
    )
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = Join-Path $BackupDirectory "config-$stamp"
    $n = 1
    while (Test-Path -LiteralPath $dest) { $dest = Join-Path $BackupDirectory "config-$stamp-$n"; $n++ }
    New-Item -ItemType Directory -Path $dest -Force | Out-Null

    $copied = @()
    $skipped = @()
    $sources = @()
    foreach ($f in @('settings.json', 'tools.json', 'profiles.json', 'profiles.local.json')) {
        $sources += [pscustomobject]@{ Path = (Join-Path (Join-Path $Root 'config') $f); Target = "devm-config\$f" }
    }
    if ($IncludeUserConfigs) {
        $sources += [pscustomobject]@{ Path = (Join-Path $UserHome '.gitconfig'); Target = 'user\.gitconfig' }
        $sources += [pscustomobject]@{ Path = (Join-Path (Join-Path $UserHome '.ssh') 'config'); Target = 'user\ssh-config' }
    }
    foreach ($s in $sources) {
        if (-not (Test-Path -LiteralPath $s.Path -PathType Leaf)) { $skipped += "$($s.Path) (not found)"; continue }
        try {
            $target = Join-Path $dest $s.Target
            $parent = Split-Path -Parent $target
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            Copy-Item -LiteralPath $s.Path -Destination $target -ErrorAction Stop
            $copied += $s.Path
        }
        catch { $skipped += "$($s.Path) ($($_.Exception.Message))" }
    }
    return [pscustomobject]@{ Destination = $dest; Copied = $copied; Skipped = $skipped }
}

function Get-DEvMBackups {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$BackupDirectory)
    if (-not (Test-Path -LiteralPath $BackupDirectory)) { return @() }
    $rows = @()
    foreach ($d in @(Get-ChildItem -LiteralPath $BackupDirectory -Directory | Where-Object { $_.Name -like 'config-*' } | Sort-Object Name -Descending)) {
        $rows += [pscustomobject]@{
            Name  = $d.Name
            Path  = $d.FullName
            Files = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File).Count
        }
    }
    return $rows
}

function Get-DEvMRestorePlan {
    <#
    .SYNOPSIS
        Compares a backup with the current files. Action: Restore (target missing),
        Unchanged (identical) or Conflict (target exists and differs). Read-only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$BackupPath,
        [string]$UserHome = $HOME
    )
    if (-not (Test-Path -LiteralPath $BackupPath -PathType Container)) { throw "Backup folder not found: $BackupPath" }
    $base = $BackupPath.TrimEnd('\', '/')
    $allowedConfig = @('settings.json', 'tools.json', 'profiles.json', 'profiles.local.json')
    $rows = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $BackupPath -Recurse -File)) {
        $rel = ($file.FullName.Substring($base.Length + 1)) -replace '/', '\'
        $target = $null
        if ($rel -like 'devm-config\*') {
            $leaf = Split-Path -Leaf $rel
            if ($allowedConfig -contains $leaf) { $target = Join-Path (Join-Path $Root 'config') $leaf }
        }
        elseif ($rel -eq 'user\.gitconfig') { $target = Join-Path $UserHome '.gitconfig' }
        elseif ($rel -eq 'user\ssh-config') { $target = Join-Path (Join-Path $UserHome '.ssh') 'config' }
        if (-not $target) { continue }

        $action = 'Restore'
        if (Test-Path -LiteralPath $target -PathType Leaf) {
            $same = ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash)
            if ($same) { $action = 'Unchanged' } else { $action = 'Conflict' }
        }
        $rows += [pscustomobject]@{ Source = $file.FullName; Target = $target; Relative = $rel; Action = $action }
    }
    return $rows
}

function Restore-DEvMBackup {
    <#
    .SYNOPSIS
        Restores files from a backup. Missing files are restored. Files that exist and differ are
        only replaced with -AllowOverwrite, and a safety copy (.before-restore-<time>) is made first.
    .OUTPUTS
        Rows: Target, Status (Restored, Overwritten, WouldRestore, WouldOverwrite, SkippedConflict, Unchanged, Failed), Detail
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$BackupPath,
        [string]$UserHome = $HOME,
        [switch]$AllowOverwrite,
        [switch]$DryRun
    )
    $plan = @(Get-DEvMRestorePlan -Root $Root -BackupPath $BackupPath -UserHome $UserHome)
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $rows = @()
    foreach ($item in $plan) {
        $status = ''; $detail = ''
        try {
            switch ($item.Action) {
                'Unchanged' { $status = 'Unchanged' }
                'Restore' {
                    if ($DryRun) { $status = 'WouldRestore' }
                    else {
                        $parent = Split-Path -Parent $item.Target
                        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
                        Copy-Item -LiteralPath $item.Source -Destination $item.Target -ErrorAction Stop
                        $status = 'Restored'
                    }
                }
                'Conflict' {
                    if (-not $AllowOverwrite) { $status = 'SkippedConflict'; $detail = 'exists and differs; overwrite not allowed' }
                    elseif ($DryRun) { $status = 'WouldOverwrite' }
                    else {
                        $safety = $item.Target + '.before-restore-' + $stamp
                        Copy-Item -LiteralPath $item.Target -Destination $safety -ErrorAction Stop
                        Copy-Item -LiteralPath $item.Source -Destination $item.Target -Force -ErrorAction Stop
                        $status = 'Overwritten'; $detail = "previous file saved as $safety"
                    }
                }
            }
        }
        catch { $status = 'Failed'; $detail = $_.Exception.Message }
        $rows += [pscustomobject]@{ Target = $item.Target; Status = $status; Detail = $detail }
    }
    return $rows
}

# ---------------------------------------------------------------- settings

$script:DEvMEditableSettings = [ordered]@{
    dryRunByDefault      = 'bool'
    saveReportsByDefault = 'bool'
    logLevel             = 'level'
    defaultDistro        = 'distro'
    minimumRamGB         = 'number'
    minimumDiskGB        = 'number'
}

function Get-DEvMEditableSettingNames {
    [CmdletBinding()]
    param()
    return @($script:DEvMEditableSettings.Keys)
}

function ConvertTo-DEvMSettingValue {
    # Validates and converts text for a setting. Throws a clear message on invalid input.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    if (-not $script:DEvMEditableSettings.Contains($Name)) {
        throw "Setting '$Name' cannot be changed here. Editable: $((Get-DEvMEditableSettingNames) -join ', ')"
    }
    switch ($script:DEvMEditableSettings[$Name]) {
        'bool' {
            if ($Value -match '^(true|yes|on|1)$') { return $true }
            if ($Value -match '^(false|no|off|0)$') { return $false }
            throw "'$Name' must be true or false."
        }
        'level' {
            $v = $Value.ToUpper()
            if (@('DEBUG', 'INFO', 'WARN', 'ERROR') -notcontains $v) { throw "'$Name' must be DEBUG, INFO, WARN or ERROR." }
            return $v
        }
        'distro' {
            if (-not (Test-DEvMSafeIdentifier -Value $Value -Kind distro)) { throw "'$Name' is not a valid distribution name." }
            return $Value
        }
        'number' {
            $n = 0.0
            if (-not [double]::TryParse($Value, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { throw "'$Name' must be a number." }
            if ($n -lt 1 -or $n -gt 100000) { throw "'$Name' must be between 1 and 100000." }
            return $n
        }
    }
}

function Set-DEvMSetting {
    <#
    .SYNOPSIS
        Changes one allowlisted setting in config\settings.json after copying the file to .bak-<time>.
        Also updates the in-memory config when Config is given.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value,
        $Config = $null
    )
    $converted = ConvertTo-DEvMSettingValue -Name $Name -Value $Value
    $path = Join-Path (Join-Path $Root 'config') 'settings.json'
    $obj = Read-DEvMJsonFile -Path $path
    Copy-Item -LiteralPath $path -Destination ($path + '.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -ErrorAction Stop
    $obj | Add-Member -NotePropertyName $Name -NotePropertyValue $converted -Force
    [System.IO.File]::WriteAllText($path, ($obj | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    if ($null -ne $Config) { $Config.Settings | Add-Member -NotePropertyName $Name -NotePropertyValue $converted -Force }
    return $converted
}

# ---------------------------------------------------------------- PATH

function Get-DEvMPathReport {
    <#
    .SYNOPSIS
        Read-only PATH review for Machine and User scope: existence and duplicates.
    #>
    [CmdletBinding()]
    param()
    if ($env:OS -ne 'Windows_NT') { return @() }
    $rows = @()
    $seen = @{}
    foreach ($scope in @('Machine', 'User')) {
        $value = [Environment]::GetEnvironmentVariable('Path', $scope)
        foreach ($entry in @($value -split ';' | Where-Object { $_ })) {
            $expanded = [Environment]::ExpandEnvironmentVariables($entry)
            $key = $expanded.TrimEnd('\').ToLowerInvariant()
            $dup = $seen.ContainsKey($key)
            $seen[$key] = $true
            $rows += [pscustomobject]@{
                Scope     = $scope
                Entry     = $entry
                Exists    = (Test-Path -LiteralPath $expanded)
                Duplicate = $dup
            }
        }
    }
    return $rows
}
