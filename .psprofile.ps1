$OmpConfig = "$env:UserProfile\.omp-config.toml"
$OmpCache = "$env:UserProfile\.omp-init.ps1"

if (!(Test-Path $OmpConfig)) {
    Invoke-WebRequest "https://raw.githubusercontent.com/Anders-Toegersen/OhMyPosh-Config/refs/heads/main/.omp-config.toml" -OutFile $OmpConfig
    Remove-Item $OmpCache -ErrorAction SilentlyContinue
}

if (!(Test-Path $OmpCache) -or (Get-Item $OmpConfig).LastWriteTime -gt (Get-Item $OmpCache).LastWriteTime) {
    oh-my-posh init pwsh --config $OmpConfig | Set-Content $OmpCache
}
. $OmpCache

function global:refreshenv {
    $path = "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1"
    if (Test-Path $path) {
        Import-Module $path -Global
        refreshenv @Args
    }
}

Import-Module Terminal-Icons
Import-Module CompletionPredictor
Set-PSReadLineOption -PredictionViewStyle ListView -PredictionSource Plugin

# Aliases
function global:Start-Hidden { Start-Process @args -WindowStyle Hidden }; Set-Alias -Name sh -Value Start-Hidden -Scope Global
function global:Start-Normal { Start-Process @args }; Set-Alias -Name sn -Value Start-Normal -Scope Global
function global:Start-CosmosDbEmulator { Start-Hidden -FilePath "$env:ProgramFiles\Azure Cosmos DB Emulator\Microsoft.Azure.Cosmos.Emulator.exe" }
function global:Start-StorageExplorer { Start-Hidden -FilePath "$env:ProgramFiles\Microsoft Azure Storage Explorer\StorageExplorer.exe" }
function global:Start-DockerDesktop { Start-Hidden -FilePath "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe" }
function global:Edit-Notepad { notepad++ -multiInst -notabbar -nosession -noPlugin @Args }; Set-Alias -Name edit -Value Edit-Notepad -Scope Global
function global:Goto-DevFolder { Set-Location -Path C:\Dev }; Set-Alias -Name cdd -Value Goto-DevFolder -Scope Global
function global:List-Dir { Get-ChildItem | Format-Wide -Column 4 }; Set-Alias -Name lss -Value List-Dir -Scope Global
function global:GoHome { Set-Location ~ }; Set-Alias -Name "~" -Value GoHome -Scope Global
function global:GoBack { Set-Location - }; Set-Alias -Name ".-" -Value GoBack -Scope Global
function global:GoForward { Set-Location + }; Set-Alias -Name ".+" -Value GoForward -Scope Global
function global:Set-ParentLocation { Set-Location .. }; Set-Alias -Name ".." -Value Set-ParentLocation -Scope Global -Force
function global:GoUp2 { Set-Location ..\.. }; Set-Alias -Name "..." -Value GoUp2 -Scope Global
function global:GoUp3 { Set-Location ..\..\.. }; Set-Alias -Name "...." -Value GoUp3 -Scope Global
function global:GoUp4 { Set-Location ..\..\..\.. }; Set-Alias -Name "....." -Value GoUp4 -Scope Global
function global:GoUp5 { Set-Location ..\..\..\..\.. }; Set-Alias -Name "......" -Value GoUp5 -Scope Global
function global:Dublicate-Terminal { wt -w 0 nt -d . }; Set-Alias -Name dt -Value Dublicate-Terminal -Scope Global

