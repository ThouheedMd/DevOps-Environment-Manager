<#
    DEvM - scripts/common/config.ps1
    Configuration reader and manifest validation.
    Depends on: security.ps1 (identifier checks); dependencies.ps1 (cycle check, optional).
#>

function Get-DEvMProp {
    <#
    .SYNOPSIS
        Safe optional-property read: returns Default if the object or property is missing/null.
    #>
    [CmdletBinding()]
    param($Object, [Parameter(Mandatory)][string]$Name, $Default = $null)
    if ($null -eq $Object) { return $Default }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p -or $null -eq $p.Value) { return $Default }
    return $p.Value
}

function Read-DEvMJsonFile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Configuration file not found: $Path"
    }
    $text = [System.IO.File]::ReadAllText($Path)
    try { return ($text | ConvertFrom-Json) }
    catch { throw "Invalid JSON in ${Path}: $($_.Exception.Message)" }
}

function Test-DEvMToolManifest {
    <#
    .SYNOPSIS
        Validates tool manifests. Returns a string[] of error messages (empty = valid).
    #>
    [CmdletBinding()]
    param(
        [object[]]$Tools = @(),
        [object[]]$Categories = @()
    )
    $errors = New-Object 'System.Collections.Generic.List[string]'
    $ids = @{}
    $catIds = @($Categories | ForEach-Object { [string]$_.id })
    $managers = @('winget', 'apt', 'pip', 'wsl', 'manual')
    $supports = @('automated', 'manual', 'service')

    if (@($Tools).Count -eq 0) { $errors.Add('No tools are defined.') }

    foreach ($t in $Tools) {
        $id = [string](Get-DEvMProp $t 'id' '')
        if ($id -cnotmatch '^[a-z0-9][a-z0-9\-]*$') {
            $errors.Add("Invalid or missing tool id: '$id'")
            continue
        }
        $label = "tool '$id'"
        if ($ids.ContainsKey($id)) { $errors.Add("Duplicate tool id: $id") } else { $ids[$id] = $true }

        foreach ($f in @('name', 'category', 'description', 'platforms', 'package', 'support')) {
            if ($null -eq (Get-DEvMProp $t $f)) { $errors.Add("$label is missing '$f'") }
        }

        $cat = [string](Get-DEvMProp $t 'category' '')
        if ($cat -and ($catIds -notcontains $cat)) { $errors.Add("$label has unknown category '$cat'") }

        $support = [string](Get-DEvMProp $t 'support' '')
        if ($support -and ($supports -notcontains $support)) { $errors.Add("$label has invalid support '$support'") }

        $pkg = Get-DEvMProp $t 'package'
        $mgr = [string](Get-DEvMProp $pkg 'manager' '')
        if ($managers -notcontains $mgr) {
            $errors.Add("$label uses unsupported package manager '$mgr'")
        }
        else {
            if ($mgr -eq 'winget' -and -not (Test-DEvMSafeIdentifier -Value ([string](Get-DEvMProp $pkg 'id' '')) -Kind winget)) {
                $errors.Add("$label has an unsafe or missing winget id")
            }
            if ($mgr -eq 'apt' -and -not (Test-DEvMSafeIdentifier -Value ([string](Get-DEvMProp $pkg 'name' '')) -Kind apt)) {
                $errors.Add("$label has an unsafe or missing apt package name")
            }
            if ($mgr -eq 'pip' -and -not (Test-DEvMSafeIdentifier -Value ([string](Get-DEvMProp $pkg 'name' '')) -Kind pip)) {
                $errors.Add("$label has an unsafe or missing pip package name")
            }
            if ($mgr -eq 'wsl') {
                $mode = [string](Get-DEvMProp $pkg 'mode' '')
                if (@('feature', 'distro') -notcontains $mode) { $errors.Add("$label (wsl) needs mode 'feature' or 'distro'") }
                if ($mode -eq 'distro' -and -not (Test-DEvMSafeIdentifier -Value ([string](Get-DEvMProp $pkg 'distro' '')) -Kind distro)) {
                    $errors.Add("$label has an unsafe or missing distro name")
                }
            }
            if ($support -eq 'automated' -and $mgr -eq 'manual') {
                $errors.Add("$label cannot be 'automated' with manager 'manual'")
            }
            if ($support -and $support -ne 'automated' -and $mgr -ne 'manual') {
                $errors.Add("$label has manager '$mgr' but support '$support' (use support 'automated')")
            }
        }

        $verify = Get-DEvMProp $t 'verify'
        if ($support -eq 'automated' -and $null -eq $verify) {
            $errors.Add("$label is automated but has no verify block (every install must be verifiable)")
        }
        foreach ($blockName in @('verify', 'health')) {
            $block = Get-DEvMProp $t $blockName
            if ($null -ne $block) {
                if (-not (Test-DEvMSafeIdentifier -Value ([string](Get-DEvMProp $block 'command' '')) -Kind command)) {
                    $errors.Add("$label has an unsafe or missing $blockName command")
                }
                $runIn = [string](Get-DEvMProp $block 'runIn' 'windows')
                if (@('windows', 'wsl') -notcontains $runIn) { $errors.Add("$label $blockName has invalid runIn '$runIn'") }
                $rx = [string](Get-DEvMProp $block 'versionRegex' '')
                if ($rx) {
                    try { $null = [regex]::new($rx) } catch { $errors.Add("$label $blockName has an invalid versionRegex") }
                }
            }
        }
    }

    foreach ($t in $Tools) {
        $id = [string](Get-DEvMProp $t 'id' '')
        foreach ($d in @(Get-DEvMProp $t 'dependencies' @())) {
            if (-not $ids.ContainsKey([string]$d)) { $errors.Add("tool '$id' depends on unknown tool '$d'") }
            if ([string]$d -eq $id) { $errors.Add("tool '$id' depends on itself") }
        }
    }

    if (Get-Command Test-DEvMDependencyCycles -ErrorAction SilentlyContinue) {
        # Cycle detection ignores unknown ids (reported above), so it is always safe to run.
        $safeTools = @($Tools | Where-Object { $_ })
        foreach ($c in @(Test-DEvMDependencyCycles -Tools $safeTools)) { $errors.Add($c) }
    }
    return $errors.ToArray()
}

