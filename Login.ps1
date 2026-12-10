# Login.ps1 - start NinjaTrader 8 and fill in the saved password.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -STA -File Login.ps1
#   ... -File Login.ps1 -SkipSignatureCheck   (only if your NinjaTrader.exe is not code-signed)
#
# Changes from the original:
#   - Never uses the clipboard, so the password cannot end up in clipboard history or cloud sync.
#   - Only types into NinjaTrader: it checks the window in front belongs to the NinjaTrader
#     process it just started before typing and before submitting, and stops if not.
#   - Only fills a field that reports itself as a password field (no "second text box" guess).
#   - Waits for the actual login form instead of any NinjaTrader window.
#   - Refuses to run if NinjaTrader is already open (so it never types into the main app).
#   - Finds NinjaTrader via NT_Path.txt (now actually supported), the standard folders and
#     the uninstall registry; no longer searches whole drives (C:\, D:\, E:\).
#   - Checks that NinjaTrader.exe carries a valid code signature before starting it.
#   - Fills the email field too, if it is empty.
#   - Clicks the login button through UI Automation when it can, instead of a blind Enter.
#   - Switches to the NinjaTrader window reliably, even if you clicked into another app while
#     it was loading, and no longer un-maximizes it (it only restores a minimized window).

param([switch]$SkipSignatureCheck)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class NTCredReader {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct CREDENTIAL {
        public int Flags;
        public int Type;
        public string TargetName;
        public string Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public int CredentialBlobSize;
        public IntPtr CredentialBlob;
        public int Persist;
        public int AttributeCount;
        public IntPtr Attributes;
        public string TargetAlias;
        public string UserName;
    }

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CredReadW(string target, int type, int flags, out IntPtr credential);

    [DllImport("advapi32.dll")]
    private static extern void CredFree(IntPtr buffer);

    // Returns { user, password } or null if not found.
    public static string[] Read(string target) {
        IntPtr ptr;
        if (!CredReadW(target, 1, 0, out ptr)) { return null; }
        try {
            CREDENTIAL c = (CREDENTIAL)Marshal.PtrToStructure(ptr, typeof(CREDENTIAL));
            string pass = (c.CredentialBlobSize > 0)
                ? Marshal.PtrToStringUni(c.CredentialBlob, c.CredentialBlobSize / 2)
                : "";
            return new string[] { c.UserName, pass };
        } finally {
            CredFree(ptr);
        }
    }
}

public static class NTWin {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr hWnd, out int processId);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
    [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();

    public static int ForegroundProcessId() {
        int pid;
        GetWindowThreadProcessId(GetForegroundWindow(), out pid);
        return pid;
    }

    // Brings a window to the front. Windows blocks SetForegroundWindow when another app
    // has the user's focus, so this uses the two standard workarounds if the plain call fails.
    public static bool Activate(IntPtr hWnd) {
        if (IsIconic(hWnd)) { ShowWindow(hWnd, 9); }   // SW_RESTORE, only if minimized
        if (GetForegroundWindow() == hWnd) { return true; }

        // 1. Share input state with the window that currently has focus, then switch.
        int unused;
        uint fgThread = (uint)GetWindowThreadProcessId(GetForegroundWindow(), out unused);
        uint me = GetCurrentThreadId();
        bool attached = fgThread != 0 && fgThread != me && AttachThreadInput(me, fgThread, true);
        try {
            BringWindowToTop(hWnd);
            SetForegroundWindow(hWnd);
        } finally {
            if (attached) { AttachThreadInput(me, fgThread, false); }
        }
        if (GetForegroundWindow() == hWnd) { return true; }

        // 2. A tap of the Alt key counts as input, which lets this process take the foreground.
        keybd_event(0x12, 0, 0, UIntPtr.Zero);   // Alt down
        keybd_event(0x12, 0, 2, UIntPtr.Zero);   // Alt up
        SetForegroundWindow(hWnd);
        return GetForegroundWindow() == hWnd;
    }
}
"@

