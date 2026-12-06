@echo off

doskey idea=powershell -NoProfile -Command "$exe = Get-ChildItem 'C:\Program Files\JetBrains\IntelliJ IDEA*\bin\idea64.exe' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($exe) { Start-Process $exe.FullName -ArgumentList '$*' } else { Write-Host 'IntelliJ IDEA not found' }"