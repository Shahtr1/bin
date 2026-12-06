@echo off
setlocal EnableExtensions DisableDelayedExpansion

REM ============================================================
REM TUTORIAL WORKSPACE MANAGER
REM ============================================================
REM Requirements:
REM   Git
REM   Windows PowerShell
REM
REM Save as tutorial.bat in a directory included in PATH.
REM ============================================================

set "TUTORIAL_SCRIPT=%~f0"
set "TUTORIAL_ARG_COUNT=0"

:collect_args
if "%~1"=="" goto :execute

set /a TUTORIAL_ARG_COUNT+=1
set "TUTORIAL_ARG_%TUTORIAL_ARG_COUNT%=%~1"

shift
goto :collect_args

:execute
powershell.exe -NoLogo -NoProfile -Command "$source = [IO.File]::ReadAllText($env:TUTORIAL_SCRIPT); $marker = '# === POWERSHELL SCRIPT ==='; $index = $source.LastIndexOf($marker); & ([scriptblock]::Create($source.Substring($index + $marker.Length)))"

set "RESULT=%ERRORLEVEL%"
endlocal & exit /b %RESULT%

# === POWERSHELL SCRIPT ===

$ErrorActionPreference = 'Stop'

# ============================================================
# ARGUMENTS
# ============================================================

$Arguments = @()

for ($i = 1; $i -le [int]$env:TUTORIAL_ARG_COUNT; $i++) {
    $Arguments += [Environment]::GetEnvironmentVariable(
        "TUTORIAL_ARG_$i"
    )
}

$Command = if ($Arguments.Count -gt 0) {
    $Arguments[0].ToLowerInvariant()
} else {
    '--help'
}

$Aliases = @{
    '-p'  = '--prepare'
    '-r'  = '--record'
    '-rr' = '--reset-recording'
    '-c'  = '--compare'
    '-i'  = '--info'
    '-l'  = '--list'
    '-o'  = '--open'
    '-d'  = '--delete'
    '-f'  = '--repair'
    '-h'  = '--help'
    '/?'  = '--help'
}

if ($Aliases.ContainsKey($Command)) {
    $Command = $Aliases[$Command]
}

$Parameters = @()
$RequestedId = ''

# ============================================================
# DISPLAY UTILITIES
# ============================================================

function Write-Header {
    param([string]$Title)

    Write-Host ''
    Write-Host ('=' * 65) -ForegroundColor DarkGray
    Write-Host " $Title" -ForegroundColor Cyan
    Write-Host ('=' * 65) -ForegroundColor DarkGray
    Write-Host ''
}

function Write-Success {
    param([string]$Message)

    Write-Host "[OK] $Message" -ForegroundColor Green
}

function Write-WarningMessage {
    param([string]$Message)

    Write-Host "[WARNING] $Message" -ForegroundColor Yellow
}

function Write-Field {
    param(
        [string]$Name,
        [string]$Value
    )

    Write-Host ('{0,-20}: {1}' -f $Name, $Value)
}

# ============================================================
# HELP
# ============================================================

function Show-Help {

    Write-Header 'TUTORIAL WORKSPACE MANAGER'

    Write-Host @'
USAGE

  tutorial [COMMAND] [COMMIT] [--id ID]


CREATE WORKSPACES

  -p, --prepare [COMMIT]
      Create a new preparation workspace.
      Default: HEAD~1 of the current worktree.

  -r, --record [COMMIT] [--id ID]
      Create a recording workspace.

      Default: original preparation base.

      Custom commits and relative revisions are resolved
      from the selected preparation worktree.


RECORDING MANAGEMENT

  -rr, --reset-recording [COMMIT] [--id ID]
      Reset recording after confirmation.

      Default: the commit used to start recording.


INSPECTION

  -c, --compare [COMMIT] [--id ID]
      Compare recording against preparation.

      Default: latest preparation commit.

  -i, --info [--id ID]
      Display tutorial information and commit history.

  -l, --list
      List all tutorials.


WORKSPACE MANAGEMENT

  -o, --open [ROLE] [--id ID]
      Open preparation or recording in CMD.

  -d, --delete [ROLE] [--id ID]
      Delete a workspace after confirmation.
      Local and remote branches are preserved.

  -f, --repair [MAIN_REPO] [MOVED_WORKTREE...]
      Repair manually moved Git worktrees.

  -h, --help
      Display help.


EXAMPLES

  tutorial -p
  tutorial -p HEAD
  tutorial -p HEAD~3
  tutorial -p abc1234

  tutorial -r
  tutorial -r HEAD~2
  tutorial -r abc1234
  tutorial -r abc1234 --id 2

  tutorial -rr
  tutorial -rr HEAD~2
  tutorial -rr abc1234

  tutorial -c
  tutorial -c HEAD~1
  tutorial -c abc1234

  tutorial -i
  tutorial -i --id 2
  tutorial -l

  tutorial -o preparation
  tutorial -o recording --id 2

  tutorial -d recording
  tutorial -d preparation --id 2

  tutorial -f
  tutorial -f "C:\Projects\ChatHub"
  tutorial -f "C:\Projects\ChatHub" "C:\Projects\MovedTutorial"


NOTES

  Run from the original repository or any valid worktree.

  Tutorial IDs are selected using --id.

  Preparation and recording use independent branches.

  New workspaces open in Command Prompt.

  No automatic commits, pushes, merges or deletions.
'@
}

# ============================================================
# GIT UTILITIES
# ============================================================

function Invoke-Git {
    param(
        [string]$Directory,
        [string[]]$GitArgs
    )

    $ErrorActionPreference = 'Continue'

    $Result = & git -C $Directory @GitArgs
    $Code = $LASTEXITCODE

    if ($Code -ne 0) {
        throw "Git command failed ($Code): git $($GitArgs -join ' ')"
    }

    return $Result
}

function Test-Git {
    param(
        [string]$Directory,
        [string[]]$GitArgs
    )

    $ErrorActionPreference = 'Continue'

    & git -C $Directory @GitArgs 2>$null | Out-Null

    return ($LASTEXITCODE -eq 0)
}

