[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [string] $App,

    [Parameter()]
    [string] $ProcessName,

    [Parameter(Position = 1, ValueFromRemainingArguments)]
    [string[]] $Arguments
)

$win32Code = @'
using System;
using System.Runtime.InteropServices;

public class Win32 {
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, IntPtr processId);

    [DllImport("user32.dll")]
    public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();

    [DllImport("user32.dll")]
    public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, int dwExtraInfo);

    public const int  SW_RESTORE       = 9;
    public const int  SW_SHOW          = 5;
    public const byte VK_MENU          = 0x12;   // Alt key
    public const uint KEYEVENTF_KEYUP  = 0x0002;
}
'@

if (-not ([System.Management.Automation.PSTypeName]'Win32').Type) {
    Add-Type -TypeDefinition $win32Code
}

function Find-WindowedProcess {
    param([scriptblock] $Filter)
    Get-Process -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } |
        Where-Object -FilterScript $Filter |
        Select-Object -First 1
}

function Invoke-BringToFront {
    param([System.Diagnostics.Process] $Process)
    $hwnd = $Process.MainWindowHandle

    # Restore if minimized
    if ([Win32]::IsIconic($hwnd)) {
        [Win32]::ShowWindow($hwnd, [Win32]::SW_RESTORE) | Out-Null
    } else {
        [Win32]::ShowWindow($hwnd, [Win32]::SW_SHOW) | Out-Null
    }

    # --- Bypass SetForegroundWindow restriction ---
    # Windows blocks focus steal from background processes and flashes the
    # taskbar instead. Two complementary workarounds are combined here:
    #
    # 1. Dummy Alt keypress: tricks Windows into thinking the calling process
    #    is the foreground app (the last key-event sender is trusted).
    # 2. AttachThreadInput: temporarily bonds our thread to the foreground
    #    window's thread so SetForegroundWindow is accepted.

    $fgHwnd   = [Win32]::GetForegroundWindow()
    $fgThread = [Win32]::GetWindowThreadProcessId($fgHwnd, [IntPtr]::Zero)
    $myThread = [Win32]::GetCurrentThreadId()

    # 1. Dummy Alt down + up
    [Win32]::keybd_event([Win32]::VK_MENU, 0, 0, 0)                        | Out-Null
    [Win32]::keybd_event([Win32]::VK_MENU, 0, [Win32]::KEYEVENTF_KEYUP, 0) | Out-Null

    # 2. AttachThreadInput
    $attached = $false
    if ($fgThread -ne 0 -and $fgThread -ne $myThread) {
        [Win32]::AttachThreadInput($myThread, $fgThread, $true) | Out-Null
        $attached = $true
    }

    [Win32]::SetForegroundWindow($hwnd) | Out-Null

    if ($attached) {
        [Win32]::AttachThreadInput($myThread, $fgThread, $false) | Out-Null
    }
}

$exeName = [System.IO.Path]::GetFileNameWithoutExtension($App)
$searchName = if ($PSBoundParameters.ContainsKey('ProcessName')) { $ProcessName } else { $exeName }
$existing = Find-WindowedProcess { $_.Name -eq $searchName }

if ($existing) {
    Write-Verbose "Found [$($existing.Name)] (PID=$($existing.Id))."
    Write-Verbose "Foregrounding [$($existing.MainWindowTitle)]."

    Invoke-BringToFront -Process $existing
} else {
    Write-Verbose "'$App' is not running. Starting it now."

    $startParams = @{
        FilePath    = $App
        WindowStyle = 'Normal'
    }
    if ($Arguments) {
        $startParams['ArgumentList'] = $Arguments
    }

    Start-Process @startParams
}
