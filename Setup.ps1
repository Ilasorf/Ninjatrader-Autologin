# Setup.ps1 - save NinjaTrader login credentials to Windows Credential Manager,
# install the scripts to Documents\NT-Autologin and create the shortcuts.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File Setup.ps1          (save / update + install)
#   powershell -NoProfile -ExecutionPolicy Bypass -File Setup.ps1 -Remove  (delete credentials and shortcuts)
#
# Install step (runs after the credentials are saved):
#   - Moves Setup.bat, Setup.ps1, Login.bat and Login.ps1 from this folder to
#     <Documents>\NT-Autologin. If Parallels has redirected Documents to the Mac
#     (\\Mac\Home\Documents or a network drive), the local C:\Users\<you>\Documents is used.
#   - Creates "NinjaTrader Auto Login" on the Desktop and in the Start Menu, pointing at the
#     installed Login.ps1. Parallels shows Start Menu items on the Mac as apps.
#     If a move fails, the file is copied and then the original is deleted.
#   - Running Setup again from the installed folder just updates the credentials and shortcuts.
#
# Changes from the original:
#   - Writes the credential with the CredWrite API instead of "cmdkey /pass:...",
#     so the password never appears on a process command line (and quotes in it work).
#   - Persists to this machine only (CRED_PERSIST_LOCAL_MACHINE), not roaming profiles.
#   - Adds -Remove to delete the saved credential.
#   - Clears the password text box once it has been used.

param([switch]$Remove)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class NTCredWriter {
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

    private const int CRED_TYPE_GENERIC = 1;
    private const int CRED_PERSIST_LOCAL_MACHINE = 2;

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CredWriteW(ref CREDENTIAL credential, int flags);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CredDeleteW(string target, int type, int flags);

    public static void Save(string target, string user, string password) {
        IntPtr blob = Marshal.StringToCoTaskMemUni(password);
        try {
            CREDENTIAL c = new CREDENTIAL();
            c.Type = CRED_TYPE_GENERIC;
            c.TargetName = target;
            c.UserName = user;
            c.CredentialBlob = blob;
            c.CredentialBlobSize = password.Length * 2;
            c.Persist = CRED_PERSIST_LOCAL_MACHINE;
            if (!CredWriteW(ref c, 0)) {
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            }
        } finally {
            // Overwrite the unmanaged copy before freeing it.
            for (int i = 0; i < password.Length * 2; i++) { Marshal.WriteByte(blob, i, 0); }
            Marshal.FreeCoTaskMem(blob);
        }
    }

    public static bool Delete(string target) {
        return CredDeleteW(target, CRED_TYPE_GENERIC, 0);
    }
}
"@

$Target = 'NinjaTrader8Login'
$Title  = 'NinjaTrader Auto Login'

function Show-Message($text, $icon) {
    [void][System.Windows.Forms.MessageBox]::Show($text, $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK, $icon)
}

$ShortcutName = 'NinjaTrader Auto Login.lnk'
$ScriptFiles  = @('Setup.bat', 'Setup.ps1', 'Login.bat', 'Login.ps1')

function Get-ShortcutPaths {
    @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs')) |
        Where-Object { $_ } | ForEach-Object { Join-Path $_ $ShortcutName }
}

# <Documents>\NT-Autologin on a local disk.
function Get-InstallFolder {
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $isLocal = $false
    if ($docs -and -not $docs.StartsWith('\\')) {
        try { $isLocal = ((New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($docs))).DriveType -eq 'Fixed') } catch { }
    }
    if (-not $isLocal) { $docs = Join-Path $env:USERPROFILE 'Documents' }
    Join-Path $docs 'NT-Autologin'
}

