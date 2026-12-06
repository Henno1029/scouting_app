@echo off
rem Starts the AI helper whenever you sign in to Windows, in a small
rem minimized window. Run stop_starting_with_windows.bat to undo.
powershell -NoProfile -Command "$s = (New-Object -ComObject WScript.Shell).CreateShortcut([Environment]::GetFolderPath('Startup') + '\Troop Manager AI helper.lnk'); $s.TargetPath = '%~dp0start_ai_helper.bat'; $s.WorkingDirectory = '%~dp0'; $s.WindowStyle = 7; $s.Save()"
echo The AI helper will now start when you sign in to Windows.
pause
