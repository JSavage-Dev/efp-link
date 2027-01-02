# EFP Link

EFP Link is the small Windows helper for [EVE Frontier Planner](https://evefrontierplanner.com). It runs next to the game on your PC, reads the game through CCP's Ghost Protocol, and hands what it reads to the planner website open in your own browser: your cargo, the system you're in, the rocks and sites around you, your ship for the fitter, and your Industry queue.

This repository holds the exact file the website hands out, its signature and the public key, so anyone can read what it does and check that a download hasn't been changed.

## Download

- From the website: <https://evefrontierplanner.com/efp-link.cmd>
- Or from the [Releases](../../releases) page here. Each release lists the file's SHA-256.

Run `efp-link.cmd` by double-clicking it. It is plain-text PowerShell: open it in Notepad to read every line.

## What it does

- **Reads the game** with an observe-only program ("EFP Planner Reader") that you pair once in the game.
- **Serves its readings only to your own browser**, at `http://127.0.0.1:47615` on your PC. Only pages from `evefrontierplanner.com` may ask it to do anything.
- **Does things only when you ask**, each through its own program that you pair and that can use only its own short list of commands:
  - Pilot: travel and casting (`observe, nav, ship`)
  - Courier: also dock, undock and loot (`observe, nav, ship, cargo`)
  - Miner: mining, and putting the ore into your own hub's storage (`observe, nav, ship, industry, cargo, wallet`)
  - Industry: your printers and assemblers (`observe, industry`)
  - Combat: lock, aim and fire (`observe, combat`)
  - Fleet, Marker (lines in space), Ship (modules and fuel)
- **Keeps its files in one folder**, `C:\Users\<you>\EFP Link`, with a README.txt listing each file.

## What it never does

- Never answers a game prompt for you.
- Never fires without you confirming, and never at a friendly.
- Auto-loot never takes other pilots' cans.
- Nothing in Industry runs without you pressing a button.
- Never sends your readings anywhere but your own browser. There is no telemetry and no account.

## Where it connects

- `evefrontierplanner.com`: checks for a new version (`efp-link-version.json`) and downloads it when you press **Update**. The new file's signature is checked before it replaces the old one.
- `world-api-stillness.live.pub.evefrontier.com`: CCP's public list of item types (names and categories).
- `sui-indexer.live.priv.evefrontier.com` and `graphql.testnet.sui.io`: public pilot search and public on-chain data (a pilot's tribe, for example).

## Checking a download

**Fingerprint.** In PowerShell:

```powershell
Get-FileHash .\efp-link.cmd -Algorithm SHA256
```

The hash must match the one on the release.

**Two signing keys.** Releases up to and including 8.87 are signed with `efp-link-public-key.txt` (the maker's old PC). From 8.88 on they are signed with `efp-link-public-key-2.txt` (the new PC). EFP Link 8.87 and later trust both, so the Update button keeps working across the switch; check a release against the key for its version.

**Signature.** `efp-link.cmd.sig` is an ECDSA P-256 / SHA-256 signature over the exact bytes of `efp-link.cmd` (raw r‖s, base64). `efp-link-public-key.txt` is the public key as a Windows CNG `ECS1` blob (base64): bytes 8–40 are x, bytes 40–72 are y. EFP Link's own updater checks it this way. To check it yourself with Python:

```python
import base64
from cryptography.hazmat.primitives.asymmetric import ec, utils
from cryptography.hazmat.primitives import hashes

k = base64.b64decode(open('efp-link-public-key.txt').read().strip())
pub = ec.EllipticCurvePublicNumbers(int.from_bytes(k[8:40], 'big'), int.from_bytes(k[40:72], 'big'), ec.SECP256R1()).public_key()
s = base64.b64decode(open('efp-link.cmd.sig').read().strip())
pub.verify(utils.encode_dss_signature(int.from_bytes(s[:32], 'big'), int.from_bytes(s[32:], 'big')),
           open('efp-link.cmd', 'rb').read(), ec.ECDSA(hashes.SHA256()))
print('Signature OK')
```

The signing key never leaves the author's PC.

## Problems

Open an issue here, or ask in the planner's Discord.

All rights reserved: you may read, run and check this file, but please don't re-publish changed copies as EFP Link.
