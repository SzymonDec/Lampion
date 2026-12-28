@echo off
title Lampion
cd /d "%~dp0"
python -c "import pyproj, PIL" 2>nul || python -m pip install -r tools\requirements.txt || goto problem
python tools\desktop.py || goto problem
exit /b
:problem
echo.
echo Lampion could not start. Is Python installed? See README.md
pause
