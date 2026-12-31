/*
 * file_win.c - files, web addresses and messages on Windows, for the lean-gtk viewer (trusted, hand-written, unverified;
 * tasks 30.17b and 30.17c, ledger Decision D30).
 *
 * What Lean's IO does not do there as a viewer needs it. Bound, with the words for the user, in
 * SRC/LEAN/CODE/LeanPdf/Shell/Run/FilesWin.lean.
 *
 *   - leanpdf_win_real_path: the full name of what is at a path, links followed. Lean's own (`lean_io_realpath`) opens the
 *     file for reading, which fails while another program writes it, and then gives back the name it was given. This opens
 *     it for its attributes only, which no other program can prevent, and says so when it fails.
 *   - leanpdf_win_writable: whether this process may write a file, or make files in a folder: opens it for that, with every
 *     kind of sharing, and closes it. Nothing is written. It first switches off this process's rights to back up and
 *     restore files, which would make every folder look writable.
 *   - leanpdf_win_replace: MoveFileExW over an existing file, tried again for half a second, because a virus scanner or
 *     an indexer may hold a new file for a moment. Not ReplaceFileW: after some of its errors (1176, 1177) the target
 *     has lost its name.
 *   - leanpdf_win_copy_rights: the access list of the first file for the second one, as it is, with its marks for inherited
 *     entries, and the attributes hidden and system. Owner, other streams and encryption are not copied.
 *   - leanpdf_win_shell_open: ShellExecuteExW with an address and nothing else: no command line, no shell, no question of
 *     Windows itself. The caller has checked the address (`Run/Opener.lean`, `openWith`).
 *   - leanpdf_win_x64_on_arm64: whether this process is x64 code that Windows emulates on an ARM64 machine, as
 *     `leanpdf_tk_x64_on_arm64` in tk_shim.c.
 *   - leanpdf_win_silent, leanpdf_win_say: whether the program was started without an output, and a message for the user then:
 *     into the console of the program that started it, or else in a box with the button OK, which it waits for.
 *
 *   - __imp_CreateProcessA: what Lean's runtime calls to start the worker (`src/runtime/process.cpp`, creation flags 0). The
 *     viewer has no console, so Windows would open one, in a window, for the worker, which is a console program. This passes
 *     the call on with CREATE_NO_WINDOW when this process has no console, and unchanged otherwise.
 *
 * A path that contains a NUL character is an error; it is never cut there. No network, no contents of a file.
 *
 * It needs the Windows headers (-DLEANPDF_WIN_SDK, `fileWin` in lakefile.lean); without them, and on other systems, every
 * function is an error.
 *
 * Lean calling conventions (Lean 4.36): the IO world token is erased, the result is an IO result object, `@&` arguments
 * are borrowed.
 */
#include "leanpdf_assert.h"
#include <lean/lean.h>

static lean_obj_res failure(const char *what) {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(what)));
}

#if defined(_WIN32) && defined(LEANPDF_WIN_SDK)

#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <objbase.h>
#include <shellapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SHARE_ALL (FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE)

/* The text in UTF-16, to be freed; NULL if it has a NUL character, is not UTF-8, or there is no memory. */
static WCHAR *wide(b_lean_obj_arg s) {
    const char *t = lean_string_cstr(s);
    size_t bytes = lean_string_size(s); /* with the final zero */
    if (strlen(t) + 1 != bytes || bytes > INT_MAX) return NULL;
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, t, (int)bytes, NULL, 0);
    WCHAR *w = n > 0 ? malloc((size_t)n * sizeof *w) : NULL;
    if (w && MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, t, (int)bytes, w, n) != n) {
        free(w);
        return NULL;
    }
    return w;
}
static const char bad_name[] = "a file name that Windows cannot have";

static lean_obj_res code(DWORD e) { return lean_io_result_mk_ok(lean_box_uint32(e)); }

/* Except UInt32 String: the number of an error, or a value. */
static lean_obj_res except(unsigned tag, lean_obj_res value) {
    lean_object *r = lean_alloc_ctor(tag, 1, 0);
    lean_ctor_set(r, 0, value);
    return lean_io_result_mk_ok(r);
}

/* realPath : (path : @& String) -> IO (Except UInt32 String)
 * The name as Windows gives it, beginning with \\?\. From 65536 on the error is one of asking for the name: the file is
 * there. */
