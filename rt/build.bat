@echo off
setlocal
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 exit /b 1
cd /d "%~dp0"
if exist trace.hlsl (
 dxc /T cs_6_5 /E transport /O3 /Fh transport.h /Vn transport trace.hlsl || exit /b 1
 dxc /T cs_6_5 /E visibility /O3 /Fh direct.h /Vn direct trace.hlsl || exit /b 1
 dxc /T cs_6_5 /E resolveForward /O3 /Fh forward.h /Vn forwardMask trace.hlsl || exit /b 1
 dxc /T cs_6_5 /E meniscus38 /O3 /Fh meniscus.h /Vn poolRays trace.hlsl || exit /b 1
 dxc /T cs_6_5 /E resolvePools52 /O3 /Fh resolvePools.h /Vn poolResolve trace.hlsl || exit /b 1
 dxc /T cs_6_5 /E bubble76 /O3 /Fh bubble76.h /Vn bubbleRays76 trace.hlsl || exit /b 1
 dxc /T cs_6_5 /E cast79 /O3 /Fh cast79.h /Vn castRays79 trace.hlsl || exit /b 1
 dxc /T cs_6_5 /E filterGI /O3 /Fh blur.h /Vn blur trace.hlsl || exit /b 1
)
cl /nologo /MT /EHsc /O2 /fp:fast /std:c++17 /DNDEBUG /D_CRT_SECURE_NO_WARNINGS trace.cpp d3d12.lib dxgi.lib /link /SUBSYSTEM:WINDOWS /ENTRY:mainCRTStartup /OUT:BelowLight.exe