function Test-DEvMProfiles {
    <#
    .SYNOPSIS
        Validates profiles. 'tools' is either "*" (all tools) or a list of known tool ids.
    #>
    [CmdletBinding()]
    param([object[]]$Profiles = @(), [object[]]$Tools = @())
    $errors = New-Object 'System.Collections.Generic.List[string]'
    $toolIds = @($Tools | ForEach-Object { [string]$_.id })
    $names = @{}
    foreach ($p in $Profiles) {
        $name = [string](Get-DEvMProp $p 'name' '')
        if (-not $name) { $errors.Add('A profile has no name.'); continue }
        if ($names.ContainsKey($name)) { $errors.Add("Duplicate profile name: $name") } else { $names[$name] = $true }
        # Read the property directly: returning it from a function would unroll a
        # one-item array into a plain string.
        $toolsProp = $p.PSObject.Properties['tools']
        if ($null -eq $toolsProp -or $null -eq $toolsProp.Value) { $errors.Add("Profile '$name' has no tools list."); continue }
        $list = $toolsProp.Value
        if ($list -is [string]) {
            if ($list -ne '*') { $errors.Add("Profile '$name': tools must be a list or '*'") }
            continue
        }
        foreach ($id in @($list)) {
            if ($toolIds -notcontains [string]$id) { $errors.Add("Profile '$name' references unknown tool '$id'") }
        }
    }
    return $errors.ToArray()
}

function Import-DEvMConfig {
    <#
    .SYNOPSIS
        Loads and validates config\settings.json, tools.json and profiles.json.
    .OUTPUTS
        PSCustomObject: Root, Settings, Categories, Tools, Profiles, Errors
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)

    $dir = Join-Path $Root 'config'
    $settings = Read-DEvMJsonFile -Path (Join-Path $dir 'settings.json')
    $toolsDoc = Read-DEvMJsonFile -Path (Join-Path $dir 'tools.json')
    $profDoc  = Read-DEvMJsonFile -Path (Join-Path $dir 'profiles.json')

    $categories = @($toolsDoc.categories | Where-Object { $null -ne $_ })
    $tools      = @($toolsDoc.tools | Where-Object { $null -ne $_ })
    $profiles   = @($profDoc.profiles | Where-Object { $null -ne $_ })

    $errors = @()
    $errors += @(Test-DEvMToolManifest -Tools $tools -Categories $categories)
    $errors += @(Test-DEvMProfiles -Profiles $profiles -Tools $tools)

    # Optional user-owned custom profiles (config\profiles.local.json). A bad file is ignored
    # with a warning; it never blocks DEvM from starting.
    $warnings = @()
    $custom = @()
    $customPath = Join-Path $dir 'profiles.local.json'
    if (Test-Path -LiteralPath $customPath -PathType Leaf) {
        try {
            $cdoc = Read-DEvMJsonFile -Path $customPath
            $cp = @($cdoc.profiles | Where-Object { $null -ne $_ })
            $cErr = @(Test-DEvMProfiles -Profiles $cp -Tools $tools)
            $builtinNames = @($profiles | ForEach-Object { [string]$_.name })
            foreach ($p in $cp) {
                if ($builtinNames -contains [string]$p.name) { $cErr += "custom profile '$($p.name)' clashes with a built-in profile name" }
            }
            if ($cErr.Count -eq 0) {
                foreach ($p in $cp) {
                    $p | Add-Member -NotePropertyName custom -NotePropertyValue $true -Force
                    $custom += $p
                }
            }
            else { $warnings += @($cErr | ForEach-Object { "profiles.local.json ignored: $_" }) }
        }
        catch { $warnings += "profiles.local.json ignored: $($_.Exception.Message)" }
    }

    return [pscustomobject]@{
        Root       = $Root
        Settings   = $settings
        Categories = $categories
        Tools      = $tools
        Profiles   = @(@($profiles) + @($custom))
        Warnings   = @($warnings)
        Errors     = @($errors | Where-Object { $_ })
    }
}

function Get-DEvMToolById {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Id)
    return ($Config.Tools | Where-Object { [string]$_.id -eq $Id } | Select-Object -First 1)
}
