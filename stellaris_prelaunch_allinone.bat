@echo off
setlocal EnableExtensions

REM ============================================================
REM  Stellaris 预启动检查 - 一键更新 (集成版)
REM  仓库: https://github.com/xyf6696416/stellaris-prelaunch-check
REM
REM  用法: 把本 bat 放进群星游戏根目录(与 stellaris.exe 同级), 双击运行
REM        目标目录 = 本脚本所在目录, 不需要任何参数
REM
REM  流程:
REM    [A] 多线程优化插件 (上游 tom63001/TrueMultiThreadingStellaris)
REM        拉最新 release -> 对比本地 SHA256 -> 一致跳过 -> 不一致下载+校验+部署
REM    [B] 局域网联机补丁 (本仓 stellaris_lan_patch.zip)
REM        拉最新 release -> 对比本地 SHA256 -> 一致跳过 -> 不一致下载+校验+部署
REM
REM  兼容: Windows 7 及以上, 任意系统盘/用户名, %TEMP% 被改也能跑,
REM        不需要装 git, 只需要系统自带的 PowerShell + curl + tar
REM ============================================================

set "TARGET=%~dp0"
if "%TARGET:~-1%"=="\" set "TARGET=%TARGET:~0,-1%"

set "REPO_A=tom63001/TrueMultiThreadingStellaris"
set "REPO_B=xyf6696416/stellaris-prelaunch-check"
set "UA=StellarisPrelaunchCheck/1.0"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell"

REM ---- 工作目录 ----
set "WORK=%TEMP%\stellaris_prelaunch"
if not defined TEMP set "WORK=%TARGET%"
if exist "%WORK%" rd /s /q "%WORK%" >nul 2>nul
mkdir "%WORK%" >nul 2>nul
if not exist "%WORK%" set "WORK=%TARGET%\_stellaris_prelaunch"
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

REM ============================================================
REM  [A] 多线程优化插件
REM ============================================================
echo.
echo ============================================================
echo  [A] 多线程优化插件 - %REPO_A%
echo ============================================================

set "PSCMD_A=$ErrorActionPreference='Stop'; $repo='%REPO_A%'; $work='%WORK%'; $ua='%UA%'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $r=Invoke-WebRequest -Uri \"https://github.com/$repo/releases/latest\" -MaximumRedirection 0 -UseBasicParsing -ErrorAction SilentlyContinue; $tag=($r.Headers.Location -split '/')[-1]; if(-not $tag){ $tag='v1.2.0' }; $zip=Join-Path $work 'stellaris_mt_universal_win64.zip'; $sums=Join-Path $work 'mt_SHA256SUMS.txt'; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/stellaris_mt_universal_win64.zip\" -Headers @{'User-Agent'=$ua} -OutFile $zip -UseBasicParsing; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/SHA256SUMS.txt\" -Headers @{'User-Agent'=$ua} -OutFile $sums -UseBasicParsing; Write-Output $tag"
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "%PSCMD_A%" > "%WORK%\tag_a.txt" 2>nul
set /p TAG_A=<"%WORK%\tag_a.txt"
if not defined TAG_A (
    echo [ERROR] [A] download failed.
    goto :fail
)
echo        tag: %TAG_A%

set "ZIP_A=%WORK%\stellaris_mt_universal_win64.zip"
set "SUMS_A=%WORK%\mt_SHA256SUMS.txt"

set "REMOTE_HASH_A="
for /f "tokens=1 delims=" %%h in ('%PS% -NoProfile -Command "[System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.IO.File]::ReadAllBytes('%ZIP_A%'))).Replace('-','')"') do set "REMOTE_HASH_A=%%h"
if not defined REMOTE_HASH_A (
    echo [ERROR] [A] cannot hash remote zip.
    goto :fail
)

set "LOCAL_HASH_A="
set "LOCAL_ZIP_A=%TARGET%\stellaris_mt_universal_win64.zip"
if exist "%LOCAL_ZIP_A%" (
    for /f "tokens=1 delims=" %%h in ('%PS% -NoProfile -Command "[System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.IO.File]::ReadAllBytes('%LOCAL_ZIP_A%'))).Replace('-','')"') do set "LOCAL_HASH_A=%%h"
)

if defined LOCAL_HASH_A (
    if /i "%LOCAL_HASH_A%"=="%REMOTE_HASH_A%" (
        echo [A] Local zip hash matches remote - skipping download.
        goto :deploy_a
    )
)

echo [A] Hash mismatch or no local copy - deploying new version...