function Normalize-Path {
    param([string]$Path)

    $FullPath = [IO.Path]::GetFullPath($Path)
    $Root = [IO.Path]::GetPathRoot($FullPath)

    if ($FullPath -eq $Root) {
        return $Root
    }

    return $FullPath.TrimEnd('\', '/')
}

function Test-SamePath {
    param(
        [string]$First,
        [string]$Second
    )

    return (
        (Normalize-Path $First) -ieq
        (Normalize-Path $Second)
    )
}

function Resolve-Commit {
    param(
        [string]$Directory,
        [string]$Revision
    )

    $Hash = Invoke-Git $Directory @(
        'rev-parse',
        '--verify',
        '--end-of-options',
        "$Revision^{commit}"
    )

    return ([string]$Hash).Trim()
}

function Test-Branch {
    param([string]$Branch)

    return Test-Git $script:MainRepo @(
        'show-ref',
        '--verify',
        '--quiet',
        "refs/heads/$Branch"
    )
}

function Get-Worktrees {
    param([string]$Directory)

    $Lines = Invoke-Git $Directory @(
        'worktree',
        'list',
        '--porcelain'
    )

    $Worktrees = @()
    $Current = $null

    foreach ($Line in $Lines) {

        if ($Line.StartsWith('worktree ')) {

            if ($null -ne $Current) {
                $Worktrees += [PSCustomObject]$Current
            }

            $Current = @{
                Path = Normalize-Path $Line.Substring(9)
                Branch = ''
                Head = ''
                Locked = $false
                Prunable = $false
                Detached = $false
            }
        }
        elseif ($null -ne $Current) {

            if ($Line.StartsWith('HEAD ')) {
                $Current.Head = $Line.Substring(5)
            }
            elseif ($Line.StartsWith('branch ')) {
                $Current.Branch = $Line.Substring(7) `
                    -replace '^refs/heads/', ''
            }
            elseif ($Line.StartsWith('locked')) {
                $Current.Locked = $true
            }
            elseif ($Line.StartsWith('prunable')) {
                $Current.Prunable = $true
            }
            elseif ($Line -eq 'detached') {
                $Current.Detached = $true
            }
        }
    }

    if ($null -ne $Current) {
        $Worktrees += [PSCustomObject]$Current
    }

    return $Worktrees
}

function Get-RegisteredWorktree {
    param([string]$Path)

    return @(
        Get-Worktrees $script:MainRepo |
        Where-Object {
            Test-SamePath $_.Path $Path
        }
    ) | Select-Object -First 1
}

function Get-GitStatus {
    param([string]$Directory)

    return Invoke-Git $Directory @(
        'status',
        '--porcelain',
        '--untracked-files=all'
    )
}

function Test-CodeMatch {
    param(
        [string]$Directory,
        [string]$Commit
    )

    $ErrorActionPreference = 'Continue'

    & git -C $Directory diff `
        --quiet `
        --no-ext-diff `
        --ignore-submodules=none `
        $Commit `
        -- | Out-Null

    $Code = $LASTEXITCODE

    switch ($Code) {
        0 { return $true }
        1 { return $false }
        default {
            throw "Git comparison failed with exit code $Code."
        }
    }
}

# ============================================================
# REPOSITORY INITIALIZATION
# ============================================================

function Initialize-Repository {

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git is not available in PATH.'
    }

    $CurrentDirectory = (Get-Location).Path

    if (-not (Test-Git $CurrentDirectory @(
        'rev-parse',
        '--show-toplevel'
    ))) {
        throw @'
Current directory is not a valid Git worktree.

If a worktree was manually renamed or moved, use:

  tutorial -f "MAIN_REPOSITORY" "MOVED_WORKTREE"
'@
    }

    $script:CurrentRepo = Normalize-Path (
        Invoke-Git $CurrentDirectory @(
            'rev-parse',
            '--show-toplevel'
        )
    )

    $Worktrees = @(Get-Worktrees $script:CurrentRepo)

    if ($Worktrees.Count -eq 0) {
        throw 'No registered Git worktrees found.'
    }

    # Git lists the main worktree first.

    $script:MainRepo = Normalize-Path $Worktrees[0].Path

    if (-not (Test-Git $script:MainRepo @(
        'rev-parse',
        '--show-toplevel'
    ))) {
        throw 'Main repository is unavailable. Run tutorial -f.'
    }

    $script:ProjectName = Split-Path `
        $script:MainRepo -Leaf

    $script:ParentDirectory = Split-Path `
        $script:MainRepo -Parent

    $CommonDirectory = Invoke-Git $script:CurrentRepo @(
        'rev-parse',
        '--path-format=absolute',
        '--git-common-dir'
    )

    $script:MetadataDirectory = Join-Path `
        $CommonDirectory 'tutorial-manager'

    $script:CurrentBranch = [string](
        Invoke-Git $script:CurrentRepo @(
            'rev-parse',
            '--abbrev-ref',
            'HEAD'
        )
    )
}

# ============================================================
# TUTORIAL METADATA
# ============================================================

function Get-Tutorials {

    if (-not (Test-Path -LiteralPath $script:MetadataDirectory)) {
        return
    }

    $Files = Get-ChildItem `
        -LiteralPath $script:MetadataDirectory `
        -Filter 'tutorial-*.json' `
        -File

    foreach ($File in $Files) {

        $Tutorial = Get-Content `
            -LiteralPath $File.FullName `
            -Raw | ConvertFrom-Json

        if (
            [int]$Tutorial.Id -lt 1 -or
            -not $Tutorial.BaseCommit -or
            -not $Tutorial.PreparationBranch -or
            -not $Tutorial.RecordingBranch -or
            -not $Tutorial.PreparationPath -or
            -not $Tutorial.RecordingPath
        ) {
            throw "Invalid tutorial metadata: $($File.Name)"
        }

        Write-Output $Tutorial
    }
}

function Get-Tutorial {
    param([int]$Id)

    $Tutorial = @(
        Get-Tutorials |
        Where-Object { $_.Id -eq $Id }
    ) | Select-Object -First 1

    if ($null -eq $Tutorial) {
        throw "Tutorial $Id was not found."
    }

    return $Tutorial
}

function Save-Tutorial {
    param($Tutorial)

    if (-not (Test-Path -LiteralPath $script:MetadataDirectory)) {

        New-Item `
            -ItemType Directory `
            -Path $script:MetadataDirectory `
            -Force | Out-Null
    }

    $File = Join-Path `
        $script:MetadataDirectory `
        "tutorial-$($Tutorial.Id).json"

    $TemporaryFile = "$File.$PID.tmp"

    $Tutorial |
        ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath $TemporaryFile -Encoding UTF8

    Move-Item `
        -LiteralPath $TemporaryFile `
        -Destination $File `
        -Force
}

function New-TutorialMetadata {
    param(
        [int]$Id,
        [string]$BaseCommit
    )

    return [PSCustomObject]@{
        Id = $Id
        BaseCommit = $BaseCommit
        RecordingBase = $BaseCommit

        Created = (Get-Date).ToString(
            'yyyy-MM-dd HH:mm:ss'
        )

        PreparationPath = Join-Path `
            $script:ParentDirectory `
            "$($script:ProjectName)-preparation-$Id"

        RecordingPath = Join-Path `
            $script:ParentDirectory `
            "$($script:ProjectName)-recording-$Id"

        PreparationBranch = "tutorial/$Id/preparation"
        RecordingBranch = "tutorial/$Id/recording"
    }
}

function Get-NextTutorialId {

    $Tutorials = @(Get-Tutorials)

    $Id = 1

    if ($Tutorials.Count -gt 0) {

        $Id = (
            $Tutorials |
            Measure-Object -Property Id -Maximum
        ).Maximum + 1
    }

    while ($true) {

        $Candidate = New-TutorialMetadata $Id ''

        if (
            -not (Test-Path -LiteralPath $Candidate.PreparationPath) -and
            -not (Test-Path -LiteralPath $Candidate.RecordingPath) -and
            -not (Test-Branch $Candidate.PreparationBranch) -and
            -not (Test-Branch $Candidate.RecordingBranch) -and
            -not (Get-RegisteredWorktree $Candidate.PreparationPath) -and
            -not (Get-RegisteredWorktree $Candidate.RecordingPath)
        ) {
            return [int]$Id
        }

        $Id++
    }
}

# ============================================================
# WORKSPACE SELECTION
# ============================================================

function Get-Workspace {
    param(
        $Tutorial,
        [string]$Role
    )

    switch ($Role.ToLowerInvariant()) {

        'preparation' {

            return [PSCustomObject]@{
                Role = 'Preparation'
                Path = $Tutorial.PreparationPath
                Branch = $Tutorial.PreparationBranch
            }
        }

        'recording' {

            return [PSCustomObject]@{
                Role = 'Recording'
                Path = $Tutorial.RecordingPath
                Branch = $Tutorial.RecordingBranch
            }
        }

        default {
            throw "Invalid workspace role: $Role"
        }
    }
}

function Get-CurrentTutorial {

    foreach ($Tutorial in @(Get-Tutorials)) {

        foreach ($Role in @('preparation', 'recording')) {

            $Workspace = Get-Workspace $Tutorial $Role

            if (
                (Test-SamePath `
                    $script:CurrentRepo `
                    $Workspace.Path) -or
                $script:CurrentBranch -eq $Workspace.Branch
            ) {
                return $Tutorial
            }
        }
    }

    return $null
}

function Select-Tutorial {
    param([string]$RequestedId = '')

    if ($RequestedId) {

        if ($RequestedId -notmatch '^[1-9]\d*$') {
            throw 'Tutorial ID must be a positive number.'
        }

        return Get-Tutorial ([int]$RequestedId)
    }

    $Current = Get-CurrentTutorial

    if ($null -ne $Current) {
        return $Current
    }

    $Tutorials = @(Get-Tutorials | Sort-Object Id)

    if ($Tutorials.Count -eq 0) {
        throw 'No tutorials found. Create one using tutorial -p.'
    }

    if ($Tutorials.Count -eq 1) {
        return $Tutorials[0]
    }

    Write-Header 'SELECT TUTORIAL'

    foreach ($Tutorial in $Tutorials) {

        Write-Host "[$($Tutorial.Id)] Tutorial $($Tutorial.Id)"
        Write-Host "    $($Tutorial.PreparationPath)"
    }

    Write-Host '[0] Cancel'

    $Choice = Read-Host 'Select tutorial'

    if ($Choice -eq '0') {
        throw 'Operation cancelled.'
    }

    if ($Choice -notmatch '^[1-9]\d*$') {
        throw 'Invalid tutorial selection.'
    }

    return Get-Tutorial ([int]$Choice)
}

function Select-Role {
    param([string]$RequestedRole = '')

    if ($RequestedRole) {

        switch ($RequestedRole.ToLowerInvariant()) {
            'p'           { return 'preparation' }
            'preparation' { return 'preparation' }
            'r'           { return 'recording' }
            'recording'   { return 'recording' }

            default {
                throw "Invalid workspace role: $RequestedRole"
            }
        }
    }

    Write-Host ''
    Write-Host '[1] Preparation'
    Write-Host '[2] Recording'
    Write-Host '[0] Cancel'

    $Choice = Read-Host 'Select workspace'

    switch ($Choice) {
        '1' { return 'preparation' }
        '2' { return 'recording' }

        default {
            throw 'Operation cancelled.'
        }
    }
}

# ============================================================
# WORKSPACE SAFETY
# ============================================================

function Assert-Workspace {
    param($Workspace)

    if (Test-SamePath $Workspace.Path $script:MainRepo) {
        throw 'Operation on the main repository is prohibited.'
    }

    $Registered = Get-RegisteredWorktree $Workspace.Path

    if ($null -eq $Registered) {
        throw "Workspace is not registered: $($Workspace.Path)"
    }

    if ($Registered.Prunable) {
        throw 'Worktree registration is stale. Run tutorial -f.'
    }

    if (-not (Test-Path -LiteralPath $Workspace.Path)) {
        throw 'Workspace directory is missing.'
    }

    if ($Registered.Branch -ne $Workspace.Branch) {
        throw 'Workspace branch does not match tutorial metadata.'
    }

    $ActualRoot = Invoke-Git $Workspace.Path @(
        'rev-parse',
        '--show-toplevel'
    )

    if (-not (Test-SamePath $ActualRoot $Workspace.Path)) {
        throw 'Workspace directory is not its Git repository root.'
    }

    $ActualBranch = Invoke-Git $Workspace.Path @(
        'symbolic-ref',
        '--short',
        'HEAD'
    )

    if ($ActualBranch -ne $Workspace.Branch) {
        throw 'Unexpected branch checked out in workspace.'
    }

    $ExpectedCommon = Invoke-Git $script:MainRepo @(
        'rev-parse',
        '--path-format=absolute',
        '--git-common-dir'
    )

    $ActualCommon = Invoke-Git $Workspace.Path @(
        'rev-parse',
        '--path-format=absolute',
        '--git-common-dir'
    )

    if (-not (Test-SamePath $ExpectedCommon $ActualCommon)) {
        throw 'Workspace belongs to a different Git repository.'
    }

    return $Registered
}

function Assert-WorkspaceRemovable {
    param($Workspace)

    $Registered = Assert-Workspace $Workspace

    if ($Registered.Locked) {
        throw 'Workspace is locked. Unlock it manually first.'
    }

    if (Test-SamePath $Workspace.Path $script:CurrentRepo) {
        throw @'
Cannot delete the workspace from which this command is running.

Run the command from the main repository or another worktree.
'@
    }
}

# ============================================================
# COMMAND PROMPT
# ============================================================

function Open-CommandPrompt {
    param([string]$Directory)

    if (-not (Test-Path -LiteralPath $Directory)) {
        throw "Directory does not exist: $Directory"
    }

    Start-Process `
        -FilePath $env:ComSpec `
        -WorkingDirectory $Directory `
        -ArgumentList '/D /K'

    Write-Success "Opened CMD: $Directory"
}

# ============================================================
# WORKTREE CREATION
# ============================================================

function New-Workspace {
    param(
        $Workspace,
        [string]$BaseCommit
    )

    if (Test-SamePath $Workspace.Path $script:MainRepo) {
        throw 'Cannot overwrite main repository.'
    }

    if (Get-RegisteredWorktree $Workspace.Path) {
        throw 'Workspace is already registered.'
    }

    if (Test-Path -LiteralPath $Workspace.Path) {
        throw "Directory already exists: $($Workspace.Path)"
    }

    if (Test-Branch $Workspace.Branch) {
        throw "Branch already exists: $($Workspace.Branch)"
    }

    Invoke-Git $script:MainRepo @(
        'worktree',
        'add',
        '-b',
        $Workspace.Branch,
        $Workspace.Path,
        $BaseCommit
    ) | Out-Host

    Assert-Workspace $Workspace | Out-Null
}

# ============================================================
# PREPARATION
# ============================================================

function New-Preparation {
    param([string]$Revision = 'HEAD~1')

    # Resolve relative revisions from the CURRENT worktree.
    # It does not have to be the original repository.

    $BaseCommit = Resolve-Commit `
        $script:CurrentRepo `
        $Revision

    $Id = Get-NextTutorialId

    $Tutorial = New-TutorialMetadata `
        $Id `
        $BaseCommit

    $Workspace = Get-Workspace `
        $Tutorial `
        'preparation'

    Write-Header 'CREATE PREPARATION'

    Write-Field 'Project' $script:ProjectName
    Write-Field 'Source worktree' $script:CurrentRepo
    Write-Field 'Tutorial ID' $Id
    Write-Field 'Directory' $Workspace.Path
    Write-Field 'Branch' $Workspace.Branch
    Write-Field 'Requested revision' $Revision
    Write-Field 'Base commit' $BaseCommit

    Write-Host ''

    New-Workspace $Workspace $BaseCommit

    Save-Tutorial $Tutorial

    Write-Success 'Preparation workspace created.'
    Write-Success 'Existing workspaces remain untouched.'

    Open-CommandPrompt $Workspace.Path
}

# ============================================================
# RECORDING
# ============================================================

function New-Recording {
    param(
        [string]$RequestedId = '',
        [string]$Revision = ''
    )

    $Tutorial = Select-Tutorial $RequestedId

    $Preparation = Get-Workspace `
        $Tutorial 'preparation'

    $Recording = Get-Workspace `
        $Tutorial 'recording'

    Assert-Workspace $Preparation | Out-Null

    $BaseCommit = $Tutorial.BaseCommit

    # Custom revisions are always resolved from preparation,
    # even if the command runs from the original repository
    # or recording workspace.

    if ($Revision) {

        $BaseCommit = Resolve-Commit `
            $Preparation.Path `
            $Revision
    }

    Write-Header 'CREATE RECORDING'

    Write-Field 'Tutorial ID' $Tutorial.Id
    Write-Field 'Preparation' $Preparation.Path
    Write-Field 'Recording' $Recording.Path
    Write-Field 'Branch' $Recording.Branch
    Write-Field 'Base commit' $BaseCommit

    Write-Host ''

    if (Get-RegisteredWorktree $Recording.Path) {

        Assert-Workspace $Recording | Out-Null

        Write-WarningMessage 'Recording workspace already exists.'

        Write-Host ''
        Write-Host 'Use tutorial -rr [COMMIT] to restart recording.'
        Write-Host 'Use tutorial -o recording to resume recording.'

        return
    }

    if (Test-Branch $Recording.Branch) {

        Write-WarningMessage 'A previous recording branch still exists.'

        Write-Host 'Restore it using tutorial -o recording.'
        Write-Host 'Then use tutorial -rr [COMMIT] if needed.'

        return
    }

    New-Workspace $Recording $BaseCommit

    $Tutorial.RecordingBase = $BaseCommit

    Save-Tutorial $Tutorial

    Write-Success 'Recording workspace created.'
    Write-Success 'Preparation remains untouched.'

    Open-CommandPrompt $Recording.Path
}

# ============================================================
# WORKSPACE STATUS
# ============================================================

function Get-WorkspaceStatus {
    param($Workspace)

    $Registered = Get-RegisteredWorktree $Workspace.Path

    if ($null -eq $Registered) {

        if (Test-Path -LiteralPath $Workspace.Path) {
            return 'Unregistered directory'
        }

        if (Test-Branch $Workspace.Branch) {
            return 'Branch retained'
        }

        return 'Not created'
    }

    if (
        $Registered.Prunable -or
        -not (Test-Path -LiteralPath $Workspace.Path)
    ) {
        return 'Broken'
    }

    if ($Registered.Branch -ne $Workspace.Branch) {
        return 'Branch mismatch'
    }

    try {
        Assert-Workspace $Workspace | Out-Null
    }
    catch {
        return 'Broken or mismatched'
    }

    $Changes = @(Get-GitStatus $Workspace.Path)

    if ($Changes.Count -eq 0) {
        return 'Clean'
    }

    return 'Modified'
}

# ============================================================
# LIST
# ============================================================

function Show-TutorialList {

    Write-Header "TUTORIALS - $script:ProjectName"

    $Tutorials = @(Get-Tutorials | Sort-Object Id)

    if ($Tutorials.Count -eq 0) {

        Write-Host 'No managed tutorials found.'
        Write-Host 'Create one using tutorial -p.'

        return
    }

    foreach ($Tutorial in $Tutorials) {

        $Preparation = Get-Workspace `
            $Tutorial 'preparation'

        $Recording = Get-Workspace `
            $Tutorial 'recording'

        Write-Host "Tutorial $($Tutorial.Id)" `
            -ForegroundColor Cyan

        Write-Field 'Preparation base' $Tutorial.BaseCommit
        Write-Field 'Recording base' $Tutorial.RecordingBase
        Write-Field 'Preparation' (Get-WorkspaceStatus $Preparation)
        Write-Field 'Recording' (Get-WorkspaceStatus $Recording)

        Write-Host "  $($Preparation.Path)" `
            -ForegroundColor DarkGray

        Write-Host "  $($Recording.Path)" `
            -ForegroundColor DarkGray

        Write-Host ''
    }

    Write-Field 'Total tutorials' $Tutorials.Count
}

# ============================================================
# INFO
# ============================================================

function Show-WorkspaceInfo {
    param(
        $Workspace,
        [string]$BaseCommit
    )

    Write-Host ''
    Write-Host $Workspace.Role.ToUpperInvariant() `
        -ForegroundColor Cyan

    Write-Field 'Directory' $Workspace.Path
    Write-Field 'Branch' $Workspace.Branch

    $Status = Get-WorkspaceStatus $Workspace

    Write-Field 'Status' $Status

    if ($Status -notin @('Clean', 'Modified')) {
        return
    }

    $Head = Resolve-Commit $Workspace.Path 'HEAD'

    Write-Field 'HEAD' $Head

    $CommitCount = Invoke-Git $Workspace.Path @(
        'rev-list',
        '--count',
        "$BaseCommit..HEAD"
    )

    Write-Field 'Commits since base' $CommitCount

    $Changes = @(Get-GitStatus $Workspace.Path)

    $Untracked = @(
        $Changes |
        Where-Object { $_.StartsWith('??') }
    ).Count

    $Tracked = $Changes.Count - $Untracked

    Write-Field 'Tracked changes' $Tracked
    Write-Field 'Untracked files' $Untracked

    $HasUpstream = Test-Git $Workspace.Path @(
        'rev-parse',
        '--verify',
        '@{upstream}'
    )

    if ($HasUpstream) {

        $Upstream = Invoke-Git $Workspace.Path @(
            'rev-parse',
            '--abbrev-ref',
            '--symbolic-full-name',
            '@{upstream}'
        )

        $Ahead = Invoke-Git $Workspace.Path @(
            'rev-list',
            '--count',
            '@{upstream}..HEAD'
        )

        $Behind = Invoke-Git $Workspace.Path @(
            'rev-list',
            '--count',
            'HEAD..@{upstream}'
        )

        Write-Field 'Upstream' $Upstream
        Write-Field 'Ahead (local ref)' $Ahead
        Write-Field 'Behind (local ref)' $Behind
    }
    else {
        Write-Field 'Upstream' 'Not configured'
    }

    Write-Host ''
}

function Show-CommitHistory {
    param($Tutorial)

    $Preparation = Get-Workspace `
        $Tutorial 'preparation'

    $Status = Get-WorkspaceStatus $Preparation

    if ($Status -notin @('Clean', 'Modified')) {
        return
    }

    Write-Header 'PREPARATION COMMIT HISTORY'

    Write-Host 'Available preparation commits:'
    Write-Host ''

    Invoke-Git $Preparation.Path @(
        '--no-pager',
        'log',
        '--oneline',
        '--decorate',
        "$($Tutorial.BaseCommit)..HEAD"
    ) | Out-Host

    Write-Host ''
    Write-Host 'Original preparation base:'

    Invoke-Git $Preparation.Path @(
        '--no-pager',
        'log',
        '-1',
        '--oneline',
        $Tutorial.BaseCommit
    ) | Out-Host

    Write-Host ''
    Write-Host 'Use these commits to create or reset recording:'
    Write-Host '  tutorial -r <commit>'
    Write-Host '  tutorial -rr <commit>'
    Write-Host '  tutorial -c <commit>'
}

function Show-TutorialInfo {
    param([string]$RequestedId = '')

    $Tutorial = Select-Tutorial $RequestedId

    $Preparation = Get-Workspace `
        $Tutorial 'preparation'

    $Recording = Get-Workspace `
        $Tutorial 'recording'

    Write-Header 'TUTORIAL INFORMATION'

    Write-Field 'Project' $script:ProjectName
    Write-Field 'Main repository' $script:MainRepo
    Write-Field 'Current directory' $script:CurrentRepo
    Write-Field 'Current branch' $script:CurrentBranch
    Write-Field 'Tutorial ID' $Tutorial.Id
    Write-Field 'Created' $Tutorial.Created
    Write-Field 'Preparation base' $Tutorial.BaseCommit
    Write-Field 'Recording base' $Tutorial.RecordingBase

    Show-WorkspaceInfo `
        $Preparation `
        $Tutorial.BaseCommit

    Show-WorkspaceInfo `
        $Recording `
        $Tutorial.RecordingBase

    $PreparationStatus = Get-WorkspaceStatus $Preparation
    $RecordingStatus = Get-WorkspaceStatus $Recording

    if (
        $PreparationStatus -in @('Clean', 'Modified') -and
        $RecordingStatus -in @('Clean', 'Modified')
    ) {

        $PreparationHead = Resolve-Commit `
            $Preparation.Path 'HEAD'

        $CodeMatches = Test-CodeMatch `
            $Recording.Path `
            $PreparationHead

        if ($CodeMatches) {
            Write-Field 'Tracked code match' 'Yes (preparation HEAD)'
        }
        else {
            Write-Field 'Tracked code match' 'No (preparation HEAD)'
        }
    }
    else {
        Write-Field 'Tracked code match' 'Unavailable'
    }

    Show-CommitHistory $Tutorial

    Write-Host ''
    Write-Host 'Remote information uses locally known Git references.'
    Write-Host 'Run git fetch manually to refresh remote information.'
}

# ============================================================
# COMPARE
# ============================================================

function Compare-Tutorial {
    param(
        [string]$RequestedId = '',
        [string]$Revision = ''
    )

    $Tutorial = Select-Tutorial $RequestedId

    $Preparation = Get-Workspace `
        $Tutorial 'preparation'

    $Recording = Get-Workspace `
        $Tutorial 'recording'

    Assert-Workspace $Preparation | Out-Null
    Assert-Workspace $Recording | Out-Null

    if (-not $Revision) {
        $Revision = 'HEAD'
    }

    # Resolve the comparison target from preparation,
    # not from the recording workspace.

    $TargetCommit = Resolve-Commit `
        $Preparation.Path `
        $Revision

    $PreparationHead = Resolve-Commit `
        $Preparation.Path `
        'HEAD'

    Write-Header 'COMPARE IMPLEMENTATIONS'

    Write-Field 'Tutorial ID' $Tutorial.Id
    Write-Field 'Preparation' $Preparation.Branch
    Write-Field 'Recording' $Recording.Branch
    Write-Field 'Requested revision' $Revision
    Write-Field 'Target commit' $TargetCommit

    Write-Host ''

    Invoke-Git $Preparation.Path @(
        '--no-pager',
        'log',
        '-1',
        '--oneline',
        $TargetCommit
    ) | Out-Host

    Write-Host ''

    $PreparationChanges = @(
        Get-GitStatus $Preparation.Path
    )

    $RecordingChanges = @(
        Get-GitStatus $Recording.Path
    )

    $Untracked = @(
        $RecordingChanges |
        Where-Object { $_.StartsWith('??') }
    )

    $Conflicts = @(
        $RecordingChanges |
        Where-Object {
            $_ -match '^(DD|AU|UD|UA|DU|AA|UU) '
        }
    )

    $CodeMatches = Test-CodeMatch `
        $Recording.Path `
        $TargetCommit

    if ($CodeMatches) {

        Write-Success `
            'Tracked working files match the selected commit.'
    }
    else {

        Write-WarningMessage 'Tracked code differs.'

        Write-Host ''
        Write-Host 'CHANGED FILES' -ForegroundColor Cyan

        Invoke-Git $Recording.Path @(
            'diff',
            '--name-status',
            '--ignore-submodules=none',
            $TargetCommit,
            '--'
        ) | Out-Host

        Write-Host ''
        Write-Host 'DETAILED DIFFERENCES' -ForegroundColor Cyan

        Invoke-Git $Recording.Path @(
            '--no-pager',
            'diff',
            '--no-ext-diff',
            '--ignore-submodules=none',
            $TargetCommit,
            '--'
        ) | Out-Host
    }

    if ($PreparationChanges.Count -gt 0) {

        Write-WarningMessage `
            'Preparation contains changes not included in its HEAD commit.'

        Write-Host 'Comparison uses the selected committed snapshot.'
    }
    else {
        Write-Success 'Preparation has no pending changes.'
    }

    if ($Untracked.Count -gt 0) {

        Write-WarningMessage 'Recording contains untracked files:'

        $Untracked | Out-Host
    }
    else {
        Write-Success 'Recording has no untracked files.'
    }

    if ($Conflicts.Count -gt 0) {

        Write-WarningMessage 'Recording contains unresolved conflicts:'

        $Conflicts | Out-Host
    }

    Write-Host ''

    if (
        $CodeMatches -and
        $Untracked.Count -eq 0 -and
        $Conflicts.Count -eq 0
    ) {

        Write-Success 'Recording matches the selected committed snapshot.'

        if ($TargetCommit -eq $PreparationHead) {
            Write-Success 'Target is the latest preparation commit.'
        }
        else {
            Write-Host 'Target is not the latest preparation commit.'
        }
    }
    else {

        Write-WarningMessage `
            'Recording does not fully match the selected commit.'
    }

    Write-Host ''
    Write-Host 'Ignored files are excluded.'
    Write-Host 'Run project tests separately.'
}

# ============================================================
# RESET RECORDING
# ============================================================

function Reset-Recording {
    param(
        [string]$RequestedId = '',
        [string]$Revision = ''
    )

    $Tutorial = Select-Tutorial $RequestedId

    $Preparation = Get-Workspace `
        $Tutorial 'preparation'

    $Recording = Get-Workspace `
        $Tutorial 'recording'

    $Registered = Assert-Workspace $Recording

    if ($Registered.Locked) {
        throw 'Recording workspace is locked.'
    }

    # Default reset returns to the last recording base.

    $BaseCommit = $Tutorial.RecordingBase

    # Custom revisions are resolved from preparation.

    if ($Revision) {

        Assert-Workspace $Preparation | Out-Null

        $BaseCommit = Resolve-Commit `
            $Preparation.Path `
            $Revision
    }

    $BaseCommit = Resolve-Commit `
        $script:MainRepo `
        $BaseCommit

    Write-Header 'RESET RECORDING'

    Write-Field 'Tutorial ID' $Tutorial.Id
    Write-Field 'Directory' $Recording.Path
    Write-Field 'Branch' $Recording.Branch
    Write-Field 'Previous base' $Tutorial.RecordingBase
    Write-Field 'New base' $BaseCommit

    Write-Host ''

    Invoke-Git $script:MainRepo @(
        '--no-pager',
        'log',
        '-1',
        '--oneline',
        $BaseCommit
    ) | Out-Host

    Write-Host ''

    Write-WarningMessage 'Recording changes will be discarded.'
    Write-WarningMessage 'Recording branch will be reset.'
    Write-WarningMessage 'Untracked and ignored files may be removed.'

    Write-Host ''
    Write-Host 'Preparation and original repository remain untouched.'

    Write-Host ''
    Write-Host 'Files currently eligible for cleaning:'

    Invoke-Git $Recording.Path @(
        'clean',
        '-ndx'
    ) | Out-Host

    Write-Host ''

    $Confirmation = Read-Host 'Type RESET to continue'

    if ($Confirmation -cne 'RESET') {
        Write-Host 'Cancelled.'
        return
    }

    Assert-Workspace $Recording | Out-Null

    # Preserve the previous committed recording HEAD in a
    # dedicated local backup branch before resetting.

    $PreviousHead = Resolve-Commit `
        $Recording.Path `
        'HEAD'

    $Timestamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'

    $BackupBranch = `
        "tutorial/$($Tutorial.Id)/backup/$Timestamp-$PID"

    Invoke-Git $script:MainRepo @(
        'branch',
        $BackupBranch,
        $PreviousHead
    ) | Out-Null

    Write-Success "Previous committed HEAD saved: $BackupBranch"

    Invoke-Git $Recording.Path @(
        'reset',
        '--hard',
        $BaseCommit
    ) | Out-Host

    Invoke-Git $Recording.Path @(
        'clean',
        '-fdx'
    ) | Out-Host

    $Tutorial.RecordingBase = $BaseCommit

    Save-Tutorial $Tutorial

    $Remaining = @(Get-GitStatus $Recording.Path)

    if ($Remaining.Count -gt 0) {

        Write-WarningMessage 'Some changes remain after reset.'

        $Remaining | Out-Host
    }
    else {
        Write-Success 'Recording workspace reset.'
    }

    Open-CommandPrompt $Recording.Path
}

# ============================================================
# OPEN WORKSPACE
# ============================================================

function Open-Workspace {
    param(
        [string]$RequestedId = '',
        [string]$RequestedRole = ''
    )

    $Tutorial = Select-Tutorial $RequestedId
    $Role = Select-Role $RequestedRole

    $Workspace = Get-Workspace $Tutorial $Role

    if (-not (Get-RegisteredWorktree $Workspace.Path)) {

        if (Test-Path -LiteralPath $Workspace.Path) {
            throw 'Unregistered directory already exists.'
        }

        if (-not (Test-Branch $Workspace.Branch)) {
            throw 'Workspace has not been created.'
        }

        if (Test-SamePath $Workspace.Path $script:MainRepo) {
            throw 'Cannot restore over the main repository.'
        }

        Write-Host 'Workspace directory is missing.'
        Write-Host 'Its local Git branch is still available.'

        $Confirmation = Read-Host `
            'Type RESTORE to recreate the workspace'

        if ($Confirmation -cne 'RESTORE') {
            Write-Host 'Cancelled.'
            return
        }

        Invoke-Git $script:MainRepo @(
            'worktree',
            'add',
            $Workspace.Path,
            $Workspace.Branch
        ) | Out-Host
    }

    Assert-Workspace $Workspace | Out-Null

    Open-CommandPrompt $Workspace.Path
}

# ============================================================
# DELETE WORKSPACE
# ============================================================

function Remove-Workspace {
    param(
        [string]$RequestedId = '',
        [string]$RequestedRole = ''
    )

    $Tutorial = Select-Tutorial $RequestedId
    $Role = Select-Role $RequestedRole

    $Workspace = Get-Workspace $Tutorial $Role

    Assert-WorkspaceRemovable $Workspace

    Write-Header 'DELETE WORKSPACE'

    Write-Field 'Tutorial ID' $Tutorial.Id
    Write-Field 'Role' $Workspace.Role
    Write-Field 'Directory' $Workspace.Path
    Write-Field 'Branch' $Workspace.Branch

    Write-Host ''

    $Changes = @(Get-GitStatus $Workspace.Path)

    if ($Changes.Count -gt 0) {

        Write-WarningMessage 'Workspace contains pending changes:'

        $Changes | Out-Host
    }

    if ($Role -eq 'preparation') {

        Write-WarningMessage 'You are deleting preparation.'
        Write-WarningMessage 'Commit and push important work first.'

        if (Test-Git $Workspace.Path @(
            'rev-parse',
            '--verify',
            '@{upstream}'
        )) {

            $Ahead = Invoke-Git $Workspace.Path @(
                'rev-list',
                '--count',
                '@{upstream}..HEAD'
            )

            Write-Field 'Ahead of local upstream' $Ahead
        }
        else {
            Write-WarningMessage 'No upstream branch configured.'
        }

        $ExpectedConfirmation = 'DELETE PREPARATION'
    }
    else {
        $ExpectedConfirmation = 'DELETE'
    }

    Write-Host ''

    Write-WarningMessage 'Uncommitted and ignored files will be lost.'

    Write-Host 'Local branch will be preserved.'
    Write-Host 'Remote branches will not be modified.'
    Write-Host ''

    $Confirmation = Read-Host `
        "Type $ExpectedConfirmation to continue"

    if ($Confirmation -cne $ExpectedConfirmation) {
        Write-Host 'Cancelled.'
        return
    }

    Assert-WorkspaceRemovable $Workspace

    Invoke-Git $script:MainRepo @(
        'worktree',
        'remove',
        '--force',
        $Workspace.Path
    ) | Out-Host

    Write-Success 'Workspace directory removed.'
    Write-Success 'Local branch preserved.'
    Write-Success 'No remote branch was deleted.'

    Write-Host ''
    Write-Host 'Restore it later using tutorial -o.'
}

# ============================================================
# REPAIR WORKTREES
# ============================================================

function Repair-Worktrees {
    param([string[]]$RepairParameters)

    Write-Header 'REPAIR WORKTREE CONNECTIONS'

    $Directory = (Get-Location).Path
    $MovedPaths = @()

    if ($RepairParameters.Count -gt 0) {

        $Directory = Normalize-Path $RepairParameters[0]

        if ($RepairParameters.Count -gt 1) {

            $MovedPaths = @(
                $RepairParameters |
                Select-Object -Skip 1 |
                ForEach-Object {
                    Normalize-Path $_
                }
            )
        }
    }

    if (-not (Test-Path -LiteralPath $Directory)) {
        throw 'Repository directory does not exist.'
    }

    foreach ($Path in $MovedPaths) {

        if (-not (Test-Path -LiteralPath $Path)) {
            throw "Moved workspace does not exist: $Path"
        }
    }

    Write-Field 'Repository' $Directory

    foreach ($Path in $MovedPaths) {
        Write-Field 'Moved workspace' $Path
    }

    Write-Host ''

    $Confirmation = Read-Host 'Type REPAIR to continue'

    if ($Confirmation -cne 'REPAIR') {
        Write-Host 'Cancelled.'
        return
    }

    $GitArgs = @('worktree', 'repair') + $MovedPaths

    Invoke-Git $Directory $GitArgs | Out-Host

    Write-Success 'Git worktree repair completed.'

    Push-Location -LiteralPath $Directory

    try {

        Initialize-Repository

        $Worktrees = @(Get-Worktrees $script:MainRepo)

        foreach ($Tutorial in @(Get-Tutorials)) {

            $Changed = $false

            foreach ($Role in @('preparation', 'recording')) {

                $Workspace = Get-Workspace $Tutorial $Role

                $Candidates = @(
                    $Worktrees |
                    Where-Object {
                        $_.Branch -eq $Workspace.Branch -and
                        -not $_.Prunable
                    }
                )

                if ($Candidates.Count -ne 1) {
                    continue
                }

                $Actual = $Candidates[0]

                if (-not (Test-SamePath `
                    $Workspace.Path `
                    $Actual.Path)) {

                    if (Test-SamePath `
                        $Actual.Path `
                        $script:MainRepo) {

                        throw 'Cannot associate tutorial with main repository.'
                    }

                    $CandidateWorkspace = [PSCustomObject]@{
                        Role = $Workspace.Role
                        Path = $Actual.Path
                        Branch = $Workspace.Branch
                    }

                    Assert-Workspace $CandidateWorkspace | Out-Null

                    if ($Role -eq 'preparation') {
                        $Tutorial.PreparationPath = $Actual.Path
                    }
                    else {
                        $Tutorial.RecordingPath = $Actual.Path
                    }

                    $Changed = $true

                    Write-Success "Updated $Role path: $($Actual.Path)"
                }
            }

            if ($Changed) {
                Save-Tutorial $Tutorial
            }
        }
    }
    finally {
        Pop-Location
    }

    Write-Host ''
    Write-Host 'Registered worktrees:'
    Write-Host ''

    Invoke-Git $Directory @(
        'worktree',
        'list'
    ) | Out-Host
}

# ============================================================
# COMMAND ROUTER
# ============================================================

try {

    # Parse --id independently of positional arguments.
    # A positional numeric value can therefore be a revision.

    for ($i = 1; $i -lt $Arguments.Count; $i++) {

        $Argument = $Arguments[$i]

        if ($Argument -eq '--id') {

            if ($RequestedId) {
                throw '--id can only be specified once.'
            }

            $i++

            if ($i -ge $Arguments.Count) {
                throw '--id requires a tutorial number.'
            }

            $RequestedId = $Arguments[$i]

            if ($RequestedId -notmatch '^[1-9]\d*$') {
                throw 'Tutorial ID must be a positive number.'
            }
        }
        else {
            $Parameters += $Argument
        }
    }

    if ($Command -eq '--help') {

        Show-Help

        exit 0
    }

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git is not installed or is missing from PATH.'
    }

    $SupportedCommands = @(
        '--prepare',
        '--record',
        '--reset-recording',
        '--compare',
        '--info',
        '--list',
        '--open',
        '--delete',
        '--repair'
    )

    if ($Command -notin $SupportedCommands) {
        throw "Unknown command: $Command. Use tutorial -h."
    }

    # Repair must execute before repository validation.

    if ($Command -eq '--repair') {

        if ($RequestedId) {
            throw '--id is not supported for repair.'
        }

        Repair-Worktrees $Parameters

        exit 0
    }

    Initialize-Repository

    $First = if ($Parameters.Count -gt 0) {
        $Parameters[0]
    } else {
        ''
    }

    if ($Parameters.Count -gt 1) {
        throw 'Too many arguments. Use tutorial -h.'
    }

    switch ($Command) {

        '--prepare' {

            if ($RequestedId) {
                throw 'Preparation automatically receives a new tutorial ID.'
            }

            $Revision = if ($First) {
                $First
            } else {
                'HEAD~1'
            }

            New-Preparation $Revision
        }

        '--record' {

            New-Recording `
                $RequestedId `
                $First
        }

        '--reset-recording' {

            Reset-Recording `
                $RequestedId `
                $First
        }

        '--compare' {

            Compare-Tutorial `
                $RequestedId `
                $First
        }

        '--info' {

            if ($First) {
                throw 'Usage: tutorial -i [--id ID]'
            }

            Show-TutorialInfo $RequestedId
        }

        '--list' {

            if ($First -or $RequestedId) {
                throw 'Usage: tutorial -l'
            }

            Show-TutorialList
        }

        '--open' {

            Open-Workspace `
                $RequestedId `
                $First
        }

        '--delete' {

            Remove-Workspace `
                $RequestedId `
                $First
        }
    }

    exit 0
}
catch {

    Write-Host ''
    Write-Host "[ERROR] $($_.Exception.Message)" `
        -ForegroundColor Red

    exit 1
}