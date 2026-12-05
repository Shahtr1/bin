@echo off
setlocal EnableExtensions EnableDelayedExpansion

REM ============================================================
REM GMERGE
REM ============================================================
REM
REM Schedule a Git merge using a specific GitHub identity.
REM
REM WITH repository:
REM
REM   gmerge "C:\Projects\chathub" shahbytes404 main feature/chat 2026-10-05 23:30
REM
REM WITHOUT repository:
REM
REM   gmerge shahbytes404 main feature/chat 2026-10-05 23:30
REM
REM
REM Supported accounts:
REM
REM   shahbytes404
REM   Shahtr1
REM
REM The GitHub identity is captured when the job is scheduled.
REM Changing your normal Git identity later will NOT affect
REM the scheduled merge.
REM ============================================================


REM ============================================================
REM Configuration
REM ============================================================

set "RUNNER_DIR=C:\Scripts"
set "RUNNER=%RUNNER_DIR%\gmerge-run.bat"


REM ============================================================
REM Argument handling
REM
REM WITH repository:
REM   %1 = REPO
REM   %2 = ACCOUNT
REM   %3 = TARGET_BRANCH
REM   %4 = SOURCE_BRANCH
REM   %5 = DATE
REM   %6 = TIME
REM
REM WITHOUT repository:
REM   %1 = ACCOUNT
REM   %2 = TARGET_BRANCH
REM   %3 = SOURCE_BRANCH
REM   %4 = DATE
REM   %5 = TIME
REM ============================================================

if "%~6"=="" (

    if "%~5"=="" (
        echo.
        echo Usage:
        echo   gmerge [REPO] ACCOUNT TARGET_BRANCH SOURCE_BRANCH YYYY-MM-DD HH:MM
        echo.
        echo Examples:
        echo   gmerge "C:\Projects\chathub" shahbytes404 main feature/chat 2026-10-05 23:30
        echo   gmerge shahbytes404 main feature/chat 2026-10-05 23:30
        echo.
        exit /b 1
    )

    set "REPO=%CD%"
    set "ACCOUNT=%~1"
    set "TARGET_BRANCH=%~2"
    set "SOURCE_BRANCH=%~3"
    set "RUN_DATE=%~4"
    set "RUN_TIME=%~5"

) else (

    set "REPO=%~1"
    set "ACCOUNT=%~2"
    set "TARGET_BRANCH=%~3"
    set "SOURCE_BRANCH=%~4"
    set "RUN_DATE=%~5"
    set "RUN_TIME=%~6"
)


REM ============================================================
REM Validate GitHub account
REM ============================================================

if /I "%ACCOUNT%"=="shahbytes404" (

    set "GIT_NAME=shahbytes404"
    set "GIT_EMAIL=shahrukhtramboo@gmail.com"
    set "SSH_HOST=github-shahbytes404"

) else if /I "%ACCOUNT%"=="Shahtr1" (

    set "GIT_NAME=Shahtr1"
    set "GIT_EMAIL=tramboos123@gmail.com"
    set "SSH_HOST=github-shahtr1"

) else (

    echo.
    echo ERROR: Invalid GitHub account "%ACCOUNT%"
    echo.
    echo Supported accounts:
    echo   shahbytes404
    echo   Shahtr1
    echo.
    exit /b 1
)


REM ============================================================
REM Validate required arguments
REM ============================================================

if "%TARGET_BRANCH%"=="" (
    echo.
    echo ERROR: Target branch is required.
    echo.
    exit /b 1
)

if "%SOURCE_BRANCH%"=="" (
    echo.
    echo ERROR: Source branch is required.
    echo.
    exit /b 1
)

if "%RUN_DATE%"=="" (
    echo.
    echo ERROR: Date is required.
    echo.
    exit /b 1
)

if "%RUN_TIME%"=="" (
    echo.
    echo ERROR: Time is required.
    echo.
    exit /b 1
)


REM ============================================================
REM Validate date/time
REM
REM Expected:
REM   YYYY-MM-DD HH:MM
REM
REM Also rejects a date/time that is already in the past.
REM ============================================================