set "EXPECT_A="
if exist "%SUMS_A%" (
    for /f "usebackq tokens=1,2" %%a in ("%SUMS_A%") do (
        if /i "%%b"=="stellaris_mt_universal_win64.zip" if not defined EXPECT_A set "EXPECT_A=%%a"
    )
)
if defined EXPECT_A (
    if /i not "%REMOTE_HASH_A%"=="%EXPECT_A%" (
        echo [ERROR] [A] SHA256 mismatch.
        echo         expected: %EXPECT_A%
        echo         actual  : %REMOTE_HASH_A%
        echo         package corrupted or tampered - aborting.
        goto :fail
    )
    echo        ok: %EXPECT_A%
) else (
    echo        [SKIP] [A] no checksum for this zip
)

:deploy_a
echo [A] Extracting...
set "EXTRACT_A=%WORK%\extract_a"
mkdir "%EXTRACT_A%" >nul 2>nul
tar -xf "%ZIP_A%" -C "%EXTRACT_A%" >nul 2>nul
if not exist "%EXTRACT_A%\version.dll" (
    "%PS%" -NoProfile -Command "Extract-Archive -LiteralPath '%ZIP_A%' -DestinationPath '%EXTRACT_A%'" >nul 2>nul
)
if not exist "%EXTRACT_A%\version.dll" (
    for /f "delims=" %%d in ('dir /b /ad "%EXTRACT_A%" 2^>nul') do (
        if exist "%EXTRACT_A%\%%d\version.dll" (
            echo        using inner folder %%d
            xcopy "%EXTRACT_A%\%%d\*" "%EXTRACT_A%\" /e /y /i >nul
        )
    )
)
if not exist "%EXTRACT_A%\version.dll" (
    echo [ERROR] [A] version.dll not found after extraction.
    goto :fail
)

echo [A] Backup + deploy to target...
set "BK_A=%WORK%\backup_a"
mkdir "%BK_A%" >nul 2>nul
for %%f in (version.dll stellaris_mt.ini) do (
    if exist "%TARGET%\%%f" (
        copy /y "%TARGET%\%%f" "%BK_A%\%%f" >nul
        if errorlevel 1 echo        [WARN] [A] could not back up %%f
    )
)
xcopy "%EXTRACT_A%\*" "%TARGET%\" /e /y /i >nul
if errorlevel 1 (
    echo [ERROR] [A] copy failed. Is the game or launcher still running?
    goto :fail
)
copy /y "%ZIP_A%" "%TARGET%\stellaris_mt_universal_win64.zip" >nul 2>nul

echo [A] DONE - version.dll, stellaris_mt.ini deployed.

REM ============================================================
REM  [B] 局域网联机补丁
REM ============================================================
echo.
echo ============================================================
echo  [B] 局域网联机补丁 - %REPO_B%
echo ============================================================

set "PSCMD_B=$ErrorActionPreference='Stop'; $repo='%REPO_B%'; $work='%WORK%'; $ua='%UA%'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $r=Invoke-WebRequest -Uri \"https://github.com/$repo/releases/latest\" -MaximumRedirection 0 -UseBasicParsing -ErrorAction SilentlyContinue; $tag=($r.Headers.Location -split '/')[-1]; if(-not $tag){ $tag='v1.0.0' }; $zip=Join-Path $work 'stellaris_lan_patch.zip'; $sums=Join-Path $work 'lan_SHA256SUMS.txt'; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/stellaris_lan_patch.zip\" -Headers @{'User-Agent'=$ua} -OutFile $zip -UseBasicParsing; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/stellaris_lan_patch_SHA256SUMS.txt\" -Headers @{'User-Agent'=$ua} -OutFile $sums -UseBasicParsing; Write-Output $tag"
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "%PSCMD_B%" > "%WORK%\tag_b.txt" 2>nul
set /p TAG_B=<"%WORK%\tag_b.txt"
if not defined TAG_B (
    echo [ERROR] [B] download failed.
    goto :fail
)
echo        tag: %TAG_B%

set "ZIP_B=%WORK%\stellaris_lan_patch.zip"
set "SUMS_B=%WORK%\lan_SHA256SUMS.txt"

set "REMOTE_HASH_B="
for /f "tokens=1 delims=" %%h in ('%PS% -NoProfile -Command "[System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.IO.File]::ReadAllBytes('%ZIP_B%'))).Replace('-','')"') do set "REMOTE_HASH_B=%%h"
if not defined REMOTE_HASH_B (
    echo [ERROR] [B] cannot hash remote zip.
    goto :fail
)

