# Antigravity Switcher

A small macOS menu bar app (plus a CLI) for people who use **Google Antigravity** with more than one Google account:

- **Switch accounts in one click.** No signing out and back in, and the login you leave stays valid.
- **See how much quota each account has left**, per model pool (for example "Gemini · Orchestrator" and "Claude"). It shows whether each pool is a 5-hour or weekly window and when it resets. The menu bar shows the signed-in account's numbers.
- Conversations live in `~/.gemini/antigravity/` for every account, so they carry over after a switch.

> Unofficial community tool, not affiliated with or supported by Google. It relies on how Antigravity stores its login today, which is undocumented and may change with any update.

## Install

Requires macOS 13+ with the Xcode Command Line Tools (`xcode-select --install`) and Antigravity.

```bash
git clone <this repo> && cd antigravity-switcher
./install.sh
```

This builds `~/Applications/Antigravity Switcher.app`, starts it at login, and links the CLI to `~/.local/bin/antigravity-switcher`. Look for the atom icon in the menu bar.

## Using it

| Menu item | What it does |
|---|---|
| Account list | Click an account to switch. Antigravity quits and reopens signed in to it. |
| Quota lines | Quota left per model pool, the window (5-hour or weekly) and the reset time. Other accounts show their last-known numbers, and a pool whose reset time has passed shows as full. |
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
- **Window type.** "5-hour" or "weekly" is worked out from how far away the reset time was when the quota was read.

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