LEAN_EXPORT lean_obj_res leanpdf_win_real_path(b_lean_obj_arg path) {
    WCHAR *p = wide(path);
    if (!p) return failure(bad_name);
    HANDLE h = CreateFileW(p, FILE_READ_ATTRIBUTES, SHARE_ALL, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    DWORD e = h == INVALID_HANDLE_VALUE ? GetLastError() : 0;
    free(p);
    if (h == INVALID_HANDLE_VALUE) return except(0, lean_box_uint32(e ? e : ERROR_GEN_FAILURE));
    enum { MOST = 32768 };
    WCHAR *name = malloc(MOST * sizeof *name);
    char *text = NULL;
    e = ERROR_NOT_ENOUGH_MEMORY;
    if (name) {
        DWORD n = GetFinalPathNameByHandleW(h, name, MOST, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
        e = n == 0 ? GetLastError() : n >= MOST ? ERROR_FILENAME_EXCED_RANGE : 0;
        if (!e) {
            /* A name with half of a surrogate pair has no text: an error, not a similar name. */
            int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, name, (int)n + 1, NULL, 0, NULL, NULL);
            text = size > 0 ? malloc((size_t)size) : NULL;
            if (!text || WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, name, (int)n + 1, text, size, NULL, NULL) != size)
                e = ERROR_NO_UNICODE_TRANSLATION;
        }
    }
    CloseHandle(h);
    free(name);
    lean_obj_res r = e ? except(0, lean_box_uint32(65536 + (e & 0xffff))) : except(1, lean_mk_string(text));
    free(text);
    return r;
}

/* The rights to back up and to restore every file are switched off in this process: a folder can only be opened with
 * FILE_FLAG_BACKUP_SEMANTICS, and with these rights that ignores its access list, while a new file in it is refused. An
 * administrator's program has them on when its parent had (MSYS2 switches them on). The viewer needs neither. */
static void no_backup_rights(void) {
    HANDLE token;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES, &token)) return;
    const WCHAR *names[] = {L"SeBackupPrivilege", L"SeRestorePrivilege"};
    for (int i = 0; i < 2; ++i) {
        TOKEN_PRIVILEGES off = {0}; /* one of them, with no attribute: off */
        off.PrivilegeCount = 1;
        /* Without the right there is nothing to switch off, and that is no error for us. */
        if (LookupPrivilegeValueW(NULL, names[i], &off.Privileges[0].Luid))
            AdjustTokenPrivileges(token, FALSE, &off, 0, NULL, NULL);
    }
    CloseHandle(token);
}

/* writable : (path : @& String) -> IO Bool */
LEAN_EXPORT lean_obj_res leanpdf_win_writable(b_lean_obj_arg path) {
    WCHAR *p = wide(path);
    if (!p) return failure(bad_name);
    DWORD a = GetFileAttributesW(p), e = 0;
    int yes = 0;
    if (a != INVALID_FILE_ATTRIBUTES) {
        no_backup_rights();
        int folder = (a & FILE_ATTRIBUTE_DIRECTORY) != 0;
        HANDLE h = CreateFileW(p, folder ? FILE_ADD_FILE : FILE_WRITE_DATA, SHARE_ALL, NULL, OPEN_EXISTING,
                               folder ? FILE_FLAG_BACKUP_SEMANTICS : 0, NULL);
        yes = h != INVALID_HANDLE_VALUE;
        if (yes) CloseHandle(h);
        else e = GetLastError();
        /* Another program uses it now. That is no question of rights, which Windows has looked at before; the write
           says what is wrong if it still does then. */
        if (e == ERROR_SHARING_VIOLATION || e == ERROR_LOCK_VIOLATION) yes = 1;
    }
    free(p);
    return lean_io_result_mk_ok(lean_box(yes));
}

/* replace : (tmp target : @& String) -> IO UInt32: 0, or the number of the error; then both files are as they were. */
LEAN_EXPORT lean_obj_res leanpdf_win_replace(b_lean_obj_arg tmp, b_lean_obj_arg target) {
    WCHAR *from = wide(tmp), *to = wide(target);
    if (!from || !to) {
        free(from);
        free(to);
        return failure(bad_name);
    }
    DWORD e = 0;
    for (int tries = 0; tries < 10; ++tries) {
        if (tries) Sleep(50);
        e = MoveFileExW(from, to, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) ? 0 : GetLastError();
        if (e != ERROR_ACCESS_DENIED && e != ERROR_SHARING_VIOLATION) break;
    }
    free(from);
    free(to);
    return code(e);
}

/* The access list of a file, to be freed; NULL and the error if it cannot be read. */
static PSECURITY_DESCRIPTOR access_list(const WCHAR *p, DWORD *size, DWORD *e) {
    *size = 0;
    GetFileSecurityW(p, DACL_SECURITY_INFORMATION, NULL, 0, size);
    PSECURITY_DESCRIPTOR d = *size ? malloc(*size) : NULL;
    if (d && GetFileSecurityW(p, DACL_SECURITY_INFORMATION, d, *size, size)) return d;
    *e = GetLastError();
    if (!*e) *e = ERROR_GEN_FAILURE;
    free(d);
    return NULL;
}

