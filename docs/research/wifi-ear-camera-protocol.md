# WiFi ear camera protocol research (AirLook / `AIR-ES-` device)

Research date: 2026-11-27. Web and code research only. No packets were sent to any device.

Evidence labels used throughout:

- **[code]**: read in the source of an open-source client.
- **[capture]**: checked by me in a published packet capture (read offline with `tcpdump -r`).
- **[disasm]**: checked by me in a disassembled vendor library.
- **[write-up]**: stated in a third-party write-up. I did not check it against code or a capture.
- **[code-adjacent]**: stated in a project's README or docs, and that project's own code implements it. I did not trace every line.
- **[inferred]**: my own conclusion. Nothing directly confirms it.

Permalinks are pinned to the commit I read. The short names used below are:

| Short name | Repo @ commit |
|---|---|
| `otoscope` | [rbeilvert/otoscope @ 0b5b0c9](https://github.com/rbeilvert/otoscope/tree/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003) |
| `airlook-protocol` | [lockieluke/airlook-protocol @ 8248e13](https://github.com/lockieluke/airlook-protocol/tree/8248e133b82d841c66370078e2493a44eec00909) |
| `spade` | [SeanPesce/Spade-Web-Viewer @ 0e2e660](https://github.com/SeanPesce/Spade-Web-Viewer/tree/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f) |
| `y38-blog` | [L3-S/0x09.github.io: posts/y38_earjacking](https://github.com/L3-S/0x09.github.io/blob/main/posts/y38_earjacking/index.html) (rendered at [0x09.dev](https://0x09.dev/posts/y38_earjacking/)) |
| `nidage` | [mentalburden/Nidage-Borescope-Reversing @ 38e3fed](https://github.com/mentalburden/Nidage-Borescope-Reversing/tree/38e3fed9dcbe88de6a02734cddcf831a84bfccf1) |

---

## Summary

**TL;DR: the device is a known model, and its protocol is documented in working open-source code.** The device's app is **AirLook** (`com.air.airlook`), and its SSID is `AIR-ES-aabbcc`. That makes it an **"AIR-ES" / Y38 ear scope** from the **MoLink "Wifiview"** family, also called "Xylla". The same family includes Enjoy-, JesHome-, iTiMO-, Spade, Nidage "HD WIFI" and Depstech-style scopes.

- **Device IP 192.168.0.10, client IP 192.168.0.100.** This exactly matches public AirLook captures of an `AIR-ES` Y38 device and an `Enjoy-866` device. [capture] [write-up]
- **Video is UDP/8032.** The client sends `99 99 01 00` plus 20 zero bytes. The camera answers on the same socket with MJPEG, split into chunks that each carry a 24-byte header starting with `0x66`. The accelerometer value is in header bytes 16–19. [code] [capture]
- **Control and status run on UDP/50000.** These are 24-byte `0x9999` messages (battery `0x1017`, board-info JSON `0x1060`, version `0x1002`, and more) and `SETCMD`/`RETCMD` messages (button poll `0x90`, and more). [code] [capture]
- **TCP/8060 is the firmware-update (OTA) socket.** The MoLink SDK library (`libmlcamera-2.5.so`) opens TCP port 8060 only inside `nativeCmdUpdateFirmware`. It then sends a `0x9999`/`0x2000` UpdateFirmware header and streams a firmware file. [disasm] Normal AirLook streaming never touches TCP 8060. [capture] **Do not send data to TCP 8060.** It is not the video channel, and writing to it could brick the device.
- **Keepalive.** The AirLook app resends the start packet to UDP 8032 about every 600 ms and polls battery on UDP 50000 about every 600 ms. It also polls the button (`SETCMD 0x90`) about every 100–130 ms. [capture] Without the 8032 heartbeat the stream stops after roughly 70 frames. [write-up] What keeps the device itself from powering off is not documented. Doing everything the app does is the safe default. [inferred]

**Recommendation.** No vendor SDK or app reverse engineering is needed. Port the protocol directly to Swift (Network.framework or BSD sockets). The best references are:

1. `otoscope` `stream/xylla/*.kt` (GPL-3.0): clean, tested Kotlin, with video, battery, board info and an accelerometer rotation filter. It explicitly supports `AIR-ES-*` (Y38) at `192.168.0.10`.
2. `airlook-protocol` (MIT): a Python client and an **AirLook pcap (`airlook-requests.pcap`)** of the same device family on the same IP plan. Use it as a test fixture. Its prose has byte-order errors (see below), so trust the pcap and the otoscope code over its Markdown.
3. `spade` (GPL-2.0): the most complete command table (`0x9999` types `0x1002`–`0x2000`, `SETCMD` types).

Because of the GPL licences, reimplement from the protocol facts rather than copying code, unless EarWatch is meant to be GPL. `airlook-protocol` is MIT. A first frame grab on macOS should take about 30 lines of Python or Swift (see Next steps).

---

## Device fingerprint

Observed on the user's device vs. the published AirLook-family devices:

| Attribute | User's device | Published AirLook-family evidence | Match |
|---|---|---|---|
| App | AirLook (`com.air.airlook`; APK v3.0 seen by the coordinator) | AIR-Look, package `com.air.airlook`, used with Xylla and Y38 ([otoscope README L31–36](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/README.md?plain=1#L29-L36)) [code]. iOS app "AIR-Look" by developer 志强 童 (Zhiqiang Tong) ([App Store id6683302989](https://apps.apple.com/us/app/-/id6683302989)) [write-up: listing] | yes |
| SSID | `AIR-ES-aabbcc` | `AIR-ES-4d3418` and `AIR-ES6a78c8` (both dash forms seen), regex `AIR-ES[-_]?[0-9a-z]{3,}`, family "Y38", "Wi-Fi-only sibling of Xylla" ([Y38Vendor.kt L9–31](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/vendor/Y38Vendor.kt#L9-L31)) [code]. Y38 sold as "Smart Ear Care Kit NE3/Y38" with SSID `AIR-ES6a78c8` (`y38-blog`) [write-up] | yes |
| SSID suffix | `aabbcc` = last 3 bytes of MAC `xx:xx:xx:AA:BB:CC` | `AIR-ES6a78c8` ↔ BSSID `44:94:a6:6a:78:c8`, visible in the 802.11 header dump in `y38-blog` [write-up]. The BLE address `c8:78:6a:a6:94:44` is the byte-reversed BSSID. | yes (same rule) |
| Device IP / DNS | 192.168.0.10, also the DNS server | `defaultCameraIp = "192.168.0.10"` for Xylla, Y38 and Airlook ([XyllaVendor.kt L25](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/vendor/XyllaVendor.kt#L25), [Y38Vendor.kt L23](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/vendor/Y38Vendor.kt#L23), [alexbrickwedde AirlookVendor.kt L25](https://github.com/alexbrickwedde/otoscope/blob/b8b85e34a7d30657cef6ba4fc5646ea17731cc89/app/src/main/kotlin/dev/rubec/otoscope/vendor/AirlookVendor.kt#L25)) [code]. In `airlook-protocol`'s pcap the phone sends DNS to 192.168.0.10:53 and gets answers [capture] | yes |
| Client IP | 192.168.0.100 via DHCP | The phone is 192.168.0.100 in the `airlook-protocol` pcap [capture] and in `y38-blog` [write-up] | yes |
| MAC | `xx:xx:xx:AA:BB:CC` (locally administered) | Enjoy-866: `86:d7:8d:3f:6e:88`, also locally administered, and reported in the board-info JSON as `"mac":"86d78d3f6e88"` [capture]. Y38: `44:94:a6:6a:78:c8` (universal) [write-up] | consistent, but not distinctive |
| Open TCP ports | only 8060 (1–10000) | TCP 7060 answers RST in the AirLook pcap (Enjoy-866) [capture]. TCP 8060 is the OTA port in `libmlcamera-2.5.so` [disasm]. Nidage saw traffic to 7060 with "the port is shut on the device" ([nidage README L15](https://github.com/mentalburden/Nidage-Borescope-Reversing/blob/38e3fed9dcbe88de6a02734cddcf831a84bfccf1/README.md?plain=1#L15)) [write-up] | yes (8060 = OTA) |
| UDP | not scanned | 8032 (video), 50000 (control) | expected |
| BLE | not checked | Y38 advertises the name `AIR-ES-…` with manufacturer data `66 99` + BSSID. The app reads it only to find SSID and BSSID; there is no GATT exchange (`y38-blog`; [AirlookVendor.kt L9–21](https://github.com/alexbrickwedde/otoscope/blob/b8b85e34a7d30657cef6ba4fc5646ea17731cc89/app/src/main/kotlin/dev/rubec/otoscope/vendor/AirlookVendor.kt#L9-L21)) [write-up] [code] | n/a for macOS |
| Clients | – | "No more than one client at a time" can join the AP (`y38-blog`) [write-up] | note |

What "ES" stands for is not documented anywhere I found. "Ear Scope" is a guess. [inferred]

**Chip / OEM.** A sibling device's board-info JSON reports `"soc":"TX816"`, `"manufacturer":"MoLink Technology"`, `"model":"Enjoy-866"` and `"stream_type":"MJPEG"` ([AIRLOOK_PROTOCOL_ANALYSIS.md L49–66](https://github.com/lockieluke/airlook-protocol/blob/8248e133b82d841c66370078e2493a44eec00909/AIRLOOK_PROTOCOL_ANALYSIS.md?plain=1#L49-L66)). I verified this in the pcap: the reply to `0x1060` also includes `wifi_channel`, `ssid`, `key`, `has_ble`, `rotate_angle`, `calibrated` and more [capture]. An iTiMO unit reports the same `TX816` / MoLink ([Endoscope-Hacking README L211](https://github.com/raunak51299/Endoscope-Hacking/blob/df96bb78e788599e75a71d4e5943b608bad3ef58/README.md?plain=1#L211)) [code-adjacent]. "TX816" is very likely Taixin Semiconductor's TXW816 Wi-Fi+BLE camera SoC, which Taixin markets for "visual otoscope" and endoscope use ([Taixin TXW816](https://taixin-semi.com/en/products/txw816)) [inferred]. MoLink (Shenzhen MoLian Technology) publishes the Mo-View app ([App Store](https://apps.apple.com/us/app/mo-view/id1209745044)) [write-up: listing]. The SDK source tree is literally named `MoView_Mux` (see below).

---

## Known protocol families

### 1. AirLook / MoLink "Wifiview" on 192.168.0.10 (the match)

#### 1.1 Vendor SDK

- The AirLook app loads `libmlcamera-2.5.so` through the JNI class `com.wifiview.nativelibs.NativeLibs`. It defines `ML_PORT_SERIES3 = 8032` and `ML_PORT_SERIES5 = 7060` and calls `nativeStartPreviewOpcom(ptr, ML_PORT_SERIES5, ML_PORT_SERIES3)` (`y38-blog`, decompiled Java) [write-up]. The coordinator's own APK v3.0 inspection found the same library and class.
- Native code lives in the `SelfCamera` class, with methods `do_read_udp_stream`, `do_send_cmd`, `read_rtsp_stream`, `do_read_buffer` and `startPreviewOpcom(int,int)`. Build paths are `G:\MoView_Mux\MoView_Mux\app\src\main\jni\{SelfCamera,ICameraCmd,NativeLibs}.cpp`, the log tag is `JNI_TONY`, and the ffmpeg build path is `/Users/tony/AndroidStudioProjects/MoView_Mux/`. [disasm: strings of `libmlcamera-2.5.so` from the Nidage "HD WIFI" v4.5 APK committed in `nidage` (`hdwifi_v4.5-nidage.apk`, lib SHA-256 `8155cfdb…247e`)]
- `SelfCamera`'s constructor stores default ports 7060 and 8031 [disasm]. AirLook overrides them with 7060 and 8032 [write-up]. So "series" ports are a per-product parameter: 8030 for Spade/Depstech WF070, 8031 for iTiMO/Nidage, 8032 for Xylla/Y38/Enjoy.
- JNI exports include `nativeCmdGetBattery`, `nativeCmdGetPWM`/`SetPWM`, `nativeCmdGetRemoteKey`, `nativeCmdGetRemoteVersion`, `nativeCmdGetResolution`/`SetResolution`, `nativeCmdSendShutdown`, `nativeCmdSendReboot`, `nativeCmdSendSwitchLamp`, `nativeCmdSetChannel`, `nativeCmdSetName`/`SetPassword`/`ClearPassword`, `nativeCmdSetSwitchMode`, `nativeCmdSwitchCam`, `nativeCmdUpdateFirmware`, `nativeGetAccelerometer` and `nativeStartPreviewOpcom`. [disasm: symbol table]

#### 1.2 Video: UDP 8032

- **Start / heartbeat (client → camera:8032):** 24 bytes, `99 99 01 00` followed by 20 zero bytes. **Stop:** `99 99 02 00` followed by zeros. The Kotlin client sends the start packet 11 times, then every 800 ms ([XyllaCameraClient.kt L96–107, L169–178, L191–194](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/XyllaCameraClient.kt#L96-L107)) [code]. The native `SelfCamera::do_send_cmd` sends the command 11 times, and `do_read_udp_stream` resends start whenever more than 1000 ms have passed (`y38-blog` Ghidra listing) [write-up]. In the AirLook pcap the app resends start every 0.60–0.65 s from one fixed source port and sends `99 99 02 00` before reopening on a new port [capture].
- **Return path:** the camera sends video from source port 8032 back to the client's source port, so one connected UDP socket works for both directions [capture].
- **Chunk header (camera → client), 24 bytes, little-endian** ([FrameAssembler.kt L3–23](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/FrameAssembler.kt#L3-L23)) [code]:

  | Offset | Size | Field |
  |---|---|---|
  | 0 | u8 | magic `0x66` |
  | 1 | u8 | type: `01` first chunk, `03` middle, `02` last (from the native code in `y38-blog`) |
  | 2 | u8 | format: 1 = MJPEG, 4 = YUYV (`FORMAT_VIDEO_MJPEG`/`YUYV` in `NativeLibs`) |
  | 3 | u8 | otoscope treats it as an opaque "flag". In the pcap it goes 01, 02, … per frame, so it is probably a frame counter [capture] [inferred] |
  | 4–7 | u32 | total JPEG size of the frame |
  | 8–9 / 10–11 | u16 | width / height (**0 on Enjoy-866 firmware** [capture]) |
  | 12–13 | u16 | chunk sequence number, starting at 0 |
  | 14–15 | u16 | payload length of this chunk (1436 is typical) |
  | 16–19 | u32 | packed accelerometer reading, 3 × 10 bits (X at bits 29–20, Y at 19–10, Z at 9–0; 512 = zero) |
  | 20–23 | u32 | reserved |

  **Pcap check:** the first header is `66 01 01 01 6c 76 00 00 00 00 00 00 00 00 9c 05 1c 5b ee 00 …`. Read as little-endian, the total size is 0x766c = 30316. That equals 21 chunks × 1436 bytes plus a last chunk of 160 (`a0 00`), so the frame's chunk lengths add up exactly to the declared total. [capture] `airlook-protocol`'s Markdown labels bytes 2–5 as a big-endian "stream_id/frame_id" and treats the size field as big-endian. That reading is wrong; use the otoscope layout.
- **Payload:** baseline JPEG, 640×480, about 15 fps, 16–41 KB per frame ([AIRLOOK_PROTOCOL_ANALYSIS.md L215–224](https://github.com/lockieluke/airlook-protocol/blob/8248e133b82d841c66370078e2493a44eec00909/AIRLOOK_PROTOCOL_ANALYSIS.md?plain=1#L215-L224)) [write-up, consistent with capture]. Rebuild frames by sequence number and declared size, and drop a frame if a chunk is missing ([FrameAssembler.kt L61–112](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/FrameAssembler.kt#L61-L112)) [code].
- **Rotation from the accelerometer:** take Y/Z magnitudes mirrored around 512, `atan(magY/magZ)` with quadrant fixes, plus 180° for the lens mounting. Only update when the standard deviation over 20 samples is above 3 ([RotationFilter.kt L22–52](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/RotationFilter.kt#L22-L52)) [code]. iTiMO firmware uses the same packed 3×10-bit format and the vendor app calls `nativeGetAccelerometer()` per frame ([Endoscope-Hacking README L137–185](https://github.com/raunak51299/Endoscope-Hacking/blob/df96bb78e788599e75a71d4e5943b608bad3ef58/README.md?plain=1#L137-L185)) [code-adjacent].

#### 1.3 Control: UDP 50000

**`0x9999` messages: 24-byte header, little-endian**: `u16 magic 0x9999 | u16 type | u32 cmdSendIndex | u32 arg1 | u32 length | u64 unk`, followed by `length` bytes of data ([spade_msg.py L11–40](https://github.com/SeanPesce/Spade-Web-Viewer/blob/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f/spade_msg.py#L11-L40)) [code]. The reply echoes the magic and type ([XyllaControlClient.kt L18–25, L98–140](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/XyllaControlClient.kt#L18-L25)) [code].

| Type | Name (Spade table) | Notes |
|---|---|---|
| `0x0001` / `0x0002` | ReadStream / EndStream | sent to the video port |
| `0x0003` | StreamChunk | `arg1` = accelerometer |
| `0x1002` | GetRemoteVersion | otoscope reads status at +8 and version at +16 |
| `0x1010` / `0x1011` | SetApParams / ClearApParams | **write: do not use** |
| `0x1014` | SetChannel | write |
| `0x1015` / `0x1016` | GetPWM / SetPWM | PWM probably drives the LED brightness [inferred] |
| `0x1017` | GetBattery | see below |
| `0x1018` | SetSwitchMode | write |
| `0x1019` | SetShutdown | **powers the device off** |
| `0x101a` / `0x101b` | GetSsidList / GetMac | |
| `0x1060` | board info (JSON) | not in Spade's table. Seen in otoscope and the pcap; JSON at offset 32, length at offset 12 ([XyllaControlClient.kt L64–82](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/XyllaControlClient.kt#L64-L82)) |
| `0x2000` | UpdateFirmware | over **TCP 8060**, see 1.5 |

Sources for the table: [spade_msg.py L14–31](https://github.com/SeanPesce/Spade-Web-Viewer/blob/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f/spade_msg.py#L14-L31) [code] and [XyllaControlClient.kt L151–155](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/XyllaControlClient.kt#L151-L155) [code].

**Battery (`0x1017`)**: otoscope reads `percent = u32@16 & 0xFFFF`, and `status = u32@8 >> 16` (bit 0 = cable plugged in, bit 1 = full) ([XyllaControlClient.kt L41–62](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/XyllaControlClient.kt#L41-L62)) [code]. `airlook-protocol` reads `u16@8` as voltage in mV ([AIRLOOK_PROTOCOL_ANALYSIS.md L86–97](https://github.com/lockieluke/airlook-protocol/blob/8248e133b82d841c66370078e2493a44eec00909/AIRLOOK_PROTOCOL_ANALYSIS.md?plain=1#L86-L97)). Pcap reply: `99 99 17 10 e2 04 00 00 | ad 0f 00 05 | … | 5e 00 01 00`. That gives 0x0fad = 4013 (plausibly mV), status 0x0500 (bit 0 clear, so not plugged in), and 0x5e = 94 %. Both readings fit. [capture]

**`SETCMD` / `RETCMD` messages**: `"SETCMD" | u32 cmdSendIndex | u16 type | u16 length | data` ([spade_msg.py L92–110](https://github.com/SeanPesce/Spade-Web-Viewer/blob/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f/spade_msg.py#L92-L110)) [code]. The types are 0x01 ChangeName, 0x02 ChangePassword, 0x03 ClearPassword, 0x04 Reboot, 0x08 ChangeResolution, 0x09 GetResolution and **0x90 GetRemoteKey** (button). The AirLook pcap request `53 45 54 43 4d 44 | e8 04 00 00 | 90 00 | 04 00 | 00 00 00 00` decodes as GetRemoteKey with index 0x04e8 and a 4-byte argument. The camera answers `RETCMD … 90 00 04 00 00000000` [capture]. `airlook-protocol`'s Markdown wrongly calls `0x04e8` "Start Preview" ([L122–133](https://github.com/lockieluke/airlook-protocol/blob/8248e133b82d841c66370078e2493a44eec00909/AIRLOOK_PROTOCOL_ANALYSIS.md?plain=1#L122-L133)). It is the shared message counter. The 0x9999 messages in the same capture use the same counter (`e2 04`, `e4 04`, …). Spade similarly starts its counter at 1234 = 0x04d2 ([spade_mirror.py L231](https://github.com/SeanPesce/Spade-Web-Viewer/blob/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f/spade_mirror.py#L231)) [code].

**Button press**: the physical button is probably reported in the `RETCMD 0x90` data, which was all zeros while nobody pressed it [inferred]. No capture with a press exists.

**Source ports**: AirLook uses a fresh ephemeral source port for every 50000 request [capture]. otoscope opens a new `DatagramSocket` per command and retries 4 times with a 600 ms timeout [code]. Spade uses one persistent socket [code]. Either approach seems to work.

#### 1.4 Keepalive, heartbeat and auto power-off

| What | Port | Interval in AirLook pcap [capture] | Open-source clients [code] |
|---|---|---|---|
| `99 99 01 00` + 20×`00` (start/heartbeat) | UDP 8032 | ~600 ms | otoscope 800 ms; `airlook-protocol` 600 ms ([client.py L63–113](https://github.com/lockieluke/airlook-protocol/blob/8248e133b82d841c66370078e2493a44eec00909/src/client.py#L63-L113)); iTiMO relay 500 ms ([README L145](https://github.com/raunak51299/Endoscope-Hacking/blob/df96bb78e788599e75a71d4e5943b608bad3ef58/README.md?plain=1#L145)); native SDK about 1000 ms [write-up] |
| `0x9999/0x1017` GetBattery | UDP 50000 | ~600–650 ms | otoscope 5 s, described as "doubles as the control-channel keepalive" ([XyllaSession.kt L91–97, L114](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/xylla/XyllaSession.kt#L91-L97)) |
| `SETCMD 0x90` GetRemoteKey | UDP 50000 | ~100–130 ms | Spade sends it once on connect ([spade_mirror.py L255](https://github.com/SeanPesce/Spade-Web-Viewer/blob/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f/spade_mirror.py#L255)) |
| `0x9999/0x1060` board info, `0x1002` version | UDP 50000 | once or a few times at start | otoscope retries every 3 s, up to 10 times |

- Without the 8032 heartbeat "the device stops streaming after exactly 71–73 frames", about 5 s ([AIRLOOK_PROTOCOL_ANALYSIS.md L152–154](https://github.com/lockieluke/airlook-protocol/blob/8248e133b82d841c66370078e2493a44eec00909/AIRLOOK_PROTOCOL_ANALYSIS.md?plain=1#L152-L154)) [write-up].
- **Auto power-off:** no source documents the idle timer or what resets it. The device does have an explicit `SetShutdown` (`0x1019`) [code] and `nativeCmdSendShutdown` [disasm], so the firmware clearly manages power. The safest plan is to start the 8032 heartbeat and the 50000 polls right after the Mac gets its DHCP lease, and keep them running all the time, even when the UI is not showing video [inferred]. Whether a "status-only" mode (50000 polls without video) keeps the device awake has to be tested.

#### 1.5 TCP 8060: firmware update (OTA)

Disassembly of `Java_com_wifiview_nativelibs_NativeLibs_nativeCmdUpdateFirmware` in `libmlcamera-2.5.so` (arm64, from the Nidage APK, file offset `0xc30e8`) shows [disasm]:

```
stat(path); strcpy(info+9, path); info[0]=type; *(u32*)(info+1)=st_size; *(u32*)(info+5)=app_get_crc32(path)
log "get file %s, size %d, crc 0x%08x"
mov  w0, #0x1f7c          ; 8060
orr  w1, wzr, #0x2
bl   open_tcp_cmd_socket   ; TCP connect to camera:8060
hdr = {u16 0x9999, u16 0x2000 (UpdateFirmware), ..., u32 length=201 @+12}
send(hdr(24) + info(201) = 225 bytes)
fopen/fread/send loop     ; stream the firmware file in 128 KiB chunks
net_recv(24 bytes); expect magic 0x9999, type 0x2000   ; ack
```

This is the only use of the immediate 8060 in the library. The only other TCP-related ports are 7060 and 8031, both in the `SelfCamera` constructor [disasm]. `0x2000 = UpdateFirmware` matches Spade's table [code].

**Conclusion:** the user's open TCP 8060 is the OTA listener. That fits with it ignoring an HTTP GET or a bare newline: it waits for a 24-byte `0x9999` binary header. **Never write to it from EarWatch.** The AirLook v3.0 build was not disassembled here. To confirm, look for `open_tcp_cmd_socket` with `#0x1f7c` in its copy of the library (Next steps).

#### 1.6 TCP 7060 ("series 5")

AirLook tries TCP 7060 at start-up, and the Enjoy-866 answers RST each time [capture]. On older MoLink/Depstech borescopes at 192.168.10.123, TCP 7060 carries a `BoundaryS`…`BoundaryE` MJPEG stream where the middle byte of each JPEG is inverted ([mkarr/boroscope_stream_fixer README](https://github.com/mkarr/boroscope_stream_fixer/blob/3fdba59ecb42669c9a0c34c4d1d9c19c409ea334/README.md)) [code-adjacent]. The user's device does not listen on 7060, so this path is irrelevant here.

### 2. MoLink siblings on 192.168.10.123 (same SDK, different port)

- **iTiMO / jetion (app `com.molink.john.itimo`):** UDP 8031 video, UDP 50000 control, same 24-byte header ([ItimoVendor.kt L35–37](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/vendor/ItimoVendor.kt#L35-L37); [Endoscope-Hacking camera.py L13–15](https://github.com/raunak51299/Endoscope-Hacking/blob/df96bb78e788599e75a71d4e5943b608bad3ef58/camera.py#L13-L15)) [code].
- **Axel Glade Spade (app `com.molink.john.spade`), Depstech WF070:** UDP 8030 video with a 51-byte chunk header, UDP 50000 control. Server types are 70 = X7, 71 = M9|X7, 72 = B2, 73 = T5 ([spade_mirror.py L218–227](https://github.com/SeanPesce/Spade-Web-Viewer/blob/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f/spade_mirror.py#L218-L227); [spade_msg.py L66–79](https://github.com/SeanPesce/Spade-Web-Viewer/blob/0e2e6608c1c37468ebb4230a2275d50d9c2fb14f/spade_msg.py#L66-L79)) [code].
- **Nidage "HD WIFI" borescope:** UDP 8031 and 50000, with `SETCMD` ([nidage README L13–15](https://github.com/mentalburden/Nidage-Borescope-Reversing/blob/38e3fed9dcbe88de6a02734cddcf831a84bfccf1/README.md?plain=1#L13-L15)) [write-up].

### 3. i4season / Soulear / Suear (Beken BK7231U, some Taixin TXW816), 192.168.1.1

UDP 10005 (commands, magic `EE FF EE FF`), UDP 10006 (open video, which announces the client's picture port), UDP 10007 (status push). JPEG chunks with a 16- or 28-byte header, accelerometer in the header ([otoscope I4seasonProtocol.kt L29–44](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/i4season/I4seasonProtocol.kt#L29-L44); [wifi-otoscope-viewer suear_mirror.py L50, L821–828](https://github.com/TJRSchmidbauer/wifi-otoscope-viewer/blob/09f83a1f47d0330c3910ccfc1619065248ae8d4c/suear_mirror.py#L821-L828); [EarCam earcam.py L23–26](https://github.com/jduanen/EarCam/blob/f1d2da5cb7680f38ccd213e10d8dbefd50a588ee/earcam.py#L23-L26); [aisee README](https://github.com/pedrodinisf/otoscope-viewer/blob/2408e42f4fc5afdc8fcf36271f5d0b6cf9d61c91/README.md)) [code]. Not our device.

### 4. JEGOAT / EarVision (`softish-`), 192.168.1.1

WPA2 (the passphrase is the BSSID in hex). UDP 61501 video (start `20 01`, keepalive 1 s), UDP 61500 telemetry JSON ([JegoatSession.kt L47–48](https://github.com/rbeilvert/otoscope/blob/0b5b0c9c9d7bd2c81b55a491108db8f47bc82003/app/src/main/kotlin/dev/rubec/otoscope/stream/jegoat/JegoatSession.kt#L47-L48)) [code].

### 5. EarFairy / Cooleer and Appotech AX3268, 192.168.1.1

RTSP `rtsp://<ip>:7070/webcam` (RTP/JPEG), heartbeat `01 01` each second on UDP 7099 (otoscope README L34; [earscope HOW_IT_WORKS.md L51–65](https://github.com/The-Dorkknight/earscope-app/blob/b4849cd7c3484c2cc37716689d81b3ca2b7fb3e5/HOW_IT_WORKS.md?plain=1#L51-L65)) [code].

### 6. NE3 / NE7 (`HNDEC-`, app "SL ylz")

NE3: 192.168.169.1, UDP 8800, start `ef 00 04 00`. NE7: 192.168.1.1, discovery on 58090/46526, video on 44506 ([haxko/NE3-Scope](https://github.com/haxko/NE3-Scope/tree/f1a5642be74c18cb1613b61592f5aff281520055); [earscope HOW_IT_WORKS.md L20–40](https://github.com/The-Dorkknight/earscope-app/blob/b4849cd7c3484c2cc37716689d81b3ca2b7fb3e5/HOW_IT_WORKS.md?plain=1#L20-L40)) [code].

### 7. BEBIRD firmware 2.1.90 (Portronics XLife X0), 192.168.5.1

HTTP MJPEG on 58050 `/live`, UDP 58090 commands, UDP 58098 tilt. It also has an idle power-off timer and a keep-awake switch ([scopy README](https://github.com/AbhiramJayasankar/scopy/blob/e75f8fdecb7e9d56de2dedfdd81639fc012872fd/README.md); [ear_cam.py L12–16](https://github.com/AbhiramJayasankar/scopy/blob/e75f8fdecb7e9d56de2dedfdd81639fc012872fd/ear_cam.py#L12-L16)) [code]. Not our device, despite the "Bebird-style" marketing.

### 8. MaxSee / JoyHonest "JHCMD" microscopes, 192.168.29.1

UDP 20000 commands, UDP 10900 video ([wifi-cam-proxy handover-research.md L45–56](https://github.com/HeikoGr/wifi-cam-proxy/blob/c67341f85878244b8b93ddcd17ec7682de17af84/docs/handover-research.md?plain=1#L45-L56)) [code-adjacent].

---

## Existing open-source projects

| Repo | Lang | Targets (IP / ports) | Supports our device? | Maturity | Licence |
|---|---|---|---|---|---|
| [rbeilvert/otoscope](https://github.com/rbeilvert/otoscope) | Kotlin (Android) | Xylla/Y38 `192.168.0.10` UDP 8032/50000; iTiMO, JEGOAT, EarFairy, Soulear | **Yes**: `AIR-ES-*` = "Y38" (since v0.11, [issue #41](https://github.com/rbeilvert/otoscope/issues/41)) | Most mature. On F-Droid, has tests, tested on real hardware | GPL-3.0+ |
| [alexbrickwedde/otoscope](https://github.com/alexbrickwedde/otoscope) | Kotlin | fork adding `AirlookVendor` (BLE `AIR-ES-`) | Yes (via BLE) | fork | GPL-3.0+ |
| [lockieluke/airlook-protocol](https://github.com/lockieluke/airlook-protocol) | Python (OpenCV) | `192.168.0.10` UDP 8032/50000; **includes AirLook pcap** | **Yes** (Enjoy-866, AIR-Look app) | Single script, AI-written; its docs contain byte-order errors | MIT |
| [The-Dorkknight/earscope-app](https://github.com/The-Dorkknight/earscope-app) | Python stdlib + Android | "Wifiview" `192.168.0.10:8032` (`AIR-ES` listed), plus 11 other families | Listed, "simulator only" | Active, multi-family, has a macOS launcher | PolyForm Noncommercial (not OSS) |
| [SeanPesce/Spade-Web-Viewer](https://github.com/SeanPesce/Spade-Web-Viewer) | Python | MoLink `192.168.10.123` UDP 8030/50000 | Same protocol, different port/header (8030 / 51-byte header) | Working, best command table | GPL-2.0 |
| [raunak51299/Endoscope-Hacking](https://github.com/raunak51299/Endoscope-Hacking) | Python + Kotlin | iTiMO `192.168.10.123` UDP 8031/50000 | Same protocol on port 8031 | Tested, read-only by design | none stated |
| [L3-S/0x09.github.io y38_earjacking](https://github.com/L3-S/0x09.github.io/blob/main/posts/y38_earjacking/index.html) | Python snippet + write-up (FR) | Y38 `AIR-ES…` `192.168.0.10` UDP 8032 | **Yes** (the same Y38 model) | Write-up with Ghidra excerpts | CC BY-SA 4.0 |
| [HeikoGr/wifi-cam-proxy](https://github.com/HeikoGr/wifi-cam-proxy) | C (ESP32) + docs | i4season, MaxSee; Xylla documented but not implemented | No (docs only) | Active | MIT |
| [mentalburden/Nidage-Borescope-Reversing](https://github.com/mentalburden/Nidage-Borescope-Reversing) | notes + APK + flash dump | MoLink UDP 8031/50000 | Related (holds a `libmlcamera-2.5.so` copy) | Notes | none stated |
| [TJRSchmidbauer/wifi-otoscope-viewer](https://github.com/TJRSchmidbauer/wifi-otoscope-viewer), [SeanPesce/Suear-Web-Viewer](https://github.com/SeanPesce/Suear-Web-Viewer), [jduanen/EarCam](https://github.com/jduanen/EarCam), [pedrodinisf/otoscope-viewer](https://github.com/pedrodinisf/otoscope-viewer) | Python | i4season/Beken `192.168.1.1` UDP 10005/10006 | No | Working (the last one is a native macOS Tk viewer) | GPL-2.0 / GPL-2.0 / MIT / MIT |
| [haxko/NE3-Scope](https://github.com/haxko/NE3-Scope) | Python | NE3 `192.168.169.1` | No | Working | WTFPL |
| [AbhiramJayasankar/scopy](https://github.com/AbhiramJayasankar/scopy) | Python | BEBIRD `192.168.5.1` | No | Working | MIT |
| [mkarr/boroscope_stream_fixer](https://github.com/mkarr/boroscope_stream_fixer) | C | Depstech `192.168.10.123` TCP 7060 | No | Working | MIT |

No Swift or Go client for this family turned up. The repos above were found by GitHub code search for `ML_PORT_SERIES3`, `libmlcamera`, `MoView_Mux`, `nativeCmdGetBattery`, `AIR-ES` and `99990100`, plus web search. `nativeCmdGetBattery` and `nativeCmdGetCameraStyle` had no code-search hits.

---

## Gaps / open questions

1. **TCP 8060 in AirLook v3.0** was confirmed in the Nidage build of `libmlcamera-2.5.so`, not in AirLook's own build. The coordinator's v3.0 lib has the same class and file names, so a match is highly likely but not yet verified.
2. **Auto power-off:** the idle timeout and what resets it are unknown. Does the 50000 poll alone keep it on, or is streaming needed?
3. **Button press:** the semantics of `RETCMD 0x90` data are unconfirmed, as is whether a press is also flagged in the video header.
4. **Header byte 3** and **width/height = 0** on some firmware: confirm on the user's unit.
5. **LED / brightness:** `GetPWM`/`SetPWM` (`0x1015`/`0x1016`) and `nativeCmdSendSwitchLamp` exist, but nobody has documented their arguments for this family.
6. **AIR-ES firmware vs Enjoy-866:** the user's `0x1060` JSON (soc, firmware, fw_date) is still unknown. It will settle whether the device is a TX816 / MoLink build.
7. **"ES" meaning** and the actual OEM behind the "AIR-Look" brand: the iOS developer is "志强 童"; the native log tag `JNI_TONY` is probably the same person [inferred].
8. The Elektroda TXW816-810 otoscope teardown ([news4129331](https://www.elektroda.com/news/news4129331.html)) timed out and was not read. A search snippet mentions a "port 5007" service on Taixin hgSDK firmware, which belongs to a different (i4season) family.

---

## Next steps

1. **Read-only first frame grab (this sends packets, so do it only when approved).** Join `AIR-ES-aabbcc`, then:
   - Open one UDP socket and `connect()` it to 192.168.0.10:8032. Send `99 99 01 00` + 20 zero bytes 11 times, then every 600 ms.
   - Receive datagrams, check `buf[0]==0x66`, and rebuild frames using the little-endian fields at offsets 4, 12 and 14. Write the first complete JPEG to disk.
   - In parallel, every ~600 ms send `struct.pack('<HHI', 0x9999, 0x1017, seq) + bytes(16)` to UDP 50000 for battery. Send `0x1060` once to read the board-info JSON and confirm soc, model and firmware.
   - Send nothing to TCP 8060, and send no `SETCMD` or `0x9999` write types (`0x1010`–`0x1019`, `0x2000`).

   Before touching the device, the parser can be developed offline against `airlook-requests.pcap` (3031 video datagrams, 157 frames).
2. **Swift port:** use `NWConnection(host: "192.168.0.10", port: 8032, using: .udp)` for video and a second connection to 50000 for status. Run the keepalive timer as soon as the Wi-Fi association comes up, to beat the auto power-off. On macOS 15+, an app that talks to local-network hosts may need Local Network privacy approval and an `NSLocalNetworkUsageDescription` key ([Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)) [background]. The AP is open and has no internet. Only one client can be connected at a time (`y38-blog`).
3. **Confirm TCP 8060 statically** in the AirLook v3.0 APK. In `lib/arm64-v8a/libmlcamera-2.5.so`, find `nativeCmdUpdateFirmware`, check that it calls `open_tcp_cmd_socket` with immediate `0x1f7c`, and check the `0x2000` header. Also pull `NativeLibs` port constants (`ML_PORT_SERIES3/5`) and the `nativeCmdGetCameraStyle`/`GetLevel` implementations for any extra opcodes.
4. **If behaviour differs, capture the Android app.** Capturing only works while the AirLook app is actively connected and streaming, because the camera powers off otherwise and allows only one client. So capture on the phone itself (e.g. PCAPdroid, which needs no root) or by sniffing over the air with a monitor-mode adapter on the AP's channel. The Mac cannot be associated at the same time.
   - Wireshark display filter: `ip.addr==192.168.0.10 && (udp.port==8032 || udp.port==50000 || tcp.port==8060 || tcp.port==7060)`
   - tcpdump (on a monitor or bridge interface): `tcpdump -i <if> -w airlook.pcap 'host 192.168.0.10 and (udp port 8032 or udp port 50000 or tcp port 8060 or tcp port 7060)'`
   - During the capture: press the button a few times (decodes `RETCMD 0x90`), plug in USB (battery status bits), toggle the LED or brightness in the app (`0x1015`/`0x1016`/`SwitchLamp`), and leave the app idle on the preview for a few minutes (keepalive cadence and power-off behaviour).
