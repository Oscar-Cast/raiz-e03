@echo off
rem Post-instalacion de la imagen base (crear-base.ps1, #70). VirtualBox la ejecuta una vez, en el
rem primer inicio de sesion. Solo instala las Guest Additions y reinicia: todo lo demas lo hace el
rem anfitrion por guestcontrol, que se puede repetir si algo se atora. No lleva secretos.
set GA=
for %%d in (D E F G H I) do if exist %%d:\vboxadditions\VBoxWindowsAdditions.exe set GA=%%d:\vboxadditions
if not defined GA for %%d in (D E F G H I) do if exist %%d:\VBoxWindowsAdditions.exe set GA=%%d:
if not defined GA (echo No encontre las Guest Additions> C:\Windows\Temp\raiz-postinstall.log & exit /b 1)
for %%c in (%GA%\cert\vbox*.cer) do "%GA%\cert\VBoxCertUtil.exe" add-trusted-publisher "%%c" --root "%%c"
"%GA%\VBoxWindowsAdditions.exe" /S
echo Guest Additions instaladas desde %GA%> C:\Windows\Temp\raiz-postinstall.log
shutdown.exe /r /t 5 /d p:4:1 /c "RAIZ: Guest Additions instaladas"
