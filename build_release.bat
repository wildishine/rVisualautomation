@echo off
echo ==========================================
echo Building rVisualautomation (Release)
echo ==========================================

:: 1. Configure CMake
echo [1/3] Configuring CMake...
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
if %errorlevel% neq 0 exit /b %errorlevel%

:: 2. Build
echo [2/3] Compiling...
cmake --build build --config Release
if %errorlevel% neq 0 exit /b %errorlevel%

:: 3. Deploy Dependencies
echo [3/3] Deploying Dependencies (Qt & FFmpeg)...
:: Run windeployqt
windeployqt build/apprVisualautomation.exe --qmldir ui --no-translations --no-compiler-runtime

:: Copy FFmpeg DLLs if they exist in C:\ffmpeg\bin
if exist "C:\ffmpeg\bin" (
    echo Copying FFmpeg DLLs...
    copy /Y "C:\ffmpeg\bin\*.dll" "build\" >nul
) else (
    echo WARNING: C:\ffmpeg\bin not found. Make sure FFmpeg DLLs are in the build folder.
)

echo ==========================================
echo Build Complete!
echo Run the app using: .\build\apprVisualautomation.exe
echo ==========================================
pause
