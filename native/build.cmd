@echo off
setlocal
set "VCVARS="
for %%p in (
  "%ProgramFiles(x86)%\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
  "%ProgramFiles%\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
  "%ProgramFiles(x86)%\Microsoft Visual Studio\17\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
  "%ProgramFiles%\Microsoft Visual Studio\17\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
) do if not defined VCVARS if exist %%p set "VCVARS=%%~p"
if not defined VCVARS (
  echo vcvars64.bat not found. Install the Visual Studio Build Tools with the C++ workload.
  exit /b 1
)
call "%VCVARS%" >nul || exit /b 1
pushd "%~dp0"
cl /nologo /std:c++17 /EHsc /O2 /fp:fast /MD /LD quota-glass.cpp /Fo:quota-glass.obj /link /OUT:quota-glass.dll /IMPLIB:quota-glass.lib
set "code=%errorlevel%"
del /q quota-glass.obj quota-glass.lib quota-glass.exp 2>nul
popd
exit /b %code%