set "LOCAL_HASH_B="
set "LOCAL_ZIP_B=%TARGET%\stellaris_lan_patch.zip"
if exist "%LOCAL_ZIP_B%" (
    for /f "tokens=1 delims=" %%h in ('%PS% -NoProfile -Command "[System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.IO.File]::ReadAllBytes('%LOCAL_ZIP_B%'))).Replace('-','')"') do set "LOCAL_HASH_B=%%h"
)

if defined LOCAL_HASH_B (
    if /i "%LOCAL_HASH_B%"=="%REMOTE_HASH_B%" (
        echo [B] Local zip hash matches remote - skipping download.
        goto :deploy_b
    )
)

echo [B] Hash mismatch or no local copy - deploying new version...

set "EXPECT_B="
if exist "%SUMS_B%" (
    for /f "usebackq tokens=1,2" %%a in ("%SUMS_B%") do (
        if /i "%%b"=="stellaris_lan_patch.zip" if not defined EXPECT_B set "EXPECT_B=%%a"
    )
)
if defined EXPECT_B (
    if /i not "%REMOTE_HASH_B%"=="%EXPECT_B%" (
        echo [ERROR] [B] SHA256 mismatch.
        echo         expected: %EXPECT_B%
        echo         actual  : %REMOTE_HASH_B%
        echo         package corrupted or tampered - aborting.
        goto :fail
    )
    echo        ok: %EXPECT_B%
) else (
    echo        [SKIP] [B] no checksum for this zip
)

:deploy_b
echo [B] Extracting...
set "EXTRACT_B=%WORK%\extract_b"
mkdir "%EXTRACT_B%" >nul 2>nul
tar -xf "%ZIP_B%" -C "%EXTRACT_B%" >nul 2>nul
if not exist "%EXTRACT_B%\steamclient.dll" (
    "%PS%" -NoProfile -Command "Extract-Archive -LiteralPath '%ZIP_B%' -DestinationPath '%EXTRACT_B%'" >nul 2>nul
)
if not exist "%EXTRACT_B%\steamclient.dll" (
    for /f "delims=" %%d in ('dir /b /ad "%EXTRACT_B%" 2^>nul') do (
        if exist "%EXTRACT_B%\%%d\steamclient.dll" (
            echo        using inner folder %%d
            xcopy "%EXTRACT_B%\%%d\*" "%EXTRACT_B%\" /e /y /i >nul
        )
    )
)
if not exist "%EXTRACT_B%\steamclient.dll" (
    echo [ERROR] [B] steamclient.dll not found after extraction.
    goto :fail
)

echo [B] Backup + deploy to target...
set "BK_B=%WORK%\backup_b"
mkdir "%BK_B%" >nul 2>nul
for %%f in (steamclient.dll steamclient64.dll ColdClientLoader.ini steam_settings) do (
    if exist "%TARGET%\%%f" (
        if exist "%TARGET%\%%f\" (
            xcopy "%TARGET%\%%f" "%BK_B%\%%f" /e /y /i >nul
        ) else (
            copy /y "%TARGET%\%%f" "%BK_B%\%%f" >nul
        )
        if errorlevel 1 echo        [WARN] [B] could not back up %%f
    )
)
xcopy "%EXTRACT_B%\*" "%TARGET%\" /e /y /i >nul
if errorlevel 1 (
    echo [ERROR] [B] copy failed. Is the game or launcher still running?
    goto :fail
)
copy /y "%ZIP_B%" "%TARGET%\stellaris_lan_patch.zip" >nul 2>nul

echo [B] DONE - steamclient.dll, steamclient64.dll, ColdClientLoader.ini, steam_settings/, 启动游戏.exe deployed.

echo.
echo ============================================================
echo  ALL DONE
echo ============================================================
echo  [A] 多线程优化插件: version.dll + stellaris_mt.ini
echo  [B] 局域网联机补丁: steamclient*.dll + ColdClientLoader.ini + steam_settings/ + 启动游戏.exe
echo  备份目录: %WORK%\backup_a, %WORK%\backup_b
echo  启动游戏 via 启动游戏.exe 验证联机, 或直接 stellaris.exe 验证多线程插件.
echo.
rd /s /q "%EXTRACT_A%" >nul 2>nul
rd /s /q "%EXTRACT_B%" >nul 2>nul
exit /b 0

:fail
echo.
echo [FAILED] nothing was deployed.
echo          work dir kept: %WORK%
exit /b 1