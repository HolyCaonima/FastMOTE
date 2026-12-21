@echo off
setlocal
pushd "%~dp0" || exit /b 1

if not exist ".\FastMOTE.exe" (
    echo Building FastMOTE for the first launch...
    call npm.cmd run build:native
    if errorlevel 1 goto failed
)

start "" ".\FastMOTE.exe" %*
if errorlevel 1 goto failed
popd
exit /b 0

:failed
echo Could not start FastMOTE. See the error above and the build instructions in README.md.
popd
pause
exit /b 1
