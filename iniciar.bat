@echo off
REM Instala lo necesario (solo la primera vez) y arranca el portal
cd /d "%~dp0"
if not exist venv (
    echo Creando entorno virtual...
    python -m venv venv
    call venv\Scripts\activate.bat
    pip install -r requirements.txt
) else (
    call venv\Scripts\activate.bat
)
if not exist .env copy .env.example .env
echo.
echo Abre http://127.0.0.1:5000 en el navegador
python app.py
pause
