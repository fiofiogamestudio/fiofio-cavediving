@echo off
setlocal
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 1
cd /d "%~dp0"
cl.exe /nologo /MT /EHsc /O2 /fp:fast /std:c++17 /DNDEBUG make_pages.cpp /Fe:generate.exe
if errorlevel 1 exit /b 1
generate.exe ../game/scan Sump9.vgp >scan.csv || exit /b 1
generate.exe ../game Veliko.vgp >main.csv || exit /b 1
