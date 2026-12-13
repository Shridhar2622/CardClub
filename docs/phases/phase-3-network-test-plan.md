# Phase 3 Reproducible Network Test Plan

> **Note:** Localhost tests (`127.0.0.1`) only verify protocol/serialization logic. Real-device & emulator topologies below verify actual OS routing, firewall, and hotspot behavior.

---

## Topology A — Physical Phone (Host) + Physical Phone (Joiner)
1. **Phone A:** Turn on Mobile Hotspot (no internet required). Open CardClub → **Host Game**.
2. Tap the **bug icon** (debug build) → record:
   - `Bound: 0.0.0.0:<port>`
   - All listed interfaces (`interfaceName`, `ip`, `category`)
3. Select the hotspot IP chip (typically `ap0` / `swlan0` / `wlan0` in `192.168.43.x` or `10.x.x.x`, **not** `rmnet` cellular).
4. **Phone B:** Connect Wi-Fi to Phone A's hotspot → open CardClub → **Join Game** → scan QR (or enter 4-digit Room Code + Host IP + Port).
5. **Expected:** All 7 diagnostic stages pass (`hostDiscovery` → `lobbyUpdateReceived`), both phones show identical 2 players, and a full Bluff game plays to completion.

---

## Topology B — Physical Phone (Host) + Laptop Android Emulator (Joiner)
1. **Phone A:** Turn on Mobile Hotspot; connect the **Laptop** to Phone A's hotspot Wi-Fi.
2. **Phone A:** Open CardClub → **Host Game** → note the hotspot IP & port (e.g. `192.168.43.1:8765` or `10.172.94.65:8765`).
3. **Emulator:** Open CardClub → **Join Game** → enter Name, Room Code, Host IP, Port (`8765`) → tap **Join Room**.
4. **If `tcpConnect` fails/times out on Emulator** (Windows Firewall or QEMU SLIRP `10.0.2.x` routing issue):
   - Connect Phone A to Laptop via USB (`adb devices` shows both `<phone_serial>` and `emulator-5554`).
   - Run on laptop:
     ```powershell
     adb -s <phone_serial> forward tcp:8765 tcp:8765
     ```
   - In the **Emulator**, enter Host IP **`10.0.2.2`** (QEMU's alias for laptop `127.0.0.1`), Port `8765`, and the Room Code → tap **Join Room**.
5. **Check Diagnostics:** Tap the bug icon on Join Game if any stage fails and record the exact `FAIL [stage]: ...` line.

---

## Topology C — Laptop Android Emulator (Host) + Physical Phone (Joiner) [Dev-Only Bridge]
*Direct Wi-Fi joining to an Emulator is NOT possible because the Emulator sits behind QEMU NAT (`10.0.2.15`).*
1. **Emulator:** Open CardClub → **Host Game** (notice the yellow warning about `10.0.2.15`).
2. **USB Bridge:** Connect Physical Phone via USB and run:
   ```powershell
   adb -s emulator-5554 forward tcp:8765 tcp:8765
   adb -s <phone_serial> reverse tcp:8765 tcp:8765
   ```
3. **Physical Phone:** Open CardClub → **Join Game** → enter Host IP **`127.0.0.1`**, Port `8765`, and the Room Code.
