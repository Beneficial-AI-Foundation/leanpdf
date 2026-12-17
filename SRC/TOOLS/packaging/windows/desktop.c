/* Build-time helper of the Windows release (build-release.sh); never shipped.
 *
 *   desktop.exe               exit 0 if this session has a visible desktop, 1 if not
 *   desktop.exe "COMMAND"     run COMMAND on a window station and desktop of its own that
 *                             AppContainers may open; exit with its exit status
 *
 * The document worker's second stage runs in an AppContainer and links user32.dll (through the Lean
 * runtime), whose start-up opens the process's window station. On a user's desktop (WinSta0) Windows
 * lets AppContainers do that. A build started by a service or over SSH runs in session 0, whose
 * window station does not, and the worker then ends with 0xC0000142 before its first instruction.
 * This changes where the tests run, not how the worker is confined. */
#define UNICODE
#include <windows.h>
#include <sddl.h>
#include <stdio.h>

static int fail(const char *what) {
  fprintf(stderr, "desktop.exe: %s failed: error %lu\n", what, GetLastError());
  return 125;
}

int wmain(int argc, wchar_t **argv) {
  HWINSTA own = GetProcessWindowStation();
  if (argc == 1) {
    USEROBJECTFLAGS f;
    DWORD n;
    if (!GetUserObjectInformationW(own, UOI_FLAGS, &f, sizeof f, &n)) return fail("GetUserObjectInformation");
    return (f.dwFlags & WSF_VISIBLE) ? 0 : 1;
  }
  if (argc != 2) return fprintf(stderr, "usage: desktop.exe [\"COMMAND\"]\n"), 2;

  /* Full access for everyone and for all AppContainers, low integrity included. */
  SECURITY_ATTRIBUTES sa = {sizeof sa, NULL, TRUE};
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(L"D:(A;;GA;;;WD)(A;;GA;;;AC)S:(ML;;NW;;;LW)",
                                                            SDDL_REVISION_1, &sa.lpSecurityDescriptor, NULL))
    return fail("the security descriptor");
  wchar_t station[64], desktop[80];
  swprintf(station, 64, L"leanpdf-build-%lu", GetCurrentProcessId());
  swprintf(desktop, 80, L"%ls\\default", station);
  HWINSTA ws = CreateWindowStationW(station, 0, MAXIMUM_ALLOWED, &sa);
  if (ws == NULL) return fail("CreateWindowStation");
  if (!SetProcessWindowStation(ws)) return fail("SetProcessWindowStation");
  HDESK desk = CreateDesktopW(L"default", NULL, NULL, 0, GENERIC_ALL, &sa);
  if (desk == NULL) return fail("CreateDesktop");
  SetProcessWindowStation(own);

  STARTUPINFOW si = {sizeof si};
  si.lpDesktop = desktop;
  si.dwFlags = STARTF_USESTDHANDLES;
  si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
  si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
  si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
  PROCESS_INFORMATION pi;
  if (!CreateProcessW(NULL, argv[1], NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) return fail("CreateProcess");
  WaitForSingleObject(pi.hProcess, INFINITE);
  DWORD code = 125;
  GetExitCodeProcess(pi.hProcess, &code);
  return (int)code;
}
