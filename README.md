# Velour — premium TV remote for iPhone

A native SwiftUI app (iOS 17+) in the black & gold Velour design. It controls TVs over Wi-Fi with no extra hardware.

## Supported TVs

| Brand / platform | How it connects | First-time pairing | Features |
|---|---|---|---|
| **Samsung** (Tizen, 2016+) | WebSocket, ports 8001/8002 | Press **Allow** on the TV | All keys, typing, apps, sources |
| **LG** (webOS) | WebSocket (SSAP), ports 3000/3001 | Press **Accept** on the TV | All keys, typing, apps, inputs, **real pointer/touchpad** |
| **Roku** players and Roku TVs (TCL, Hisense, Sharp…) | HTTP (ECP), port 8060 | None | All keys, typing, apps with icons, inputs, power on |
| **Android TV / Google TV** (Sony, TCL, Hisense, Philips, Xiaomi, Shield, Chromecast GTV…) | TLS + protobuf (Android TV Remote v2), ports 6466/6467 | Type the **6-character code** shown on TV | All keys, typing, popular apps |
| **Vizio** SmartCast | HTTPS REST, port 7345/9000 | Type the **4-digit PIN** shown on TV | Keys, inputs, power on |

TVs are found automatically in three ways: Bonjour, SSDP, and a quick scan of the Wi-Fi subnet. You can also add a TV by IP address with **＋** on the Rooms screen.

## Run it

1. Open `Velour.xcodeproj` in **Xcode 16 or newer**.
2. Select the **Velour** target › Signing & Capabilities › choose your **Team**. If Xcode says the bundle ID is taken, change `app.velour.remote` to your own.
3. Plug in your iPhone and press **Run**. The Simulator can't see TVs on your network, so use a real iPhone.
4. When iOS asks to **find devices on your local network**, tap **Allow**.


## Before you test: TV settings

- **All TVs:** the iPhone and the TV must be on the same Wi-Fi (not a guest network).
- **Roku:** Settings › System › Advanced system settings › Control by mobile apps › Network access: **Default** or **Permissive**.
- **Samsung:** Settings › General › External Device Manager › Device Connection Manager › Access Notification: **First Time Only**.
- **LG:** Settings › Connection (or Network) › **LG Connect Apps / Mobile TV On**: On.
- **Android / Google TV:** nothing to change. The "Android TV Remote Service" is built in.
- **Vizio:** nothing to change.

## Test checklist (run once per brand)

1. Rooms tab: the TV appears under **Nearby** within about 10 seconds. If it doesn't, add it by IP with ＋.
2. Tap it and complete pairing (Allow / Accept / code).
3. Remote tab: arrows (and hold to repeat), OK, Back, Home, Vol ±, Mute, CH ±, Power off.
4. Keyboard: open a search box on the TV, type, press Send.
5. Library tab: the apps list loads and an app opens. Source/inputs switch.
6. Touch tab: swipes move the selection and a tap selects. On LG, turn on pointer mode and the cursor moves.
7. Close the app and reopen it: it reconnects with no new prompt.

## Turning the TV on from the app, and SSDP discovery

Turning a TV **on** over Wi-Fi uses Wake-on-LAN. iOS only allows the broadcast packets it needs if Apple grants your app the **multicast networking entitlement**:

1. Request it at https://developer.apple.com/contact/request/networking-multicast. It's free, and approval usually takes a few days.
2. After approval, set the target's *Code Signing Entitlements* to `Support/Velour-Multicast.entitlements`.

Without the entitlement everything else still works. Discovery falls back to Bonjour plus the subnet scan, and Roku and Vizio can still be powered on through their own APIs.

The TV also needs its network-standby option on: Samsung "Power On with Mobile", LG "Turn on via Wi-Fi", Android "Network standby".

## Not supported (and why)

- **Apple TV:** uses Apple's private encrypted Companion protocol.
- **Amazon Fire TV:** only controllable with ADB developer mode, which isn't suitable for normal users.
- **Hisense VIDAA, Panasonic, older LG NetCast, Samsung before 2016:** each uses a different legacy protocol. They can be added later as new drivers.

## Code map

```
Velour/
  App/            VelourApp (entry point)
  Core/           Models, TVController protocol, RemoteSession (UI state), DeviceStore, Keychain, networking helpers
  Drivers/        RokuController, SamsungController, LGController, VizioController
    AndroidTV/    AndroidTVController, TLS connection, client certificate (X.509 + pairing secret), mini protobuf
  Discovery/      DiscoveryService (Bonjour + SSDP + subnet scan), TVProbe (brand detection), SSDPSearch
  UI/Components/  Theme (black & gold), buttons, dial, tab bar, chips
  UI/Screens/     Remote, Touch, Library, Rooms, pairing overlay, keyboard, settings, splash
```

To add a brand, write one class that implements `TVController`, add a case to `TVBrand`, and add a probe in `TVProbe`.

## Notes for App Store review

- Local network use is explained in `NSLocalNetworkUsageDescription`.
- Use generic app names in screenshots, or show your own TV's interface, not third-party logos.
- Pairing tokens are stored in the Keychain. The Android TV certificate is generated on the device and never leaves it.
