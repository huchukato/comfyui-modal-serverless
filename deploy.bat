@echo off
rem Deploy Forge ComfyUI workers to Modal - one app per model family.
rem   deploy.bat            all families (mmh3 ltx25 qwen21)
rem   deploy.bat mmh3       one family
rem Env: FORGE_TOKEN (optional - Bearer auth on /run /status /cancel),
rem      FORGE_VOLUME, FORGE_GPU, FORGE_MIN_CONTAINERS - see modal_app.py.
setlocal enabledelayedexpansion
cd /d "%~dp0"

where modal >nul 2>&1
if errorlevel 1 (
  echo modal CLI not found - pip install modal
  exit /b 1
)
modal profile current >nul 2>&1
if errorlevel 1 (
  echo Not authenticated - run: modal token new
  exit /b 1
)

if "%~1"=="" (
  set "FAMS=mmh3 ltx25 qwen21"
) else (
  set "FAMS=%*"
)

for %%f in (%FAMS%) do (
  if /i not "%%f"=="mmh3" if /i not "%%f"=="ltx25" if /i not "%%f"=="qwen21" (
    echo unknown family: %%f
    exit /b 1
  )
  echo ==^> deploy comfyui-%%f-worker (image :%%f^)
  set "FORGE_APP=comfyui-%%f-worker"
  set "FORGE_IMAGE=huchukato/comfyui-modal-serverless:%%f"
  modal deploy modal_app.py
  if errorlevel 1 exit /b 1
)

echo.
echo Paste these in ForgeHub -^> Settings -^> Modal:
for /f "tokens=*" %%u in ('modal profile current') do set "PROFILE=%%u"
for %%f in (%FAMS%) do (
  echo   %%f -^> https://!PROFILE!--comfyui-%%f-worker-api.us-east.modal.run
)
endlocal
