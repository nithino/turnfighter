@echo off
rem TurnFighter, Unreal version. Double-click to compile the game and open it in the editor.
rem   Unreal-TurnFighter.bat play      compile, then run the game in its own window
rem   Unreal-TurnFighter.bat light     the same, for a PC without a graphics card
rem   Unreal-TurnFighter.bat package   make a stand-alone Windows build in unreal\Packaged
setlocal
set "VERSION=5.9"
set "PROJECT=%~dp0TurnFighterUE\TurnFighterUE.uproject"
set "MODE=%~1"

set "ENGINE="
for /f "tokens=2,*" %%A in ('reg query "HKLM\SOFTWARE\EpicGames\Unreal Engine\%VERSION%" /v InstalledDirectory 2^>nul ^| find "InstalledDirectory"') do set "ENGINE=%%B"
if not defined ENGINE if exist "%ProgramFiles%\Epic Games\UE_%VERSION%\Engine" set "ENGINE=%ProgramFiles%\Epic Games\UE_%VERSION%"
if not defined ENGINE (
  echo Unreal Engine %VERSION% was not found.
  echo Install it from the Epic Games Launcher: Unreal Engine ^> Library ^> + ^> %VERSION%
  goto :failed
)
echo Using Unreal Engine in "%ENGINE%"

echo.
echo === Compiling (the first time takes several minutes) ===
call "%ENGINE%\Engine\Build\BatchFiles\Build.bat" TurnFighterUEEditor Win64 Development -Project="%PROJECT%" -WaitMutex
if errorlevel 1 goto :failed

if /i "%MODE%"=="play" goto :play
if /i "%MODE%"=="light" goto :light
if /i "%MODE%"=="package" goto :package
start "" "%ENGINE%\Engine\Binaries\Win64\UnrealEditor.exe" "%PROJECT%"
exit /b 0

:play
call :materials
if errorlevel 1 goto :failed
start "" "%ENGINE%\Engine\Binaries\Win64\UnrealEditor.exe" "%PROJECT%" -game -windowed -ResX=1600 -ResY=900
exit /b 0

:light
call :materials
if errorlevel 1 goto :failed
start "" "%ENGINE%\Engine\Binaries\Win64\UnrealEditor.exe" "%PROJECT%" -game -windowed -ResX=1280 -ResY=720 -dx11 -TFLight
exit /b 0

:package
call :materials
if errorlevel 1 goto :failed
echo.
echo === Packaging (the first time can take half an hour or more) ===
call "%ENGINE%\Engine\Build\BatchFiles\RunUAT.bat" BuildCookRun -project="%PROJECT%" -platform=Win64 -clientconfig=Shipping -build -cook -stage -pak -archive -archivedirectory="%~dp0Packaged" -noP4 -utf8output
if errorlevel 1 goto :failed
echo Done: "%~dp0Packaged"
pause
exit /b 0

:materials
echo.
echo === Making materials ===
"%ENGINE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%PROJECT%" -run=pythonscript -script="%~dp0TurnFighterUE\Content\Python\tf_materials.py" -unattended -nosplash
exit /b %errorlevel%

:failed
echo.
echo It did not work. Copy the red or "error" lines above and send them to Claude.
pause
exit /b 1
