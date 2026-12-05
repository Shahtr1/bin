@echo off
setlocal EnableExtensions DisableDelayedExpansion

REM ============================================================
REM TUTORIAL-RESET
REM ============================================================
REM Usage:
REM   tutorial-reset
REM   tutorial-reset HEAD~3
REM   tutorial-reset "C:\Projects\ChatHub"
REM   tutorial-reset "C:\Projects\ChatHub" HEAD~3
REM
REM Default starting commit: HEAD~1
REM Run from within a Git repository, or pass its path.
REM Put this .bat in a folder listed in the Windows PATH.
REM ============================================================

if /I "%~1"=="-h" goto :usage
if /I "%~1"=="--help" goto :usage
if /I "%~1"=="/?" goto :usage

set "REPO_INPUT=%CD%"
set "BASE_COMMIT=HEAD~1"

if not "%~1"=="" (
    if exist "%~1\NUL" (
        set "REPO_INPUT=%~1"
        if not "%~2"=="" set "BASE_COMMIT=%~2"
    ) else (
        if not "%~2"=="" (
            echo ERROR: First argument is not an existing folder: "%~1"
            exit /b 1
        )
        set "BASE_COMMIT=%~1"
    )
)

REM Resolve the repository root. Works from a subdirectory too.
set "REPO="
for /f "delims=" %%R in ('git -C "%REPO_INPUT%" rev-parse --show-toplevel 2^>nul') do set "REPO=%%R"

if not defined REPO (
    echo ERROR: "%REPO_INPUT%" is not inside a Git repository.
    exit /b 1
)

REM Make sure the starting revision exists before changing anything.
set "BASE_HASH="
for /f "delims=" %%H in ('git -C "%REPO%" rev-parse --verify "%BASE_COMMIT%^{commit}" 2^>nul') do set "BASE_HASH=%%H"

if not defined BASE_HASH (
    echo ERROR: Cannot resolve base commit "%BASE_COMMIT%".
    exit /b 1
)

for %%D in ("%REPO%") do (
    set "PROJECT_NAME=%%~nxD"
    set "PARENT=%%~dpD"
)

set "TUTORIAL_PATH=%PARENT%%PROJECT_NAME%-tutorial"
set "TUTORIAL_BRANCH=tutorial-reset-workspace"

echo.
echo ============================================================
echo  TUTORIAL RESET
echo ============================================================
echo  Original: %REPO%
echo  Tutorial: %TUTORIAL_PATH%
echo  Base:     %BASE_COMMIT% ^(%BASE_HASH%^)
echo.
echo WARNING: Any changes in the existing tutorial worktree and
echo          commits unique to its dedicated branch will be lost.
echo          Your original repository files will not be reset.
echo.

set /p "CONFIRM=Type RESET to recreate the tutorial: "

if not "%CONFIRM%"=="RESET" (
    echo Cancelled.
    exit /b 0
)

REM Remove the old registered worktree BEFORE deleting its branch.
REM Git safely refuses removal when the path is not a registered worktree.
REM Do not use `if exist "path\NUL"` here: its directory detection
REM can be unreliable on Windows. Query Git's worktree registration.

set "IS_REGISTERED="

for /f "usebackq delims=" %%W in (`git -C "%REPO%" worktree list --porcelain`) do (
    call :checkWorktreeLine "%%W"
)

if defined IS_REGISTERED (
    echo.
    echo Removing previous tutorial worktree...

    git -C "%REPO%" worktree remove --force --force "%TUTORIAL_PATH%"

    if errorlevel 1 (
        echo ERROR: Could not remove tutorial worktree.
        echo Close any editor or process holding files open, then retry.
        exit /b 1
    )
) else (
    if exist "%TUTORIAL_PATH%\" (
        echo ERROR: Tutorial path exists, but is not registered as a Git worktree.
        echo Refusing to delete an unrelated directory: "%TUTORIAL_PATH%"
        exit /b 1
    )
)

REM Clear stale registrations for already-deleted worktrees.
git -C "%REPO%" worktree prune

if errorlevel 1 (
    echo ERROR: Could not prune stale worktree registrations.
    exit /b 1
)

REM Remove the dedicated tutorial branch, if one exists.
git -C "%REPO%" show-ref --verify --quiet "refs/heads/%TUTORIAL_BRANCH%"

if not errorlevel 1 (
    echo Removing old tutorial branch...

    git -C "%REPO%" branch -D "%TUTORIAL_BRANCH%"

    if errorlevel 1 (
        echo ERROR: Could not remove the old tutorial branch.
        exit /b 1
    )
)

REM Recreate tutorial at the chosen starting commit.
echo Creating fresh tutorial...

git -C "%REPO%" worktree add -b "%TUTORIAL_BRANCH%" "%TUTORIAL_PATH%" "%BASE_HASH%"

if errorlevel 1 (
    echo ERROR: Failed to create tutorial worktree.
    exit /b 1
)

echo.
echo SUCCESS: Fresh tutorial ready at:
echo %TUTORIAL_PATH%

REM Open Command Prompt in the new tutorial directory.
start "" cmd /k cd /d "%TUTORIAL_PATH%"

exit /b 0

:usage
echo.
echo Usage: tutorial-reset [REPO_DIRECTORY] [BASE_COMMIT]
echo        tutorial-reset [BASE_COMMIT]
echo.
echo Examples:
echo   tutorial-reset
echo   tutorial-reset HEAD~3
echo   tutorial-reset "C:\Projects\ChatHub"
echo   tutorial-reset "C:\Projects\ChatHub" HEAD~5
echo.
exit /b 0

:checkWorktreeLine
set "WT_LINE=%~1"

if /I not "%WT_LINE:~0,9%"=="worktree " exit /b 0

set "WT_PATH=%WT_LINE:~9%"

REM Windows file path comparison is case-insensitive and accepts either separator.
set "WT_PATH=%WT_PATH:/=\%"

if /I "%WT_PATH%"=="%TUTORIAL_PATH%" set "IS_REGISTERED=1"

exit /b 0