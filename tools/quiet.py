"""Runs a program on a desktop of its own that is never shown, so its windows cannot take the mouse, the keyboard or the focus.
  python tools/quiet.py [seconds it may take] <program> [arguments...]
Prints what the program prints and ends with its exit code. Windows only.
"""
import ctypes
import msvcrt
import os
import subprocess
import sys
from ctypes import wintypes

DESKTOP = "breach_quiet"
GENERIC_ALL = 0x10000000
CREATE_NO_WINDOW = 0x08000000
CREATE_SUSPENDED = 0x00000004
STARTF_USESTDHANDLES = 0x00000100
WAIT_TIMEOUT = 0x102
KILL_ON_JOB_CLOSE = 0x2000
EXTENDED_LIMITS = 9


class StartupInfo(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("lpReserved", wintypes.LPWSTR), ("lpDesktop", wintypes.LPWSTR), ("lpTitle", wintypes.LPWSTR)] \
        + [(n, wintypes.DWORD) for n in ("dwX", "dwY", "dwXSize", "dwYSize", "dwXCountChars", "dwYCountChars", "dwFillAttribute", "dwFlags")] \
        + [("wShowWindow", wintypes.WORD), ("cbReserved2", wintypes.WORD), ("lpReserved2", ctypes.c_void_p),
           ("hStdInput", wintypes.HANDLE), ("hStdOutput", wintypes.HANDLE), ("hStdError", wintypes.HANDLE)]


class ProcessInfo(ctypes.Structure):
    _fields_ = [("hProcess", wintypes.HANDLE), ("hThread", wintypes.HANDLE), ("dwProcessId", wintypes.DWORD), ("dwThreadId", wintypes.DWORD)]


class BasicLimits(ctypes.Structure):
    _fields_ = [("PerProcessUserTimeLimit", ctypes.c_int64), ("PerJobUserTimeLimit", ctypes.c_int64), ("LimitFlags", wintypes.DWORD),
                ("MinimumWorkingSetSize", ctypes.c_size_t), ("MaximumWorkingSetSize", ctypes.c_size_t), ("ActiveProcessLimit", wintypes.DWORD),
                ("Affinity", ctypes.c_size_t), ("PriorityClass", wintypes.DWORD), ("SchedulingClass", wintypes.DWORD)]


class ExtendedLimits(ctypes.Structure):
    _fields_ = [("Basic", BasicLimits), ("IoInfo", ctypes.c_uint64 * 6), ("ProcessMemoryLimit", ctypes.c_size_t), ("JobMemoryLimit", ctypes.c_size_t),
                ("PeakProcessMemoryUsed", ctypes.c_size_t), ("PeakJobMemoryUsed", ctypes.c_size_t)]


def main() -> int:
    args = sys.argv[1:]
    timeout = 300.0
    if args and args[0].replace(".", "", 1).isdigit():
        timeout = float(args.pop(0))
    if not args:
        print(__doc__)
        return 2
    user = ctypes.WinDLL("user32", use_last_error=True)
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    user.CreateDesktopW.restype = wintypes.HANDLE
    user.CreateDesktopW.argtypes = [wintypes.LPCWSTR, ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p]
    user.CloseDesktop.argtypes = [wintypes.HANDLE]
    kernel.CreateJobObjectW.restype = wintypes.HANDLE
    kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, wintypes.LPCWSTR]
    kernel.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
    kernel.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
    kernel.ResumeThread.argtypes = [wintypes.HANDLE]
    kernel.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    kernel.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
    kernel.TerminateJobObject.argtypes = [wintypes.HANDLE, wintypes.UINT]
    kernel.TerminateProcess.argtypes = [wintypes.HANDLE, wintypes.UINT]

    os.environ["BREACH_QUIET"] = "1" # no Steam, no router: a test must not show up as a game being played
    desktop = user.CreateDesktopW(DESKTOP, None, None, 0, GENERIC_ALL, None)
    if not desktop:
        raise ctypes.WinError(ctypes.get_last_error())
    job = kernel.CreateJobObjectW(None, None) # takes the program's children down with it
    limits = ExtendedLimits()
    limits.Basic.LimitFlags = KILL_ON_JOB_CLOSE
    kernel.SetInformationJobObject(job, EXTENDED_LIMITS, ctypes.byref(limits), ctypes.sizeof(limits))

    sys.stdout.flush()
    with open(os.devnull, "rb") as nothing:
        said = msvcrt.get_osfhandle(sys.stdout.fileno()) # straight through, so a stuck program can be read while it runs
        for handle in (said, msvcrt.get_osfhandle(nothing.fileno())):
            os.set_handle_inheritable(handle, True)
        start = StartupInfo()
        start.cb = ctypes.sizeof(start)
        start.lpDesktop = "winsta0\\" + DESKTOP
        start.dwFlags = STARTF_USESTDHANDLES
        start.hStdInput = msvcrt.get_osfhandle(nothing.fileno())
        start.hStdOutput = start.hStdError = said
        made = ProcessInfo()
        line = ctypes.create_unicode_buffer(subprocess.list2cmdline(args))
        if not kernel.CreateProcessW(None, line, None, None, True, CREATE_NO_WINDOW | CREATE_SUSPENDED, None, None, ctypes.byref(start), ctypes.byref(made)):
            raise ctypes.WinError(ctypes.get_last_error())
        if not kernel.AssignProcessToJobObject(job, made.hProcess):
            kernel.TerminateProcess(made.hProcess, 1)
            raise ctypes.WinError(ctypes.get_last_error())
        kernel.ResumeThread(made.hThread)
        late = kernel.WaitForSingleObject(made.hProcess, int(timeout * 1000)) == WAIT_TIMEOUT
        code = wintypes.DWORD(1)
        if late:
            kernel.TerminateJobObject(job, 124)
            kernel.WaitForSingleObject(made.hProcess, 5000)
        kernel.GetExitCodeProcess(made.hProcess, ctypes.byref(code))
    user.CloseDesktop(desktop)
    if late:
        print("quiet.py: stopped after %g seconds" % timeout, file=sys.stderr)
        return 124
    return code.value


if __name__ == "__main__":
    sys.exit(main())