powershell.exe -NoProfile -Command ^
    "$inputDateTime='%RUN_DATE% %RUN_TIME%';" ^
    "try {" ^
    "    $scheduled=[datetime]::ParseExact($inputDateTime,'yyyy-MM-dd HH:mm',[Globalization.CultureInfo]::InvariantCulture);" ^
    "    if ($scheduled -le [datetime]::Now) { exit 2 }" ^
    "} catch { exit 1 }"

if errorlevel 2 (
    echo.
    echo ERROR: The scheduled date/time is in the past.
    echo.
    echo Requested: %RUN_DATE% %RUN_TIME%
    echo.
    echo Please provide a future date and time.
    echo.
    exit /b 1
)

if errorlevel 1 (
    echo.
    echo ERROR: Invalid date/time.
    echo.
    echo Expected format:
    echo   YYYY-MM-DD HH:MM
    echo.
    echo Example:
    echo   2026-10-05 23:30
    echo.
    exit /b 1
)


REM ============================================================
REM Validate repository
REM ============================================================

if not exist "%REPO%\.git" (
    echo.
    echo ERROR: "%REPO%" is not a Git repository.
    echo.
    exit /b 1
)


REM ============================================================
REM Read GitHub repository path
REM ============================================================

pushd "%REPO%" >nul

set "ORIGIN_URL="

for /f "delims=" %%R in ('git remote get-url origin 2^>nul') do (
    set "ORIGIN_URL=%%R"
)

if not defined ORIGIN_URL (
    popd
    echo.
    echo ERROR: Could not read origin remote.
    echo.
    exit /b 1
)


REM ============================================================
REM Extract repository path from origin
REM
REM Supports:
REM
REM   https://github.com/shahbytes404/test.git
REM   git@github.com:shahbytes404/test.git
REM   git@github-shahbytes404:shahbytes404/test
REM   git@github-shahtr1:shahbytes404/test
REM ============================================================

set "REPO_PATH="

for /f "delims=" %%R in ('powershell -NoProfile -Command "$u='%ORIGIN_URL%'; if($u -match '^https?://[^/]+/(.+)$'){ $Matches[1] } elseif($u -match '^git@[^:]+:(.+)$'){ $Matches[1] }"') do (
    set "REPO_PATH=%%R"
)

popd

if not defined REPO_PATH (
    echo.
    echo ERROR: Could not determine GitHub repository from:
    echo %ORIGIN_URL%
    echo.
    exit /b 1
)


REM Remove .git suffix if present.
if /I "!REPO_PATH:~-4!"==".git" (
    set "REPO_PATH=!REPO_PATH:~0,-4!"
)


REM ============================================================
REM Create runner directory
REM ============================================================

if not exist "%RUNNER_DIR%" (
    mkdir "%RUNNER_DIR%"
)


REM ============================================================
REM Generate scheduled runner
REM ============================================================