# Claude accounts: one login per profile in ~\.claude-profiles\<name>, 'default' is plain ~\.claude
# Profiles share skills, plugins, projects, memory and history with ~\.claude. Only login and .claude.json differ
# Usage: claude-as <word> [claude args]   word matches profile name or org name. Unknown name offers to create it. No args lists profiles
function global:New-ClaudeProfile([Parameter(Mandatory)][ValidatePattern('^[\w-]+$')][string]$Name) {
    $shared = "$env:UserProfile\.claude"
    $dir = "$env:UserProfile\.claude-profiles\$Name"
    if (Test-Path $dir) { Write-Error "Claude profile '$Name' already exists: $dir"; return }
    New-Item -ItemType Directory -Path $dir | Out-Null
    foreach ($d in 'file-history', 'paste-cache', 'plans', 'plugins', 'projects', 'session-env', 'shell-snapshots', 'skills', 'tasks', 'themes') {
        New-Item -ItemType Directory -Path "$shared\$d" -Force | Out-Null
        New-Item -ItemType Junction -Path "$dir\$d" -Target "$shared\$d" | Out-Null
    }
    if (Test-Path "$shared\history.jsonl") { New-Item -ItemType HardLink -Path "$dir\history.jsonl" -Target "$shared\history.jsonl" | Out-Null }
    foreach ($f in 'settings.json', 'settings.local.json', 'keybindings.json') { if (Test-Path "$shared\$f") { Copy-Item "$shared\$f" $dir } }
    Set-Content "$dir\CLAUDE.md" '@~/.claude/CLAUDE.md'
    $dir
}
function global:Start-ClaudeAs {
    $org = { param($json) if (Test-Path $json) { (Get-Content $json -Raw | ConvertFrom-Json).oauthAccount.organizationName } }
    $profiles = @([pscustomobject]@{ Name = 'default'; Org = & $org "$env:UserProfile\.claude.json"; ConfigDir = $null }) + @(
        Get-ChildItem "$env:UserProfile\.claude-profiles" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            [pscustomobject]@{ Name = $_.Name; Org = & $org "$($_.FullName)\.claude.json"; ConfigDir = $_.FullName }
        })
    if ($args.Count -eq 0) { return $profiles }
    $word = $args[0]
    $match = @($profiles | Where-Object { $_.Name -eq $word -or $_.Org -match "\b$([regex]::Escape($word))" })
    if ($match.Count -gt 1) { Write-Error "Found $($match.Count) Claude profiles matching '$word'. Run claude-as to list them."; return }
    if ($match.Count -eq 0) {
        if ((Read-Host "No Claude profile matching '$word'. Create one and log in? [y/N]") -ne 'y') { return }
        $dir = New-ClaudeProfile $word
        if (!$dir) { return }
        $match = @([pscustomobject]@{ ConfigDir = $dir })
    }
    $rest = @($args | Select-Object -Skip 1)
    $prev = $env:CLAUDE_CONFIG_DIR
    $env:CLAUDE_CONFIG_DIR = $match[0].ConfigDir
    try { claude @rest } finally { $env:CLAUDE_CONFIG_DIR = $prev }
}
Set-Alias -Name claude-as -Value Start-ClaudeAs -Scope Global

# Completers
Register-ArgumentCompleter -Native -CommandName git -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $cmd = $commandAst.ToString()
    if ($cmd -match 'git\s+fu\s*') {
        git log --oneline -10 2>$null | ForEach-Object {
            $hash, $message = $_ -split ' ', 2
            [System.Management.Automation.CompletionResult]::new($hash, "$hash - $message", 'ParameterValue', $message)
        }
    }
    elseif ($cmd -match 'git\s+switch\s*') {
        $local = @(git for-each-ref --format='%(refname:short)' refs/heads 2>$null); $all = git for-each-ref --sort=-committerdate --format='%(refname:short)' refs/heads refs/remotes/origin 2>$null | ? { $_ -and $_ -notmatch '(HEAD|->)' -and $_ -ne 'origin' } | % { $_ -replace '^origin/','' } | Select-Object -Unique; $main = @($all | ? { $_ -match '^(main|master)$' }); ($main + ($all | ? { $_ -notmatch '^(main|master)$' } | Select -First (10 - $main.Count))) | % { $d = if ($_ -in $local) { "`e[32m$_`e[0m" } else { "`e[33m$_`e[0m" }; $t = if ($_ -in $local) { "$_ (local)" } else { "$_ (remote)" }; [System.Management.Automation.CompletionResult]::new($_, $d, 'ParameterValue', $t) }
    }
}