/* Whether the volume of a file keeps access lists; yes if it does not say. FAT does not. */
static int keeps_lists(const WCHAR *p) {
    HANDLE h = CreateFileW(p, FILE_READ_ATTRIBUTES, SHARE_ALL, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h == INVALID_HANDLE_VALUE) return 1;
    DWORD flags = 0;
    BOOL known = GetVolumeInformationByHandleW(h, NULL, 0, NULL, NULL, &flags, NULL, 0);
    CloseHandle(h);
    return !known || (flags & FILE_PERSISTENT_ACLS) != 0;
}

/* copyRights : (target tmp : @& String) -> IO UInt32: 0, or the number of the error. */
LEAN_EXPORT lean_obj_res leanpdf_win_copy_rights(b_lean_obj_arg target, b_lean_obj_arg tmp) {
    WCHAR *from = wide(target), *to = wide(tmp);
    if (!from || !to) {
        free(from);
        free(to);
        return failure(bad_name);
    }
    DWORD e = 0;
    if (keeps_lists(from)) {
        DWORD n = 0, m = 0;
        PSECURITY_DESCRIPTOR theirs = access_list(from, &n, &e);
        PSECURITY_DESCRIPTOR ours = theirs ? access_list(to, &m, &e) : NULL;
        /* Mostly both have what the folder gives, and there is nothing to do. */
        if (theirs && ours && (n != m || memcmp(theirs, ours, n) != 0)) {
            SECURITY_DESCRIPTOR_CONTROL control = 0;
            DWORD revision = 0;
            /* Without this request Windows would forget which entries come from a folder. */
            if (GetSecurityDescriptorControl(theirs, &control, &revision) && (control & SE_DACL_AUTO_INHERITED))
                SetSecurityDescriptorControl(theirs, SE_DACL_AUTO_INHERIT_REQ, SE_DACL_AUTO_INHERIT_REQ);
            if (!SetFileSecurityW(to, DACL_SECURITY_INFORMATION, theirs)) e = GetLastError();
        }
        free(theirs);
        free(ours);
    }
    if (!e) {
        DWORD a = GetFileAttributesW(from);
        if (a != INVALID_FILE_ATTRIBUTES && (a & (FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM)) &&
            !SetFileAttributesW(to, FILE_ATTRIBUTE_ARCHIVE | (a & (FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM))))
            e = GetLastError();
    }
    free(from);
    free(to);
    return code(e);
}

/* shellOpen : (address : @& String) -> IO UInt32: above 32 it was opened, as ShellExecuteW says it. */
LEAN_EXPORT lean_obj_res leanpdf_win_shell_open(b_lean_obj_arg address) {
    WCHAR *w = wide(address);
    if (!w) return failure("the address could not be converted");
    HRESULT com = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    SHELLEXECUTEINFOW info = {0};
    info.cbSize = sizeof info;
    info.fMask = SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI; /* this thread has no messages and may end right after */
    info.lpVerb = L"open";
    info.lpFile = w;
    info.nShow = SW_SHOWNORMAL;
    BOOL done = ShellExecuteExW(&info);
    DWORD e = done ? 0 : GetLastError();
    INT_PTR r = (INT_PTR)info.hInstApp;
    if (SUCCEEDED(com)) CoUninitialize();
    free(w);
    /* Above 32 is success; an error has a small number of its own or, failing that, that of Windows. */
    return code(done ? 33 : r > 0 && r <= 32 ? (DWORD)r : e == ERROR_NO_ASSOCIATION ? SE_ERR_NOASSOC : 0);
}

/* x64OnArm64 : IO Bool; no if Windows does not say. */
LEAN_EXPORT lean_obj_res leanpdf_win_x64_on_arm64(void) {
    USHORT process = 0, machine = 0;
    int yes = 0;
    if (IsWow64Process2(GetCurrentProcess(), &process, &machine) && machine == IMAGE_FILE_MACHINE_ARM64) {
        /* `process` is unknown for x64 code, so the kind of this process needs a call of its own. */
        PROCESS_MACHINE_INFORMATION info = {0};
        if (GetProcessInformation(GetCurrentProcess(), ProcessMachineTypeInfo, &info, sizeof info))
            yes = info.ProcessMachine == IMAGE_FILE_MACHINE_AMD64;
    }
    return lean_io_result_mk_ok(lean_box(yes));
}

