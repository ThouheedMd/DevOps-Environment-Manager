<#
.SYNOPSIS
    DevOps Environment Manager (DEvM) - INSTALL . CONFIGURE . VERIFY . MANAGE

.DESCRIPTION
    Interactive menu by default. Non-interactive commands are available for scripting.
    Installs are DRY RUNS unless you pass -Execute (or turn off dryRunByDefault in
    config\settings.json). DEvM never elevates itself and never installs without a plan
    and an explicit confirmation.

.PARAMETER Command
    menu (default) | check | verify | inventory | plan | install | update | uninstall | undo |
    tree | path | backup | restore | profiles | search | info | doctor | readiness | audit |
    security | history | validate | settings

.PARAMETER Tool
    One or more tool ids (see config\tools.json), for plan/install/verify/tree.

.PARAMETER Profile
    A profile name from config\profiles.json, for plan/install/verify/tree.

.PARAMETER Query
    Search text (search) or name=value (settings).

.PARAMETER Path
    Backup folder name (restore).

.PARAMETER SaveReport
    Also save a report file (install, audit).

.PARAMETER Overwrite
    With restore: replace files that exist and differ (a .before-restore copy is kept).

.PARAMETER DryRun
    Show what would happen; change nothing.

.PARAMETER Execute
    Really run installs (otherwise dry run, when dryRunByDefault is true).

.PARAMETER Yes
    Skip the typed confirmation for installs (use only in automation).

.EXAMPLE
    .\main.ps1
.EXAMPLE
    .\main.ps1 -Command check
.EXAMPLE
    .\main.ps1 -Command plan -Tool minikube
.EXAMPLE
    .\main.ps1 -Command install -Tool git,vscode            # dry run
    .\main.ps1 -Command install -Tool git,vscode -Execute   # really install (asks to confirm)
#>
[CmdletBinding()]
param(
    [ValidateSet('menu', 'check', 'verify', 'inventory', 'plan', 'install', 'tree', 'path', 'backup', 'profiles',
        'update', 'uninstall', 'undo', 'restore', 'search', 'info', 'doctor', 'readiness', 'audit', 'security', 'history', 'validate', 'settings')]
    [string]$Command = 'menu',
    [string[]]$Tool = @(),
    [string]$Profile,
    [string]$Query,
    [string]$Path,
    [switch]$DryRun,
    [switch]$Execute,
    [switch]$Yes,
    [switch]$SaveReport,
    [switch]$Overwrite
)

$Root = $PSScriptRoot
. (Join-Path (Join-Path $Root 'scripts') 'main.ps1')

Start-DEvM -Root $Root -Command $Command -Tool $Tool -Profile $Profile -Query $Query -Path $Path `
    -DryRun:$DryRun -Execute:$Execute -Yes:$Yes -SaveReport:$SaveReport -Overwrite:$Overwrite
exit $script:DEvMExitCode
