<#
    DEvM - scripts/common/dependencies.ps1
    Dependency resolution, ordering, cycle detection, dependents, text tree.
    Operates on tool manifest objects (id, name, dependencies).
#>

function Get-DEvMToolDeps {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool)
    $p = $Tool.PSObject.Properties['dependencies']
    if ($null -eq $p -or $null -eq $p.Value) { return @() }
    return @($p.Value | Where-Object { $_ })
}

function Add-DEvMVisit {
    # Depth-first visit used by Resolve-DEvMDependencies (private helper).
    [CmdletBinding()]
    param(
        [string]$Id,
        [hashtable]$Map,
        [hashtable]$State,
        $Ordered,
        [string[]]$Path = @()
    )
    if (-not $Map.ContainsKey($Id)) {
        throw "Unknown tool or missing dependency: '$Id' (required by: $($Path -join ' -> '))"
    }
    if ($State[$Id] -eq 2) { return }
    if ($State[$Id] -eq 1) {
        throw "Circular dependency detected: $((@($Path) + $Id) -join ' -> ')"
    }
    $State[$Id] = 1
    foreach ($dep in @(Get-DEvMToolDeps -Tool $Map[$Id])) {
        Add-DEvMVisit -Id $dep -Map $Map -State $State -Ordered $Ordered -Path (@($Path) + $Id)
    }
    $State[$Id] = 2
    $Ordered.Add($Id)
}

function Resolve-DEvMDependencies {
    <#
    .SYNOPSIS
        Returns tool ids in install order (dependencies first), without duplicates.
    .EXAMPLE
        Resolve-DEvMDependencies -Tools $config.Tools -Ids 'minikube'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Tools,
        [Parameter(Mandatory)][string[]]$Ids
    )
    $map = @{}
    foreach ($t in $Tools) { $map[[string]$t.id] = $t }
    $state = @{}
    $ordered = New-Object 'System.Collections.Generic.List[string]'
    foreach ($id in $Ids) {
        Add-DEvMVisit -Id $id -Map $map -State $state -Ordered $ordered -Path @()
    }
    return $ordered.ToArray()
}

function Test-DEvMDependencyCycles {
    <#
    .SYNOPSIS
        Returns a list of circular-dependency descriptions (empty when none).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Tools)
    $found = New-Object 'System.Collections.Generic.List[string]'
    foreach ($t in $Tools) {
        try { $null = Resolve-DEvMDependencies -Tools $Tools -Ids @([string]$t.id) }
        catch {
            if ($_.Exception.Message -like 'Circular dependency*') {
                if (-not $found.Contains($_.Exception.Message)) { $found.Add($_.Exception.Message) }
            }
        }
    }
    return $found.ToArray()
}

function Get-DEvMDependents {
    <#
    .SYNOPSIS
        Returns ids of every tool that (directly or transitively) depends on Id.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Tools,
        [Parameter(Mandatory)][string]$Id
    )
    $result = New-Object 'System.Collections.Generic.List[string]'
    $changed = $true
    $targets = @($Id)
    while ($changed) {
        $changed = $false
        foreach ($t in $Tools) {
            $tid = [string]$t.id
            if ($result.Contains($tid)) { continue }
            foreach ($d in @(Get-DEvMToolDeps -Tool $t)) {
                if ($targets -contains $d) {
                    $result.Add($tid)
                    $targets += $tid
                    $changed = $true
                    break
                }
            }
        }
    }
    return $result.ToArray()
}

function Get-DEvMDependencyTreeLines {
    <#
    .SYNOPSIS
        Returns an ASCII tree (string[]) of a tool and its dependencies.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Tools,
        [Parameter(Mandatory)][string]$Id,
        [int]$Depth = 0,
        [string[]]$Path = @()
    )
    $tool = $Tools | Where-Object { [string]$_.id -eq $Id } | Select-Object -First 1
    if ($tool) { $label = '{0} ({1})' -f $tool.name, $Id } else { $label = "$Id (MISSING)" }
    $indent = ''
    if ($Depth -gt 0) { $indent = ('    ' * ($Depth - 1)) + '+-- ' }
    if ($Path -contains $Id) { return @($indent + $label + ' [cycle]') }
    $lines = @($indent + $label)
    if ($tool) {
        foreach ($d in @(Get-DEvMToolDeps -Tool $tool)) {
            $lines += @(Get-DEvMDependencyTreeLines -Tools $Tools -Id $d -Depth ($Depth + 1) -Path (@($Path) + $Id))
        }
    }
    return $lines
}
