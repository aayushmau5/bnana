# bnana

Personal app using Elixir & [Mob](https://mobframework.com/)

Use Elixir 1.19 or newer, Zig 0.17.0 and the full Xcode toolchain. Run `mix deps.get` before building. Machine-specific Mob settings can go in the ignored `mob.local.exs`.

The iOS Analytics and Last time widgets are included by the normal physical-device build:

```sh
mix ios.native
```

On the first build, Xcode automatically creates Development provisioning profiles for `com.aayushmau5.bnana` and `com.aayushmau5.bnana.widget`, both with the `group.com.aayushmau5.bnana` App Group. Your Apple ID must be added in Xcode.

## Photos

Open **Home → Website → Photos** for the public gallery. Use **•••** to refresh, sign in or sign out.

## Automatic iPhone renewal

The optional [Mac renewal job](scripts/bnana_renew.py) refreshes Bnana and its widget profiles starting 48 hours before expiry. It retries hourly over paired Wi-Fi or USB. The agent keeps a verified copy of each successful `mix ios.native` installation outside the build directory.

```sh
/usr/bin/python3 -I -B scripts/bnana_renew.py status
```

## Locked Wi-Fi reinstall test

[scripts/bnana_wifi.py](scripts/bnana_wifi.py) runs once on your Mac. It uses Xcode in `/Applications` and a previously signed Bnana app. Use a trusted copy of the **latest** build. Reinstalling an older build can roll back the app.

```sh
# Verify signatures and check the earlier of the two expiry dates, without touching the phone.
APP="/path/to/signed/Bnana.app"
/usr/bin/python3 -I scripts/bnana_wifi.py "$APP"

# Optional rehearsal with newer profiles already issued by Xcode for both targets.
PROVISION="/path/to/Debug-iphoneos/MobProvision.app"
/usr/bin/python3 -I scripts/bnana_wifi.py "$APP" --resign-from "$PROVISION"

# Only --install writes to the phone. Omit --resign-from and its path to reuse existing signatures.
/usr/bin/python3 -I scripts/bnana_wifi.py "$APP" --resign-from "$PROVISION" --install

# Offline checks with simulated device responses.
/usr/bin/python3 -I -B scripts/test_bnana_wifi.py
```

Disconnect USB, use the paired iPhone on the same Wi-Fi network and keep it locked during the test. Unlock it once after a reboot first. The tool matches the single phone listed in both profiles, checks for an existing Bnana installation and verifies the install receipt, App Group, connection and lock state afterward. If a post-install check fails, the install may already have completed.

The script signs only a private temporary copy after verifying the original signatures. It preserves the signed entitlements and requires the original signing identity. A rehearsal discards the copy. The tool does not request profiles, edit Xcode's cache, launch the app, register a service or store credentials. Reinstalling with the same profiles leaves the expiry unchanged.

Run only reviewed code as your normal user. Keep bundles, device receipts and profiles under the ignored `_build/` directory. Anyone able to change the script before you run it could execute commands with your account's permissions.

<img width="446" height="934" alt="image" src="https://github.com/user-attachments/assets/ad6d98ed-331e-4159-8998-13c9d98f5b79" />
<img width="436" height="918" alt="image" src="https://github.com/user-attachments/assets/673c1f6e-c444-462c-9f57-e77126449f27" />
