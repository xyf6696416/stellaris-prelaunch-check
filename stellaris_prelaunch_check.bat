@echo off
setlocal EnableExtensions

REM ============================================================
REM  Stellaris 预启动检查 - 一键更新
REM  仓库: https://github.com/xyf6696416/stellaris-prelaunch-check
REM
REM  用法: 把本 bat 放进群星游戏根目录(与 stellaris.exe 同级), 双击运行
REM        目标目录 = 本脚本所在目录, 不需要任何参数
REM
REM  流程: 拉最新 release -> 对比本地 SHA256 -> 一致就跳过
REM        -> 不一致才下载 zip + 校验 + 备份 + 解压覆盖
REM
REM  兼容: Windows 7 及以上, 任意系统盘/用户名, %TEMP% 被改也能跑,
REM        不需要装 git, 只需要系统自带的 PowerShell + curl
REM ============================================================

set "TARGET=%~dp0"
if "%TARGET:~-1%"=="\" set "TARGET=%TARGET:~0,-1%"

set "REPO=xyf6696416/stellaris-prelaunch-check"
set "REPO_URL=https://github.com/%REPO%"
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

echo.
echo [1/5] Resolving latest release...
set "PSCMD=$ErrorActionPreference='Stop'; $repo='%REPO%'; $work='%WORK%'; $ua='%UA%'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $r=Invoke-WebRequest -Uri \"https://github.com/$repo/releases/latest\" -MaximumRedirection 0 -UseBasicParsing -ErrorAction SilentlyContinue; $tag=($r.Headers.Location -split '/')[-1]; if(-not $tag){ $tag='v1.0.0' }; $zip=Join-Path $work 'stellaris_lan_patch.zip'; $sums=Join-Path $work 'stellaris_lan_patch_SHA256SUMS.txt'; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/stellaris_lan_patch.zip\" -Headers @{'User-Agent'=$ua} -OutFile $zip -UseBasicParsing; Invoke-WebRequest -Uri \"https://github.com/$repo/releases/download/$tag/stellaris_lan_patch_SHA256SUMS.txt\" -Headers @{'User-Agent'=$ua} -OutFile $sums -UseBasicParsing; Write-Output $tag"
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "%PSCMD%" > "%WORK%\tag.txt" 2>nul

set /p TAG=<"%WORK%\tag.txt"
if not defined TAG (
    echo [ERROR] download failed.
    goto :fail
)
echo        tag: %TAG%

set "ZIP=%WORK%\stellaris_lan_patch.zip"
set "SUMS=%WORK%\stellaris_lan_patch_SHA256SUMS.txt"

REM ---- 算远程 zip 的 SHA256 ----
set "REMOTE_HASH="
for /f "tokens=1 delims=" %%h in ('%PS% -NoProfile -Command "[System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.IO.File]::ReadAllBytes('%ZIP%'))).Replace('-','')"') do set "REMOTE_HASH=%%h"
if not defined REMOTE_HASH (
    echo [ERROR] cannot hash remote zip.
    goto :fail
)

REM ---- 找本地已部署的 zip 副本(如果 bat 旁边有就对比) ----
set "LOCAL_HASH="
set "LOCAL_ZIP=%TARGET%\stellaris_lan_patch.zip"
if exist "%LOCAL_ZIP%" (
    for /f "tokens=1 delims=" %%h in ('%PS% -NoProfile -Command "[System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.IO.File]::ReadAllBytes('%LOCAL_ZIP%'))).Replace('-','')"') do set "LOCAL_HASH=%%h"
)

REM ---- 对比 ----
if defined LOCAL_HASH (
    if /i "%LOCAL_HASH%"=="%REMOTE_HASH%" (
        echo [2/5] Local zip hash matches remote - skipping download.
        goto :deploy
    )
)

echo [2/5] Hash mismatch or no local copy - deploying new version...

echo [3/5] Verifying SHA256...
set "EXPECT="
if exist "%SUMS%" (
    for /f "usebackq tokens=1,2" %%a in ("%SUMS%") do (
        if /i "%%b"=="stellaris_lan_patch.zip" if not defined EXPECT set "EXPECT=%%a"
    )
)
if defined EXPECT (
    if /i not "%REMOTE_HASH%"=="%EXPECT%" (
        echo [ERROR] SHA256 mismatch.
        echo         expected: %EXPECT%
        echo         actual  : %REMOTE_HASH%
        echo         package corrupted or tampered - aborting.
        goto :fail
    )
    echo        ok: %EXPECT%
) else (
    echo        [SKIP] no checksum for this zip
)

:deploy
echo [4/5] Extracting...
set "EXTRACT=%WORK%\extract"
mkdir "%EXTRACT%" >nul 2>nul
tar -xf "%ZIP%" -C "%EXTRACT%" >nul 2>nul
if not exist "%EXTRACT%\steamclient.dll" (
    "%PS%" -NoProfile -Command "Extract-Archive -LiteralPath '%ZIP%' -DestinationPath '%EXTRACT%'" >nul 2>nul
)
if not exist "%EXTRACT%\steamclient.dll" (
    for /f "delims=" %%d in ('dir /b /ad "%EXTRACT%" 2^>nul') do (
        if exist "%EXTRACT%\%%d\steamclient.dll" (
            echo        using inner folder %%d
            xcopy "%EXTRACT%\%%d\*" "%EXTRACT%\" /e /y /i >nul
        )
    )
)
if not exist "%EXTRACT%\steamclient.dll" (
    echo [ERROR] steamclient.dll not found after extraction.
    goto :fail
)

echo [5/5] Backup + deploy to target...
set "BK=%WORK%\backup"
mkdir "%BK%" >nul 2>nul
for %%f in (steamclient.dll steamclient64.dll ColdClientLoader.ini steam_settings) do (
    if exist "%TARGET%\%%f" (
        if exist "%TARGET%\%%f\" (
            xcopy "%TARGET%\%%f" "%BK%\%%f" /e /y /i >nul
        ) else (
            copy /y "%TARGET%\%%f" "%BK%\%%f" >nul
        )
        if errorlevel 1 echo        [WARN] could not back up %%f
    )
)
xcopy "%EXTRACT%\*" "%TARGET%\" /e /y /i >nul
if errorlevel 1 (
    echo [ERROR] copy failed. Is the game or launcher still running?
    goto :fail
)
REM 把新 zip 复制到目标目录供下次对比
copy /y "%ZIP%" "%TARGET%\stellaris_lan_patch.zip" >nul 2>nul

echo.
echo [DONE] deployed into %TARGET%
echo        Files: steamclient.dll, steamclient64.dll, ColdClientLoader.ini, steam_settings/, 启动游戏.exe
echo        Backup of overwritten files: %BK%
echo        Start the game via 启动游戏.exe to verify LAN works.
echo.
rd /s /q "%EXTRACT%" >nul 2>nul
exit /b 0

:fail
echo.
echo [FAILED] nothing was deployed.
echo          work dir kept: %WORK%
exit /b 1
