@echo off
rem Doble clic: estado de la nube y opcion de encenderla o apagarla (#85). Ver scripts\nube.ps1.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0nube.ps1" %*
pause