$Target = 'NinjaTrader8Login'
$Title  = 'NinjaTrader Auto Login'
$UIA    = [System.Windows.Automation.AutomationElement]

function Fail($msg) {
    [void][System.Windows.Forms.MessageBox]::Show($msg, $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    exit 1
}

function Find-NinjaTrader {
    # 1. Explicit path in NT_Path.txt next to this script.
    $pathFile = Join-Path $PSScriptRoot 'NT_Path.txt'
    if (Test-Path -LiteralPath $pathFile) {
        $p = ([string](Get-Content -LiteralPath $pathFile -TotalCount 1)).Trim().Trim('"')
        if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { return $p }
        Fail "NT_Path.txt points to a file that does not exist:`n$p"
    }
    # 2. Standard install folders.
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $root) { continue }
        $p = Join-Path $root 'NinjaTrader 8\bin\NinjaTrader.exe'
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
    }
    # 3. Install location from the uninstall registry (HKLM is admin-writable only).
    foreach ($reg in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
                       'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        $key = Get-ChildItem $reg -ErrorAction SilentlyContinue |
               Get-ItemProperty -ErrorAction SilentlyContinue |
               Where-Object { $_.DisplayName -match 'NinjaTrader 8' -and $_.InstallLocation } |
               Select-Object -First 1
        if ($key) {
            $p = Join-Path $key.InstallLocation 'bin\NinjaTrader.exe'
            if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
        }
    }
    return $null
}

function Get-NewNinjaTraderPids($since) {
    @(Get-Process -Name NinjaTrader -ErrorAction SilentlyContinue | Where-Object {
        try { $_.StartTime -ge $since } catch { $false }
    } | ForEach-Object { $_.Id })
}

function Test-NTForeground($pids) {
    $pids -contains [NTWin]::ForegroundProcessId()
}

# Switches to the NinjaTrader login window, retrying a few times.
# Returns $true once a NinjaTrader window is in front.
function Switch-ToNinjaTrader($handle, $pids) {
    for ($i = 0; $i -lt 5; $i++) {
        [void][NTWin]::Activate($handle)
        Start-Sleep -Milliseconds 300
        if (Test-NTForeground $pids) { return $true }
    }
    return $false
}

# Finds the login form: a NinjaTrader window (from our launch) that contains a password field.
function Find-LoginForm($since) {
    $edit = New-Object System.Windows.Automation.PropertyCondition(
        $UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)
    foreach ($proc in Get-Process -Name NinjaTrader -ErrorAction SilentlyContinue) {
        try { if ($proc.StartTime -lt $since -or $proc.MainWindowHandle -eq 0) { continue } } catch { continue }
        try {
            $root   = $UIA::FromHandle($proc.MainWindowHandle)
            $fields = @($root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $edit))
        } catch { continue }
        for ($i = 0; $i -lt $fields.Count; $i++) {
            if ($fields[$i].Current.IsPassword) {
                $userField = $null
                if ($i -gt 0) { $userField = $fields[$i - 1] }
                return [pscustomobject]@{
                    Handle = $proc.MainWindowHandle
                    Root = $root
                    PasswordField = $fields[$i]
                    UserField = $userField
                }
            }
        }
    }
    return $null
}

# Escapes characters that SendKeys treats as commands, so the text is typed literally.
function ConvertTo-SendKeysLiteral([string]$text) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $text.ToCharArray()) {
        if ('+^%~(){}[]'.IndexOf($ch) -ge 0) { [void]$sb.Append('{').Append($ch).Append('}') }
        else { [void]$sb.Append($ch) }
    }
    $sb.ToString()
}

