# Antigravity Switcher

A small macOS menu bar app (plus a CLI) for people who use **Google Antigravity** with more than one Google account:

- **Switch accounts in one click.** No signing out and back in, and the login you leave stays valid.
- **See how much quota each account has left**, per model family (Gemini and Claude), with a countdown to the next reset. The menu bar shows the signed-in account's numbers.
- Conversations live in `~/.gemini/antigravity/` for every account, so they carry over after a switch.

> Unofficial community tool, not affiliated with or supported by Google. It relies on how Antigravity stores its login today, which is undocumented and may change with any update.

## Install

Requires macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`), which provide `python3`.

### Download the app

1. Download `Antigravity-Switcher-<version>.zip` from the [latest release](https://github.com/alisabry22/antigravity-switcher/releases/latest), unzip it, and move **Antigravity Switcher.app** to `/Applications`.
2. The app isn't notarized by Apple. The first time you open it, macOS will block it: go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Antigravity Switcher.app"
   ```
3. Look for the atom icon in the menu bar. Turn on **Start at Login** from its menu.

### Build from source

```bash
git clone https://github.com/alisabry22/antigravity-switcher && cd antigravity-switcher
./install.sh
```

This builds a universal app into `~/Applications`, starts it at login and links the CLI to `~/.local/bin`. `./build-app.sh` only builds `build/Antigravity Switcher.app` and a release zip.

## Using it

| Menu item | What it does |
|---|---|
| Menu bar gauge | The icon has two mini bars showing the signed-in account's quota left (top: Gemini, bottom: Claude). They're green when plenty is left, orange when it's getting low and red when it's nearly out. |
| Account list | Click an account to switch. Antigravity quits and reopens signed in to it. |
| Quota bars | Quota left per model family and when it resets. Other accounts show their last-known numbers, and a quota whose reset time has passed shows as full. |
| Refresh Quotas | Read fresh numbers now. They also refresh every 2 minutes. |
| Add Another Account… | Saves the current login, then reopens Antigravity signed out so you can sign in with another account. |
| Rename… | Give the signed-in account a friendly name. |

```bash
antigravity-switcher accounts [--refresh]   # accounts and quota left (* = signed in)
antigravity-switcher use <email|name>       # switch (restarts Antigravity)
antigravity-switcher add-account            # sign out locally to add another account
antigravity-switcher rename <acct> <name>
antigravity-switcher forget <acct>          # delete a saved login
```

## How it works

- **Login.** Antigravity's backend (`~/.gemini/bin/agy`) keeps the Google login in the macOS Keychain as service `gemini`, account `antigravity`.
- **Switching.** A switch does five things:
  1. Quits Antigravity and Antigravity IDE.
  2. Copies the current login into this tool's own Keychain item (service `antigravity-switcher`, one per email).
  3. Stops the `agy` backend, which holds the token in memory.
  4. Writes the target account's login into the `gemini` item.
  5. Reopens whichever apps were open.
- **Quotas.** These come from the running backend's local status endpoint (the port and CSRF token listed in `~/.gemini/antigravity/daemon/hub_*.json`), so they're only fresh for the signed-in account. Each account's last reading is cached in `~/.antigravity-switcher/accounts.json`.
- **One window per family.** Antigravity reports a single quota and reset time per model (no separate 5-hour and weekly numbers). Each family shows its lowest model; Orchestrator models count as Gemini.

## Safety

- Logins never leave the Keychain. They're written through `security -i` on stdin, so they never appear in the process list. Nothing is sent anywhere except the local status request.
- If Antigravity doesn't quit within 30s, the switch is cancelled and nothing changes.
- A saved login can expire if you don't use it for a long time. Antigravity will then ask you to sign in, and the new login is saved the next time you switch.

## Uninstall

```bash
launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/com.antigravity-switcher.app.plist
rm ~/Library/LaunchAgents/com.antigravity-switcher.app.plist ~/.local/bin/antigravity-switcher
rm -rf ~/Applications/"Antigravity Switcher.app" ~/.antigravity-switcher
# saved logins: security delete-generic-password -s antigravity-switcher -a <email>
```

## License

MIT

## Development

```bash
/usr/bin/python3 -m unittest discover tests   # unit tests (the app runs the system Python)
./build-app.sh                                  # universal app + release zip in build/
```
