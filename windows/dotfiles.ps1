# Resolve the checkout from this file so the commands work from any directory.
function dot { Set-Location -LiteralPath (Split-Path -Parent $PSScriptRoot) }
function dots { git -C "$PSScriptRoot/.." status --short }

function dotpull {
    git -C "$PSScriptRoot/.." pull --ff-only
    if ($LASTEXITCODE -ne 0) { throw "Could not fast-forward the dotfiles checkout." }
}

function sync-dotfiles {
    param([string]$Message = "update dotfiles")

    dotpull
    $repo = Split-Path -Parent $PSScriptRoot
    git -C $repo add -A
    if ($LASTEXITCODE -ne 0) { throw "Could not stage dotfiles." }
    $staged = git -C $repo diff --cached --name-only
    if ($LASTEXITCODE -ne 0) { throw "Could not read staged changes." }
    if ($staged) {
        git -C $repo commit -m $Message
        if ($LASTEXITCODE -ne 0) { throw "Could not commit dotfiles." }
    }
    git -C $repo push
    if ($LASTEXITCODE -ne 0) { throw "Push failed. Retry sync-dotfiles after resolving the error." }
}

function pull-skills {
    param([switch]$IncludeLockfile)

    $ErrorActionPreference = "Stop"
    $repo = Split-Path -Parent $PSScriptRoot
    $gitDir = git -C $repo rev-parse --absolute-git-dir
    if ($LASTEXITCODE -ne 0) { throw "Could not locate the dotfiles Git directory." }
    $marker = Join-Path $gitDir "dotfiles-windows-skills-head"
    dotpull
    $current = git -C $repo rev-parse HEAD
    if ($LASTEXITCODE -ne 0) { throw "Could not read the current dotfiles commit." }
    # A separate dotpull must not consume deletion notices.
    if (Test-Path -LiteralPath $marker) {
        $previous = Get-Content -LiteralPath $marker -TotalCount 1
        git -C $repo diff --no-renames --diff-filter=D --name-status $previous $current -- skills/cc-switch skills/agents
        if ($LASTEXITCODE -ne 0) { throw "Could not compare skill snapshots." }
    } else {
        # On upgrade, report only historical removals that still exist locally.
        $removed = git -C $repo -c core.quotePath=false log --format= --name-only --no-renames --diff-filter=D -- skills/cc-switch skills/agents
        if ($LASTEXITCODE -ne 0) { throw "Could not read skill history." }
        foreach ($file in ($removed | Sort-Object -Unique)) {
            if ($file -match '^skills/(cc-switch|agents)/(.+)$') {
                $localFile = Join-Path $HOME ".$($Matches[1])/skills/$($Matches[2])"
                if ((Test-Path -LiteralPath $localFile) -and -not (Test-Path -LiteralPath (Join-Path $repo $file))) {
                    "D`t$file"
                }
            }
        }
    }

    $backup = Join-Path $repo "skills"
    foreach ($group in "cc-switch", "agents") {
        $source = Join-Path $backup $group
        $destination = Join-Path $HOME ".$group/skills"
        $items = Get-ChildItem -LiteralPath $source -Force
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        foreach ($item in $items) {
            Copy-Item -LiteralPath $item.FullName -Destination $destination -Recurse -Force
        }
    }

    $lock = Join-Path $HOME ".agents/.skill-lock.json"
    if ($IncludeLockfile -or -not (Test-Path -LiteralPath $lock)) {
        Copy-Item -LiteralPath (Join-Path $backup "agents-lock.json") -Destination $lock -Force
    }
    Set-Content -LiteralPath $marker -Value $current -Encoding Ascii
}
