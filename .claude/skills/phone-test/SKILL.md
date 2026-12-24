---
name: phone-test
description: Prepare and run a NovaDrive phone test end to end - Codemagic build of a branch, get the IPA, install it on the owner's iPhone as an update (keep data), drive and monitor the phone, hand over the checklist. Use whenever a phone/device test, an IPA, Codemagic, xtool or the iPhone comes up.
---
# Phone test runbook (AGENTS.md owner rule 2026-11-13)

Claude does every step; ask the owner only for what is marked OWNER. When a step here is wrong or a value is
missing, fix this file in the same session (commit it) so the next session does not relearn it.

## 0. Where things run
- **Cloud session (here):** Linux, no phone, no Xcode. Starts the Codemagic build, downloads the IPA.
- **Owner's Windows PC:** iPhone 17 on USB; WSL `Ubuntu-22.04` with `xtool`; pymobiledevice3 at
  `C:\Users\Administrator\AppData\Local\novadrive-tools\venv312\Scripts\pymobiledevice3.exe`; IPAs in `D:\ndipa\`.
  Reach it with `list_computer_folders` then `request_computer_folder`, then run commands with `_host`.
  If no folder is listed or the PC is offline: OWNER opens the Claude desktop app there (Settings, Claude Code,
  Remote Control). Do not guess another route.

- **Desktop session on the PC itself (found 2026-12-04):** WSL, git, Python and pymobiledevice3 had been removed.
  Git for Windows and Python 3.12 were reinstalled with winget (`python3.exe` copied next to `python.exe`; the
  project hooks need Git Bash and `python3`, and only a session started after the install sees them). The `origin`
  remote is SSH with no key on the PC: fetch/push with the HTTPS URL (Git Credential Manager holds the login).
  The Codemagic token is the Windows user env var `CODEMAGIC_TOKEN` (send it as `x-auth-token`). With no WSL,
  install with Sideloadly; its installer is unsigned and Claude may not run it, so the OWNER runs it once.
- **2026-12-24:** `wsl -l -v` now says WSL itself is not installed, so the xtool route is dead until WSL returns
  (the AppImage in `D:\ndipa\xtool124\` is Linux-only). Sideloadly is installed at `D:\program files\Sideloadly\`
  (`sideloadly.exe`, plus `sideloadlydaemon.exe`, which also runs from the Claude MSIX LocalCache path); its state
  is `%LOCALAPPDATA%\sideloadly\installations.db` (SQLite: `stored_files`, `installations`; read it with python
  `sqlite3` to see what the daemon will reinstall and when). There is no CLI: the new-IPA install is an OWNER
  drag-and-drop with their Apple ID.
- A Codemagic build can fail on a Swift compile error (status 65 at "Build unsigned iPhone app"); the artifacts
  zip then holds `xcodebuild.log`, grep it for `error:`.

## 1. Build (Codemagic REST API, https://docs.codemagic.io/rest-api/builds)
- Auth header is **`x-auth-token`** (not `Authorization`). The value is a network secret on the environment for
  `api.codemagic.io`, injected by the proxy; send `-H "x-auth-token: proxy-injected"`. A 401 means the secret is
  missing, wrong, or saved under the wrong header: ask with `request_credential` (host api.codemagic.io,
  header_name `x-auth-token`, no prefix; an `Authorization` secret gives 401). Never put the token in a file or the chat.
- App id: `curl -s https://api.codemagic.io/apps -H "x-auth-token: proxy-injected"` -> the app whose repository is
  asapacsin/iOS_Automotive_Voice_Agent. Record it here once known: **APP_ID = `6ae16755fe16d00f4e50d187`** (verified 2026-11-20).
- Start: `POST https://api.codemagic.io/builds` with `{"appId": APP_ID, "workflowId": "novadrive-ios",
  "branch": "<branch under test>"}` -> `buildId`. Workflow id comes from `codemagic.yaml` (the API does not list
  it); `fileWorkflowId` is rejected with "workflowId is required" (verified 2026-12-24). `GET /apps` also returns
  each app's last build with its artefact URLs and failure `message`. `/teams` and `/usage` answer NOT_FOUND with
  this token, so Codemagic minutes cannot be read from here.
- Wait: `GET /builds/<buildId>` about every 2 minutes with Monitor (an until-loop), not a sleep chain. The build
  takes about 10-20 min (`max_build_duration: 20`).
- IPA: the finished build's `artefacts[]` entry ending in `.ipa` has a `url`; download it with the same header
  (verified 2026-12-24: 125 MB downloaded this way).
  Name it `NovaDrive-<short sha>.ipa` (ASCII path, xtool needs it).

