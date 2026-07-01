@echo off
setlocal

echo [1/2] Building project...
call pnpm build
if errorlevel 1 (
    echo Build failed.
    exit /b 1
)

set PORT=33004
echo [2/2] Starting server on port %PORT%...
call pnpm start

endlocal