/* Which of the two outputs the program was started without. lean-gtk opens NUL in their place before `main`
   (`need_streams` in c/win/lgtk_win.c), in a constructor without a number; one with a number runs earlier. */
static int no_stdout, no_stderr;
__attribute__((constructor(101))) static void look_for_outputs(void) {
    no_stdout = _fileno(stdout) < 0;
    no_stderr = _fileno(stderr) < 0;
}

/* silent : (error : Bool) -> IO Bool */
LEAN_EXPORT lean_obj_res leanpdf_win_silent(uint8_t error) {
    return lean_io_result_mk_ok(lean_box(error ? no_stderr : no_stdout));
}

/* The import table's entry for CreateProcessA, which the linker takes from here and not from kernel32's import library.
   `SRC/NATIVE/windows/gtk/window.py` checks that no console window opens. */
static BOOL WINAPI start_process(LPCSTR program, LPSTR line, LPSECURITY_ATTRIBUTES process, LPSECURITY_ATTRIBUTES thread,
                                 BOOL inherit, DWORD flags, LPVOID env, LPCSTR folder, LPSTARTUPINFOA start,
                                 LPPROCESS_INFORMATION made) {
    typedef BOOL(WINAPI * real)(LPCSTR, LPSTR, LPSECURITY_ATTRIBUTES, LPSECURITY_ATTRIBUTES, BOOL, DWORD, LPVOID, LPCSTR,
                                LPSTARTUPINFOA, LPPROCESS_INFORMATION);
    real create = (real)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "CreateProcessA");
    if (!create) return FALSE;
    if (!GetConsoleWindow() && !(flags & (DETACHED_PROCESS | CREATE_NEW_CONSOLE))) flags |= CREATE_NO_WINDOW;
    return create(program, line, process, thread, inherit, flags, env, folder, start, made);
}
void *__imp_CreateProcessA = (void *)start_process;

/* say : (text : @& String) (error box : Bool) -> IO Unit; without `box` a text that no console takes is dropped. */
LEAN_EXPORT lean_obj_res leanpdf_win_say(b_lean_obj_arg text, uint8_t error, uint8_t box) {
    WCHAR *w = wide(text);
    if (!w) return failure("a message that Windows cannot show");
    int written = 0;
    if (AttachConsole(ATTACH_PARENT_PROCESS)) {
        HANDLE h = CreateFileW(L"CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                               OPEN_EXISTING, 0, NULL);
        if (h != INVALID_HANDLE_VALUE) {
            /* The shell does not wait for a program with a window, so its prompt stands there already. */
            DWORD n = 0;
            written = WriteConsoleW(h, L"\r\n", 2, &n, NULL) && WriteConsoleW(h, w, (DWORD)wcslen(w), &n, NULL);
            CloseHandle(h);
        }
        FreeConsole();
    }
    if (!written && box)
        MessageBoxW(NULL, w, L"LeanPDF", MB_OK | MB_SETFOREGROUND | (error ? MB_ICONWARNING : MB_ICONINFORMATION));
    free(w);
    return lean_io_result_mk_ok(lean_box(0));
}

#else

static const char only_windows[] = "this program was built without the calls of Windows";

LEAN_EXPORT lean_obj_res leanpdf_win_real_path(b_lean_obj_arg path) {
    (void)path;
    return failure(only_windows);
}
LEAN_EXPORT lean_obj_res leanpdf_win_writable(b_lean_obj_arg path) {
    (void)path;
    return failure(only_windows);
}
LEAN_EXPORT lean_obj_res leanpdf_win_replace(b_lean_obj_arg tmp, b_lean_obj_arg target) {
    (void)tmp; (void)target;
    return failure(only_windows);
}
LEAN_EXPORT lean_obj_res leanpdf_win_copy_rights(b_lean_obj_arg target, b_lean_obj_arg tmp) {
    (void)target; (void)tmp;
    return failure(only_windows);
}
LEAN_EXPORT lean_obj_res leanpdf_win_shell_open(b_lean_obj_arg address) {
    (void)address;
    return failure(only_windows);
}
LEAN_EXPORT lean_obj_res leanpdf_win_x64_on_arm64(void) { return lean_io_result_mk_ok(lean_box(0)); }
LEAN_EXPORT lean_obj_res leanpdf_win_silent(uint8_t error) {
    (void)error;
    return lean_io_result_mk_ok(lean_box(0));
}
LEAN_EXPORT lean_obj_res leanpdf_win_say(b_lean_obj_arg text, uint8_t error, uint8_t box) {
    (void)text; (void)error; (void)box;
    return failure(only_windows);
}

#endif