> "%RUNNER%" (
    echo @echo off
    echo setlocal EnableExtensions EnableDelayedExpansion
    echo.
    echo REM ============================================================
    echo REM GMERGE SCHEDULED RUNNER
    echo REM ============================================================
    echo.
    echo set "REPO=%%~1"
    echo set "ACCOUNT=%%~2"
    echo set "TARGET_BRANCH=%%~3"
    echo set "SOURCE_BRANCH=%%~4"
    echo set "SSH_HOST=%%~5"
    echo set "REPO_PATH=%%~6"
    echo.
    echo set "LOG_DIR=C:\Scripts\gmerge-logs"
    echo if not exist "%%LOG_DIR%%" mkdir "%%LOG_DIR%%"
    echo.
    echo set "LOG_FILE=%%LOG_DIR%%\gm_%%ACCOUNT%%_%%SOURCE_BRANCH%%_to_%%TARGET_BRANCH%%.log"
    echo.
    echo echo ============================================================ ^>^> "%%LOG_FILE%%"
    echo echo GMERGE STARTED ^>^> "%%LOG_FILE%%"
    echo echo ============================================================ ^>^> "%%LOG_FILE%%"
    echo echo Repository: %%REPO%% ^>^> "%%LOG_FILE%%"
    echo echo Account: %%ACCOUNT%% ^>^> "%%LOG_FILE%%"
    echo echo Target: %%TARGET_BRANCH%% ^>^> "%%LOG_FILE%%"
    echo echo Source: %%SOURCE_BRANCH%% ^>^> "%%LOG_FILE%%"
    echo echo. ^>^> "%%LOG_FILE%%"
    echo.
    echo cd /d "%%REPO%%"
    echo if errorlevel 1 goto :ERROR
    echo.
    echo REM ============================================================
    echo REM Configure captured GitHub identity
    echo REM ============================================================
    echo.
    echo if /I "%%ACCOUNT%%"=="shahbytes404" ^(
    echo     git config --local user.name "shahbytes404"
    echo     git config --local user.email "shahrukhtramboo@gmail.com"
    echo ^) else if /I "%%ACCOUNT%%"=="Shahtr1" ^(
    echo     git config --local user.name "Shahtr1"
    echo     git config --local user.email "tramboos123@gmail.com"
    echo ^) else ^(
    echo     echo ERROR: Invalid account %%ACCOUNT%% ^>^> "%%LOG_FILE%%"
    echo     goto :ERROR
    echo ^)
    echo.
    echo REM ============================================================
    echo REM Configure SSH remote
    echo REM ============================================================
    echo.
    echo git remote set-url origin "git@%%SSH_HOST%%:%%REPO_PATH%%"
    echo if errorlevel 1 goto :ERROR
    echo.
    echo echo Remote configured: git@%%SSH_HOST%%:%%REPO_PATH%% ^>^> "%%LOG_FILE%%"
    echo.
    echo REM ============================================================
    echo REM Verify working tree
    echo REM ============================================================
    echo.
    echo git diff --quiet
    echo if errorlevel 1 ^(
    echo     echo ERROR: Working tree has unstaged changes. ^>^> "%%LOG_FILE%%"
    echo     goto :ERROR
    echo ^)
    echo.
    echo git diff --cached --quiet
    echo if errorlevel 1 ^(
    echo     echo ERROR: Working tree has staged changes. ^>^> "%%LOG_FILE%%"
    echo     goto :ERROR
    echo ^)
    echo.
    echo REM ============================================================
    echo REM Fetch latest remote state
    echo ============================================================
    echo.
    echo echo Fetching origin... ^>^> "%%LOG_FILE%%"
    echo git fetch --prune origin ^>^> "%%LOG_FILE%%" 2^>^&1
    echo if errorlevel 1 goto :ERROR
    echo.
    echo REM ============================================================
    echo REM Checkout target branch
    echo ============================================================
    echo.
    echo git checkout "%%TARGET_BRANCH%%" ^>^> "%%LOG_FILE%%" 2^>^&1
    echo if errorlevel 1 goto :ERROR
    echo.
    echo REM ============================================================
    echo REM Fast-forward target branch to origin
    echo ============================================================
    echo.
    echo git merge --ff-only "origin/%%TARGET_BRANCH%%" ^>^> "%%LOG_FILE%%" 2^>^&1
    echo if errorlevel 1 goto :ERROR
    echo.
    echo REM ============================================================
    echo REM Merge source into target
    echo ============================================================
    echo.
    echo git merge --no-ff "origin/%%SOURCE_BRANCH%%" -m "Merge %%SOURCE_BRANCH%% into %%TARGET_BRANCH%%" ^>^> "%%LOG_FILE%%" 2^>^&1
    echo if errorlevel 1 goto :MERGE_ERROR
    echo.
    echo REM ============================================================
    echo REM Push target branch
    echo ============================================================
    echo.
    echo git push origin "%%TARGET_BRANCH%%" ^>^> "%%LOG_FILE%%" 2^>^&1
    echo if errorlevel 1 goto :ERROR
    echo.
    echo echo ============================================================ ^>^> "%%LOG_FILE%%"
    echo echo GMERGE COMPLETED SUCCESSFULLY ^>^> "%%LOG_FILE%%"
    echo echo ============================================================ ^>^> "%%LOG_FILE%%"
    echo exit /b 0
    echo.
    echo :MERGE_ERROR
    echo echo ERROR: Merge failed. Aborting merge. ^>^> "%%LOG_FILE%%"
    echo git merge --abort ^>^> "%%LOG_FILE%%" 2^>^&1
    echo goto :ERROR
    echo.
    echo :ERROR
    echo echo ============================================================ ^>^> "%%LOG_FILE%%"
    echo echo GMERGE FAILED ^>^> "%%LOG_FILE%%"
    echo echo ============================================================ ^>^> "%%LOG_FILE%%"
    echo exit /b 1
)