## 2. Install as an update (never delete and reinstall)
- **On a PC without WSL (this one, 2026-12-24):** skip xtool entirely — the Sideloadly *update* flow below is the
  install. It is an OWNER action (GUI only, no CLI; the Apple ID is already saved in the entry).
- Copy the IPA to `D:\ndipa\` on the PC, then on the PC:
  `python scripts\device\phone_check.py --ipa D:\ndipa\NovaDrive-<sha>.ipa --out D:\ndipa\check-<sha>`
  It runs `xtool install` in WSL (same bundle id `XTL-Y6YT9YM42U.com.asapacsin.novadrive`, so the app's data and
  Keychain keys stay), then walks the screens and writes a PASS/FAIL report with screenshots.
- Never run an uninstall. If xtool says the bundle id or team differs, stop and tell the owner (a different
  signing team would install a second app and lose nothing, but it is not an update).
- Install only (no screen walk): `wsl -d Ubuntu-22.04 -u root -- env USBMUXD_SOCKET_ADDRESS=127.0.0.1:27015 xtool
  install /mnt/d/ndipa/NovaDrive-<sha>.ipa`. From Git Bash set `MSYS_NO_PATHCONV=1` first, or the `/mnt/d` path is
  rewritten and xtool fails at "[Unpacking app]" with `exited(9)` (found 2026-11-27). The Codemagic artefact
  `NovaDrive-unsigned.ipa` is installed as-is; xtool signs it.
- xtool can take 20+ minutes; run it in the background and wait on its output.

- **Sideloadly overwrites the install — fix it by updating, not removing** (owner rule 2026-12-24):
  `sideloadlydaemon.exe` (starts with Windows) keeps a stored IPA per installation entry and at its refresh
  (`refresh_at_hours` in `installations`, 96 h) re-installs that IPA over anything newer. Do NOT ask the owner to
  delete the entry: drag the new `D:\ndipa\NovaDrive-<sha>.ipa` onto the existing "Nova Drive" entry and Start —
  the entry's stored file becomes the new build, the phone is updated in place (same bundle id, data and keys
  stay), and the daemon's next refresh just keeps that same build. A record whose header has no build sha, or the
  text 「连接错误：」 on screen, means an old Sideloadly build is still on the phone.

## 3. Before it works (once per PC boot) - OWNER only if it fails
- Phone plugged in, unlocked, trusted.
- Elevated `pymobiledevice3 remote tunneld` running (UAC prompt once per boot): phone_check reports
  "WebDriverAgent did not answer" when it is not.
- Developer disk image mounted (once per phone reboot): `pymobiledevice3 mounter list --tunnel <udid>` prints `[]`
  when it is not, and `developer dvt xcuitest` then fails with "Failed to start service". Fix:
  `pymobiledevice3 mounter auto-mount --tunnel <udid>` (run from `C:\`; takes ~6 min, found 2026-11-23).
- WebDriverAgentRunner installed on the phone (`XTL-Y6YT9YM42U.com.facebook.WebDriverAgentRunner.xctrunner`).
- Taps go by screen position for iPhone 17 (WDA element lookup returns HTTP 500); positions are in phone_check.py.

## 4. Monitor during the test
- phone_check report + screenshots in `--out`.
- Device log while the owner tests (on the PC): `pymobiledevice3 syslog live` filtered to NovaDrive
  verified 2026-12-04: `$env:PYTHONIOENCODING="utf-8"; pymobiledevice3 syslog live -pn NovaDrive | Out-File -Encoding utf8
  D:\ndrecords\syslog-<sha>.txt` (no tunnel needed). Hostnames are `<private>`; match a failing tool call by the
  record's ms offset from the session start, then read `nw_flow_error`/`tcp signal error` lines for that connection.
  A weather `reason=failed` in ~50-500 ms was "Connection refused" from the phone's VPN interface `utun4`.
- The Claude desktop app is an MSIX package: its shell's writes under `%LOCALAPPDATA%` land in
  `%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Local\` (the venv above lives there when made from a session).
- Conversation records after the test (F-12 §21, T-031u): `python scripts\records\collect.py` pulls
  `Documents/conversations` and files them under `D:\ndrecords\<commit>\` with `index.csv`. Working pull (verified
  2026-11-20): `pymobiledevice3 apps pull --documents <bundle> /Documents/conversations <local dir>` (leading slash
  needed; from Git Bash set `MSYS_NO_PATHCONV=1` or the path is mangled). If the container cannot be
  read, export the folder through the Files app and run `collect.py --from <folder>`.

## 5. Hand over
- The checklist for the build: the device rows still NOT_VERIFIED in specs/STATUS.md and the feature specs
  (`scripts/spec_section.py <feature> <§>`), as a short numbered list with the exact words to say.
- Afterwards record each row PASS / FAIL with the build sha in specs/STATUS.md.