function Set-FieldValue($field, [string]$value, $pids, $handle) {
    # Preferred: UI Automation ValuePattern. No keystrokes, no clipboard,
    # and it works even when NinjaTrader is not the active window.
    try {
        $vp = $field.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        $vp.SetValue($value)
        return
    } catch { }

    # Fallback: switch to NinjaTrader, focus the field, and type into it,
    # checking each step so keystrokes can only go to that field.
    if (-not (Switch-ToNinjaTrader $handle $pids)) {
        Fail 'Could not switch to the NinjaTrader window. Nothing was typed.'
    }
    $field.SetFocus()
    Start-Sleep -Milliseconds 200
    $focused = $UIA::FocusedElement
    if (-not $focused -or -not [System.Windows.Automation.Automation]::Compare($focused, $field)) {
        Fail 'Could not focus the NinjaTrader login field. Nothing was typed.'
    }
    if (-not (Test-NTForeground $pids)) {
        Fail 'Another window came to the front. Stopped before typing anything.'
    }
    [System.Windows.Forms.SendKeys]::SendWait('^a{DEL}')
    [System.Windows.Forms.SendKeys]::SendWait((ConvertTo-SendKeysLiteral $value))
}

function Get-FieldText($field) {
    try { return $field.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }
    catch { return $null }
}

# --- Main ----------------------------------------------------------------------

$cred = [NTCredReader]::Read($Target)
if (-not $cred -or -not $cred[1]) { Fail "Credentials not found.`nPlease run Setup.bat first." }
$user = $cred[0]
$pass = $cred[1]
$cred = $null

if (Get-Process -Name NinjaTrader -ErrorAction SilentlyContinue) {
    Fail 'NinjaTrader is already running. Close it first, then run Login.bat again.'
}

$ntExe = Find-NinjaTrader
if (-not $ntExe) {
    Fail ("NinjaTrader 8 not found.`n`nCreate a file called NT_Path.txt next to Login.bat " +
          "containing the full path to NinjaTrader.exe, for example:`n" +
          "D:\Trading\NinjaTrader 8\bin\NinjaTrader.exe")
}

if (-not $SkipSignatureCheck) {
    $sig = Get-AuthenticodeSignature -LiteralPath $ntExe
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'NinjaTrader') {
        Fail ("NinjaTrader.exe does not have a valid NinjaTrader code signature, so it was not started.`n`n" +
              "File: $ntExe`nSignature status: $($sig.Status)`nSigner: $($sig.SignerCertificate.Subject)")
    }
}

$since = (Get-Date).AddSeconds(-2)
Start-Process -FilePath $ntExe

$form = $null
for ($i = 0; $i -lt 120; $i++) {   # up to 60 seconds
    Start-Sleep -Milliseconds 500
    $form = Find-LoginForm $since
    if ($form) { break }
}
if (-not $form) { Fail 'The NinjaTrader login form did not appear within 60 seconds.' }

$pids = Get-NewNinjaTraderPids $since

try {
    # Bring NinjaTrader to the front so you can see the login happen. If Windows refuses,
    # carry on: UI Automation can fill the form in the background, and the keyboard
    # fallbacks below try switching again before they type anything.
    [void](Switch-ToNinjaTrader $form.Handle $pids)

    # Email: only if NinjaTrader has not already filled it in.
    if ($user -and $form.UserField) {
        $current = Get-FieldText $form.UserField
        if ($current -eq '') { Set-FieldValue $form.UserField $user $pids $form.Handle }
    }

    Set-FieldValue $form.PasswordField $pass $pids $form.Handle
    Start-Sleep -Milliseconds 300

    # Submit: prefer invoking the login button directly.
    $btnCond = New-Object System.Windows.Automation.PropertyCondition(
        $UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)
    $button = @($form.Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $btnCond)) |
              Where-Object { $_.Current.Name -match '^\s*(log\s*in|sign\s*in)\s*$' } |
              Select-Object -First 1
    $submitted = $false
    if ($button) {
        try {
            $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
            $submitted = $true
        } catch { }
    }
    if (-not $submitted) {
        if (-not (Switch-ToNinjaTrader $form.Handle $pids)) {
            Fail 'Could not switch to the NinjaTrader window. Password was filled in but not submitted.'
        }
        [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
    }
} finally {
    $pass = $null
    $user = $null
}