REM ============================================================
REM Create unique Task Scheduler name
REM
REM Account is included so these can coexist:
REM
REM   gm_shahbytes404_test-branch_to_main
REM   gm_Shahtr1_test-branch_to_main
REM ============================================================

set "TASK_NAME=gm_%ACCOUNT%_%SOURCE_BRANCH%_to_%TARGET_BRANCH%"


REM ============================================================
REM Convert YYYY-MM-DD to Windows locale date format
REM
REM IMPORTANT:
REM
REM schtasks /SD expects the date format configured in Windows.
REM Do NOT assume MM/DD/YYYY.
REM
REM PowerShell uses the current Windows culture to generate
REM exactly the short-date format expected by schtasks.
REM ============================================================

set "TASK_DATE="

for /f "delims=" %%D in ('
    powershell.exe -NoProfile -Command ^
    "$d=[datetime]::ParseExact('%RUN_DATE%','yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture); $d.ToString([Globalization.CultureInfo]::CurrentCulture.DateTimeFormat.ShortDatePattern)"
') do (
    set "TASK_DATE=%%D"
)

if not defined TASK_DATE (
    echo.
    echo ERROR: Could not convert date for Task Scheduler.
    echo.
    exit /b 1
)


REM ============================================================
REM Show converted date internally for debugging
REM ============================================================

REM Example on dd/MM/yyyy Windows:
REM   2026-10-04 -> 04/10/2026
REM
REM Example on MM/dd/yyyy Windows:
REM   2026-10-04 -> 10/04/2026


REM ============================================================
REM Delete existing task with same name
REM ============================================================

schtasks /delete /tn "%TASK_NAME%" /f >nul 2>&1


REM ============================================================
REM Create scheduled task
REM
REM The account, SSH host and repository path are stored as
REM arguments to gmerge-run.bat.
REM ============================================================

set "TASK_COMMAND=\"%RUNNER%\" \"%REPO%\" \"%ACCOUNT%\" \"%TARGET_BRANCH%\" \"%SOURCE_BRANCH%\" \"%SSH_HOST%\" \"%REPO_PATH%\""

schtasks /create ^
    /tn "%TASK_NAME%" ^
    /tr "%TASK_COMMAND%" ^
    /sc once ^
    /sd "%TASK_DATE%" ^
    /st "%RUN_TIME%" ^
    /f

if errorlevel 1 (
    echo.
    echo ERROR: Failed to create scheduled task.
    echo.
    exit /b 1
)


REM ============================================================
REM Success
REM ============================================================

echo.
echo ============================================================
echo GMERGE SCHEDULED
echo ============================================================
echo.
echo Repository : %REPO%
echo Account    : %ACCOUNT%
echo Email      : %GIT_EMAIL%
echo Target     : %TARGET_BRANCH%
echo Source     : %SOURCE_BRANCH%
echo Date       : %RUN_DATE%
echo Time       : %RUN_TIME%
echo Task       : %TASK_NAME%
echo.
echo SSH        : %SSH_HOST%
echo Repository : %REPO_PATH%
echo.
echo Runner     : %RUNNER%
echo ============================================================
echo.

endlocal