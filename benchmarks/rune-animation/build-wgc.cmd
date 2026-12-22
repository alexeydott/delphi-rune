@echo off
setlocal
rem Build the helper only in a dedicated directory NEW or selected by the user.
rem Run from an x64 Visual Studio developer command prompt with Windows SDK and C++/WinRT.
if "%~1"=="" (echo Usage: build-wgc.cmd output-directory & exit /b 2)
where cl.exe >nul 2>nul || (echo An x64 Visual Studio developer command prompt is required. & exit /b 2)
if not exist "%~1" mkdir "%~1" || exit /b 1
pushd "%~1" || exit /b 1
cl.exe /nologo /EHsc /std:c++20 /O2 /MD /LD "%~dp0window_capture.cpp" /Fewindow_capture.dll /link d3d11.lib dxgi.lib dwmapi.lib windowsapp.lib runtimeobject.lib user32.lib
set rc=%ERRORLEVEL%
popd
exit /b %rc%