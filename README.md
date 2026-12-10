# NinjaTrader 8 Auto Login

Starts NinjaTrader 8 and fills in your login for you, using the password saved in Windows Credential Manager.

This is a fork of [Ilasorf/Ninjatrader-Autologin](https://github.com/Ilasorf/Ninjatrader-Autologin). The original idea and design are theirs. This version ships the scripts as plain, readable PowerShell instead of base64, and fixes several safety issues (see [Changes from the original](#changes-from-the-original)).

---

## Files

| File | What it is |
|---|---|
| `Setup.bat` | Double-click this once. It runs `Setup.ps1`. |
| `Setup.ps1` | Saves your credentials, installs the scripts and creates the shortcuts. |
| `Login.bat` | Runs `Login.ps1`. You normally use the shortcut instead. |
| `Login.ps1` | Starts NinjaTrader and logs in. |

Keep all four files in the same folder. The `.bat` files are one-line launchers: Windows opens `.ps1` files in Notepad when you double-click them, so the `.bat` files are what make double-clicking work.

**Read the scripts before you run them.** They are short and commented, and anything that handles your password should be checked.

---

## Install

1. Download the four files (or the zip from [Releases](../../releases) and extract it).
2. If you downloaded a zip: before extracting, right-click it, choose **Properties**, tick **Unblock** if shown, and click **OK**.
3. Double-click **`Setup.bat`**, enter your NinjaTrader email and password, and click **Save**.

Setup then:

- saves your email and password in **Windows Credential Manager** (for your Windows user, on this PC only);
- moves the four scripts to **`Documents\NT-Autologin`** (if a move fails, it copies the file and deletes the original);
- creates a **NinjaTrader Auto Login** shortcut on the **Desktop** and in the **Start Menu**.

You can delete the folder you extracted afterwards.

## Daily use

Start NinjaTrader with the **NinjaTrader Auto Login** shortcut, **instead of** the normal NinjaTrader icon. It starts NinjaTrader, waits for the login window and logs you in.

- Don't type in other windows for the few seconds the login takes.
- If NinjaTrader is already running, the script stops with a message instead of typing into it.

### Parallels on a Mac

Parallels shows Windows Start Menu items as Mac apps. With **Share Windows applications with Mac** turned on (VM settings, **Options > Applications**), **NinjaTrader Auto Login** appears in Launchpad and in Finder under **Applications (Parallels)**. Drag it to your Dock. Restart the VM once if it doesn't show up.

If Parallels has linked your Windows Documents folder to the Mac, Setup installs to the local `C:\Users\<you>\Documents\NT-Autologin` instead, so the shortcut keeps working if folder sharing is turned off.

## Change password or uninstall

- **New password:** double-click `Setup.bat` in `Documents\NT-Autologin` again.
- **Uninstall:** run `Setup.bat -Remove` from a command prompt in that folder. It deletes the saved credentials and both shortcuts. Then delete the `Documents\NT-Autologin` folder.

## NinjaTrader in a non-standard folder

The script looks in `Program Files\NinjaTrader 8` and in the Windows uninstall registry. If it can't find NinjaTrader, create a text file called `NT_Path.txt` in `Documents\NT-Autologin` containing the full path to `NinjaTrader.exe` on one line, for example:

```
D:\Trading\NinjaTrader 8\bin\NinjaTrader.exe
```

## If the signature check fails

Before starting NinjaTrader, `Login.ps1` checks that `NinjaTrader.exe` has a valid code signature from NinjaTrader. If you get a signature error and you're sure the file is genuine, you can skip the check by adding `-SkipSignatureCheck` to the end of the shortcut's **Target** (right-click the shortcut, **Properties**).

---

## How it works

**`Setup.ps1`** shows a small form and saves the credentials with the Windows `CredWrite` API (target name `NinjaTrader8Login`, stored for this machine only). The password is never passed on a command line.

**`Login.ps1`**:

1. reads the credentials from Credential Manager;
2. finds `NinjaTrader.exe` and checks its code signature;
3. starts NinjaTrader and waits (up to 60 seconds) for a window containing a **password field**;
4. brings that window to the front;
5. fills in the email (only if empty) and the password using **UI Automation**, then clicks **Log In**.

If UI Automation can't fill a field or find the button, it falls back to the keyboard. Before typing it switches to NinjaTrader and checks that NinjaTrader is in front and the password field has focus; if not, it stops without typing anything.

### Security notes

- Nothing is sent over the network. The scripts make no web requests and don't write anything except the installed files and shortcuts.
- The clipboard is never used.
- Credential Manager protects the password from other Windows users, but **any program running as your Windows user can read it**. That is true of any saved password on Windows. Don't use this on a shared account.

---

## Changes from the original

- Plain, readable PowerShell instead of base64-encoded commands.
- No clipboard: the original could leave the password in Windows clipboard history (Win+V) or cloud clipboard sync.
- Setup no longer runs `cmdkey /pass:<password>`, which exposed the password on a process command line and broke passwords containing quotes.
- Credentials are stored for this machine only, instead of roaming with the Windows profile.
- Only types into NinjaTrader: checks the foreground window and focused field before typing or pressing Enter, and stops otherwise.
- Only fills a field that reports itself as a password field (the original guessed "the second text box").
- Waits for the login form itself, and refuses to run if NinjaTrader is already open.
- No longer searches whole drives (`C:\`, `D:\`, `E:\`) for any `NinjaTrader.exe`; checks the code signature before starting it.
- `NT_Path.txt` is actually supported (the original README mentioned it but the script never read it).
- Fills the email if empty, and clicks **Log In** through UI Automation instead of a blind Enter.
- Reliably brings NinjaTrader to the front, and no longer un-maximizes the window.
- Setup installs the scripts to `Documents\NT-Autologin` and creates Desktop and Start Menu shortcuts; `-Remove` uninstalls.

## Requirements and testing

- Windows 10 or 11 with Windows PowerShell 5.1 (built in)
- NinjaTrader 8

Tested on Windows running in Parallels Desktop on macOS, with NinjaTrader 8 in the standard install folder. Other setups may need `NT_Path.txt`. If something doesn't work, please open an issue with the error message.

## Credits and license

Based on [Ilasorf/Ninjatrader-Autologin](https://github.com/Ilasorf/Ninjatrader-Autologin) by Ilasorf. The original repository has no license yet; a license has been requested from the author. Until then, no license is granted for this fork beyond what GitHub's terms allow for forks.
