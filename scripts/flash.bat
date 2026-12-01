@echo off
setlocal EnableExtensions
title JIDU6J11 OpenWrt installer
color 0A

set "HERE=%~dp0"
set "STOCK=192.168.31.1"
set "NEW=192.168.1.1"
set "MAX_TRIES=90"
set "FACTORY="
set "SYSUP="

echo ======================================================
echo   JIDU6J11  -  OpenWrt installer
echo ======================================================
echo.

for %%F in ("%HERE%*factory.ubi") do echo %%~nxF | find /i "squashfs" >nul || set "FACTORY=%%~fF"
for %%F in ("%HERE%*sysupgrade.bin") do set "SYSUP=%%~fF"

if not defined FACTORY ( echo [x] no initramfs *factory.ubi beside this script (a squashfs one soft-bricks: it needs bootargs) & goto :end )
if not defined SYSUP   ( echo [x] no *sysupgrade.bin beside this script & goto :end )
if not exist "%HERE%flash.sh" ( echo [x] flash.sh missing & goto :end )

echo [i] factory    : %FACTORY%
echo [i] sysupgrade : %SYSUP%
echo.

call :wait_for %STOCK% "stock firmware"
if errorlevel 1 goto :end

echo [*] phase 1: uploading initramfs image and flasher
scp -O -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL "%FACTORY%" "%HERE%flash.sh" root@%STOCK%:/tmp/
if errorlevel 1 ( echo [x] upload failed & goto :end )

echo [*] phase 1: writing the idle slot
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL root@%STOCK% "sed -i 's/\r$//' /tmp/flash.sh 2>/dev/null; sh /tmp/flash.sh"

echo [*] waiting 90 s for the temporary system
timeout /t 90 /nobreak >nul

call :wait_for %NEW% "temporary OpenWrt"
if errorlevel 1 goto :end

echo [*] phase 2: uploading the sysupgrade image
timeout /t 5 >nul
scp -O -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL "%SYSUP%" root@%NEW%:/tmp/sysupgrade.bin
if errorlevel 1 ( echo [x] upload failed & goto :end )

echo [*] phase 2: applying the permanent image
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL root@%NEW% "sysupgrade -v -n /tmp/sysupgrade.bin"

echo [*] waiting 90 s for the final reboot
timeout /t 90 /nobreak >nul

echo.
echo ======================================================
echo   done - open http://%NEW%/
echo ======================================================
goto :end

:wait_for
set "HOST=%~1"
set "WHAT=%~2"
set /a n=0
echo [*] waiting for %WHAT% at %HOST%
:wf_loop
ping -n 1 -w 1000 %HOST% >nul 2>&1
if not errorlevel 1 (
	echo [+] %WHAT% reachable
	exit /b 0
)
set /a n+=1
if %n% GEQ %MAX_TRIES% (
	echo [x] timed out waiting for %WHAT%
	exit /b 1
)
timeout /t 2 >nul
goto :wf_loop

:end
echo.
pause
exit /b