@echo off
setlocal EnableExtensions

REM ============================================================
REM  Stellaris 多线程优化插件 - 一键获取最新预编译包
REM  上游: https://github.com/tom63001/TrueMultiThreadingStellaris
REM
REM  用法: 把本 bat 放进群星游戏根目录(与 stellaris.exe 同级), 双击运行
REM        目标目录 = 本脚本所在目录, 不需要任何参数
REM
REM  流程: GitHub Releases 拿最新 tag -> 下载 win64 zip + SHA256SUMS
REM        -> 校验 -> 备份将被覆盖的文件 -> 解压覆盖到脚本所在目录
REM
REM  兼容: Windows 7 及以上, 任意系统盘/用户名, %TEMP% 被改也能跑,
REM        不需要装 git, 只需要系统自带的 PowerShell + curl
REM ============================================================

set "TARGET=%~dp0"
if "%TARGET:~-1%"=="\" set "TARGET=%TARGET:~0,-1%"

set "REPO=tom63001/TrueMultiThreadingStellaris"
set "REPO_URL=https://github.com/%REPO%"
set "UA=StellarisMT-Updater/1.0"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell"

REM ---- 工作目录 ----
set "WORK=%TEMP%\stellaris_mt_update"
if not defined TEMP set "WORK=%TARGET%"
if exist "%WORK%" rd /s /q "%WORK%" >nul 2>nul
mkdir "%WORK%" >nul 2>nul
if not exist "%WORK%" set "WORK=%TARGET%\_stellaris_mt_update"
mkdir "%WORK%" >nul 2>nul
if not exist "%WORK%" (
    echo [ERROR] cannot create work folder
    goto :fail
)

echo [INFO] target: %TARGET%
if not exist "%TARGET%\stellaris.exe" (
    echo [WARN] stellaris.exe not in target - put this bat in the game folder.
)

tasklist /fi "imagename eq stellaris.exe" 2>nul | find /i "stellaris.exe" >nul
if not errorlevel 1 (
    echo [WARN] stellaris.exe is running. Close the game first.
    echo        Press any key to continue anyway...
    pause >nul
)

echo.
echo [1/4] Downloading latest release...
set "PSCMD=$ErrorActionPreference='Stop'; $repo='%REPO%'; $work='%WORK%'; $ua='%UA%'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $r=Invoke-WebRequest -Uri \"https://github.com/$repo/releases/latest\" -MaximumRedirection 0 -UseBasicParsing -ErrorAction SilentlyContinue; $tag=($r.Headers.Location -split '/')[-1]; if(-not $tag){ $tag='v1.2.0' }; $zip=Join-Path $work 'stellaris_mt_universal_win64.zip'; $sums=Join-Path $work 'SHA256SUMS.txt'; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/stellaris_mt_universal_win64.zip\" -Headers @{'User-Agent'=$ua} -OutFile $zip -UseBasicParsing; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/SHA256SUMS.txt\" -Headers @{'User-Agent'=$ua} -OutFile $sums -UseBasicParsing; Write-Output $tag"
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "%PSCMD%" > "%WORK%\tag.txt" 2>nul

set /p TAG=<"%WORK%\tag.txt"
if not defined TAG (
    echo [ERROR] download failed.
    goto :fail
)
echo        tag: %TAG%

echo [2/4] Verifying SHA256...
set "ZIP=%WORK%\stellaris_mt_universal_win64.zip"
set "SUMS=%WORK%\SHA256SUMS.txt"
set "EXPECT="
if exist "%SUMS%" (
    for /f "usebackq tokens=1,2" %%a in ("%SUMS%") do (
        if /i "%%b"=="stellaris_mt_universal_win64.zip" if not defined EXPECT set "EXPECT=%%a"
    )
)
if not defined EXPECT (
    echo        [SKIP] no checksum for this zip
    goto :verify_done
)
set "ACTUAL="
for /f "delims=" %%h in ('"%PS%" -NoProfile -Command "[System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.IO.File]::ReadAllBytes('%ZIP%'))).Replace('-','')" 2^>nul') do set "ACTUAL=%%h"
if not defined ACTUAL (
    echo        [SKIP] hash tool unavailable
    goto :verify_done
)
if /i not "%ACTUAL%"=="%EXPECT%" (
    echo [ERROR] SHA256 mismatch.
    echo         expected: %EXPECT%
    echo         actual  : %ACTUAL%
    echo         package corrupted or tampered - aborting.
    goto :fail
)
echo        ok: %EXPECT%
:verify_done

echo [3/4] Extracting...
set "EXTRACT=%WORK%\extract"
mkdir "%EXTRACT%" >nul 2>nul
tar -xf "%ZIP%" -C "%EXTRACT%" >nul 2>nul
if not exist "%EXTRACT%\version.dll" (
    "%PS%" -NoProfile -Command "Extract-Archive -LiteralPath '%ZIP%' -DestinationPath '%EXTRACT%'" >nul 2>nul
)
if not exist "%EXTRACT%\version.dll" (
    for /f "delims=" %%d in ('dir /b /ad "%EXTRACT%" 2^>nul') do (
        if exist "%EXTRACT%\%%d\version.dll" (
            echo        using inner folder %%d
            xcopy "%EXTRACT%\%%d\*" "%EXTRACT%\" /e /y /i >nul
        )
    )
)
if not exist "%EXTRACT%\version.dll" (
    echo [ERROR] version.dll not found after extraction.
    goto :fail
)

echo [4/4] Backup + deploy to target...
set "BK=%WORK%\backup"
mkdir "%BK%" >nul 2>nul
for %%f in (version.dll stellaris_mt.ini) do (
    if exist "%TARGET%\%%f" (
        copy /y "%TARGET%\%%f" "%BK%\%%f" >nul
        if errorlevel 1 echo        [WARN] could not back up %%f
    )
)
xcopy "%EXTRACT%\*" "%TARGET%\" /e /y /i >nul
if errorlevel 1 (
    echo [ERROR] copy failed. Is the game or launcher still running?
    goto :fail
)

echo.
echo [DONE] deployed into %TARGET%
echo        Files: version.dll, stellaris_mt.ini, stellaris_mt.ini.example, INSTALL.md, ...
echo        Backup of overwritten files: %BK%
echo        Start the game to verify stellaris_mt.log appears in the game folder.
echo.
rd /s /q "%EXTRACT%" >nul 2>nul
exit /b 0

:fail
echo.
echo [FAILED] nothing was deployed.
echo          work dir kept: %WORK%
exit /b 1