function Install-NTAutoLogin {
    $dest = Get-InstallFolder
    New-Item -ItemType Directory -Path $dest -Force | Out-Null

    $here = (Resolve-Path -LiteralPath $PSScriptRoot).ProviderPath.TrimEnd('\')
    $there = (Resolve-Path -LiteralPath $dest).ProviderPath.TrimEnd('\')
    if ($here -ne $there) {
        foreach ($f in $ScriptFiles) {
            $p = Join-Path $here $f
            if (-not (Test-Path -LiteralPath $p)) { continue }
            try {
                Move-Item -LiteralPath $p -Destination $there -Force
            } catch {
                # Move failed: copy, then delete the original.
                Copy-Item -LiteralPath $p -Destination $there -Force
                try { Remove-Item -LiteralPath $p -Force } catch { $script:CopiedInstead += $f }
            }
        }
    }
    $loginPs1 = Join-Path $there 'Login.ps1'
    if (-not (Test-Path -LiteralPath $loginPs1)) {
        throw "Login.ps1 was not found next to Setup.ps1, so nothing was installed. Keep all four files together."
    }
    Get-ChildItem -LiteralPath $there -File | Unblock-File

    $icon = $null
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $root) { continue }
        $p = Join-Path $root 'NinjaTrader 8\bin\NinjaTrader.exe'
        if (Test-Path -LiteralPath $p) { $icon = "$p,0"; break }
    }

    $ws = New-Object -ComObject WScript.Shell
    foreach ($lnkPath in Get-ShortcutPaths) {
        $lnk = $ws.CreateShortcut($lnkPath)
        $lnk.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$loginPs1`""
        $lnk.WorkingDirectory = $there
        $lnk.Description = 'Start NinjaTrader 8 and log in'
        if ($icon) { $lnk.IconLocation = $icon }
        $lnk.Save()
    }
    return $there
}

if ($Remove) {
    $msg = if ([NTCredWriter]::Delete($Target)) { 'Saved credentials were deleted.' } else { 'No saved credentials were found.' }
    foreach ($lnkPath in Get-ShortcutPaths) {
        if (Test-Path -LiteralPath $lnkPath) { Remove-Item -LiteralPath $lnkPath -Force }
    }
    Show-Message "$msg`nShortcuts were removed. The script files were left in:`n$(Get-InstallFolder)" ([System.Windows.Forms.MessageBoxIcon]::Information)
    exit 0
}

# --- Form --------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = "$Title - Setup"
$form.Size = New-Object System.Drawing.Size(420, 230)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.Topmost = $true

$lbl = New-Object System.Windows.Forms.Label
$lbl.Text = 'Credentials are saved in Windows Credential Manager for this user on this PC.'
$lbl.Location = New-Object System.Drawing.Point(20, 15)
$lbl.Size = New-Object System.Drawing.Size(370, 30)
$form.Controls.Add($lbl)

$lblEmail = New-Object System.Windows.Forms.Label
$lblEmail.Text = 'Email:'
$lblEmail.Location = New-Object System.Drawing.Point(20, 62)
$lblEmail.Size = New-Object System.Drawing.Size(60, 20)
$form.Controls.Add($lblEmail)

$txtEmail = New-Object System.Windows.Forms.TextBox
$txtEmail.Location = New-Object System.Drawing.Point(90, 59)
$txtEmail.Size = New-Object System.Drawing.Size(300, 20)
$form.Controls.Add($txtEmail)

$lblPass = New-Object System.Windows.Forms.Label
$lblPass.Text = 'Password:'
$lblPass.Location = New-Object System.Drawing.Point(20, 100)
$lblPass.Size = New-Object System.Drawing.Size(65, 20)
$form.Controls.Add($lblPass)

$txtPass = New-Object System.Windows.Forms.TextBox
$txtPass.Location = New-Object System.Drawing.Point(90, 97)
$txtPass.Size = New-Object System.Drawing.Size(300, 20)
$txtPass.UseSystemPasswordChar = $true
$form.Controls.Add($txtPass)

$btnSave = New-Object System.Windows.Forms.Button
$btnSave.Text = 'Save'
$btnSave.Location = New-Object System.Drawing.Point(90, 145)
$btnSave.Size = New-Object System.Drawing.Size(100, 30)
$btnSave.DialogResult = [System.Windows.Forms.DialogResult]::OK
$form.AcceptButton = $btnSave
$form.Controls.Add($btnSave)

$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = 'Cancel'
$btnCancel.Location = New-Object System.Drawing.Point(210, 145)
$btnCancel.Size = New-Object System.Drawing.Size(100, 30)
$btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$form.CancelButton = $btnCancel
$form.Controls.Add($btnCancel)

$result = $form.ShowDialog()
if ($result -ne [System.Windows.Forms.DialogResult]::OK) { exit 0 }

$email = $txtEmail.Text.Trim()
$pass  = $txtPass.Text
$txtPass.Text = ''
$form.Dispose()

if ($email -eq '' -or $pass -eq '') {
    Show-Message 'Email and password cannot be empty.' ([System.Windows.Forms.MessageBoxIcon]::Warning)
    exit 1
}

try {
    [NTCredWriter]::Save($Target, $email, $pass)
} catch {
    Show-Message "Could not save credentials:`n$($_.Exception.Message)" ([System.Windows.Forms.MessageBoxIcon]::Error)
    exit 1
} finally {
    $pass = $null
}

try {
    $script:CopiedInstead = @()
    $installed = Install-NTAutoLogin
} catch {
    Show-Message ("Credentials were saved, but installing the scripts failed:`n$($_.Exception.Message)`n`n" +
                  "Check the script files are in this folder or in Documents\NT-Autologin, then run Setup again.") ([System.Windows.Forms.MessageBoxIcon]::Warning)
    exit 1
}

$note = ''
if ($script:CopiedInstead.Count -gt 0) {
    $note = "Copied but could not delete the original of: $($script:CopiedInstead -join ', '). You can delete those from:`n$PSScriptRoot`n`n"
}
Show-Message ("Credentials saved.`n`nScripts moved to:`n$installed`n`n$note" +
              "Start NinjaTrader with the 'NinjaTrader Auto Login' shortcut on the Desktop or in the " +
              "Start Menu (on the Mac: Launchpad / Applications (Parallels)).") ([System.Windows.Forms.MessageBoxIcon]::Information)
