# AshDeck

Press a button on your Android phone and the app, link or folder opens on your Mac or Windows PC.
Everything runs on your own Wi-Fi. There's no server, no cloud and no account.

```
[Android app]  --ws:// over Wi-Fi-->  [Desktop agent: Mac / Windows]
 button grid       {"type":"run",...}     Allow / Allow once / Deny → opens it
```

## 1. Desktop agent (Mac and Windows)

Needs Node.js 18 or newer.

```bash
cd desktop
npm install
npm start          # runs AshDeck in the menu bar (Mac) or system tray (Windows)
npm test           # optional: protocol tests
```

On the first run a **Pair your phone** window opens with a QR code and a 6-digit code.
You can reopen it any time from the tray or menu bar icon → **Pair a phone…**

Build an installer:
```bash
npm run dist:mac   # on the Mac  -> dist/AshDeck-1.0.0.dmg
npm run dist:win   # on Windows  -> dist/AshDeck Setup 1.0.0.exe
```

First-run notes:
- **Windows:** the firewall asks to allow AshDeck. Tick **Private networks** and click Allow.
- **Mac:** if macOS asks about incoming connections or local network access, click Allow. Because the app isn't signed, open it the first time with right-click → Open.
- Tray menu → **Start at login** keeps it running all the time.

## 2. Android app (Flutter)

```bash
cd mobile
flutter create --org com.ashish --project-name ashdeck --platforms android .
dart run tool/patch_android.dart     # adds INTERNET, CAMERA, cleartext ws:// permissions
flutter pub get
flutter run                           # phone connected by USB, or:
flutter build apk --release           # -> build/app/outputs/flutter-apk/app-release.apk
```
`flutter create .` only adds the missing Android files. It won't overwrite the `lib/` code.

## 3. Use it

1. Put the phone and the computer on the **same Wi-Fi**.
2. Phone: **Pair a computer → Scan QR code**, or type in the IP and code.
3. Computer: a prompt shows **Allow / Allow once / Deny**.
   - **Allow** remembers this phone, which then reconnects automatically.
   - **Allow once** works for this session only; next time you scan again.
   - **Deny** blocks the request.
4. Tap **+ Button** and choose:
   - **App**: pick from the list of apps installed on the computer (with its icon)
   - **Link**: any http(s) URL
   - **Folder**: a folder path on the computer
5. Tap a button to open it on the computer. Long-press a button to edit, move or delete it.

You can pair both the MacBook and the Windows PC. Switch between them from the ⋮ menu; each computer has its own buttons.
To revoke a phone, go to the tray menu → **Trusted phones** → the phone → **Remove**.

## Security
- New phones need the single-use 6-digit code **and** your click on Allow. Five wrong codes generate a new code.
- Trusted phones get a random 256-bit token. The computer stores only its hash.
- The phone can only: open apps found in Applications or the Start Menu, open http(s) links, and open folders.
  It can't run commands or arbitrary files.
- Traffic is plain `ws://` on your local network. That's fine at home or the office; don't use it on public Wi-Fi.

## Known limits (v1)
- Microsoft Store (UWP) apps that have no Start Menu shortcut won't show up in the app list.
- If the computer's IP changes (DHCP), scan the QR code again. Your buttons are kept.
- Bluetooth and USB come in later phases.

## Files
```
desktop/  main.js (Electron tray, prompt, pairing window) · server.js (WebSocket protocol)
          apps.js (installed-app scan) · store.js (trusted phones) · test.js
mobile/   lib/deck.dart (connection + storage) · lib/models.dart
          lib/screens/home.dart · connect.dart (QR/manual pairing) · edit_button.dart (add/edit + app picker)
          tool/patch_android.dart
```
# ashdeck
