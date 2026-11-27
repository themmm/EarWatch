# AIR-Look 3.0 protocol: checked against libmlcamera-2.5.so

Scope: we checked the protocol already described in open source (see `wifi-ear-camera-protocol.md`) against the ARM64 native library of AIR-Look 3.0 (`lib/arm64-v8a/libmlcamera-2.5.so`, package `com.wifiview.nativelibs`). This is static analysis only. No packets were sent.
Addresses refer to the `.so`, or to `classes6.dex` where noted.

Each finding is labelled:

- **Confirmed**: read directly from the disassembly or bytecode.
- **Inferred**: a reasoned conclusion that has not been checked against the device.
- **Contradicted**: the binary disagrees with the open-source write-up.

## TL;DR

| Fact from the write-up | Verdict |
|---|---|
| Video over UDP, device port 8032 | **Confirmed.** The Java code calls `nativeStartPreviewOpcom(cam, 7060, 8032)`. |
| Start command `99 99 01 00` + 20 zero bytes | **Confirmed.** The library sends each command as a burst of 11 copies. |
| Keepalive re-sent about every 600 ms | **Contradicted for this lib.** The library re-sends every 1001 ms or more, in practice about 1.0 to 1.3 s. |
| 24-byte header: magic 0x66, type, total size (LE), sequence, length | **Confirmed.** Full layout below. Chunk types are 1 = first, 3 = middle, 2 = last. |
| Accelerometer in header bytes 16 to 19 | **Confirmed** (raw little-endian u32). The 3 × 10-bit split happens in Java and is not visible natively. |
| Control over UDP 50000 with 24-byte `0x9999` messages, battery = 0x1017 | **Confirmed.** Also found: ResetEncryption = 0x1064. |
| TCP 8060 only for firmware update | Consistent. The video readers use TCP 7060 and UDP 8032. |
| Stream encryption | **Not active on the 0x66 path.** There is no byte inversion there, and the stream password is stored but never read. |

## (a) Ports and start bytes

**Confirmed. Which reader the app starts.** `classes6.dex` at 0x1b7094 contains:

```
const/16 v2, 0x1b94   ; 7060
const/16 v3, 0x1f60   ; 8032
invoke-static {v0..v3}, NativeLibs.nativeStartPreviewOpcom(JII)Z   ; method 0x197c
```

The plain `nativeStartPreview` is not declared in any dex. Native `startPreview` (c9ea4) passes NULL thread arguments and is effectively dead code.

**Confirmed. `startPreviewOpcom(tcpPort=7060, udpPort=8032)`** (c9f38) stores the ports in `this+0x80b8` and `this+0x80bc`. It then starts all three readers in parallel:

| Reader | Start | What it does |
|---|---|---|
| `read_buffer_thread` → `do_read_buffer` | c9f84 | TCP connect to `ip:7060`. Framing is `BoundaryS`…`BoundaryE`, or raw FFD8…FFD9. Retries every 0.1 s, or 0.5 s after a connect failure. |
| `read_udp_stream_thread` → `do_read_udp_stream` | c9fd8 | UDP to `ip:8032`. |
| `read_rtsp_stream` → `do_read_rtsp` | ca02c | FFmpeg reading `rtsp://192.168.1.1:7070/webcam/` (string at 0x3a5902). |

- **Inferred:** on our device only the UDP reader can succeed, because TCP 7060 and RTSP 7070 are closed.
- If no ports are passed, the constructor defaults are 7060 and 8031 (rodata 0x3a5730, stored at c7f84/c7f9c). The app overrides 8031 with 8032.

**Confirmed. UDP socket setup.** `udp_open_socket` (cbc20) works like this:

- It creates an `AF_INET`/`SOCK_DGRAM` socket and never calls `bind`, so the local port is ephemeral.
- The destination is `inet_addr(this+0x41)`, which is the IP string from `nativeCreateCamera` → `setIpAddr`, on port 8032.
- It sets `SO_RCVTIMEO` = 200 ms and `SO_SNDTIMEO` = 100 ms (rodata 0x3a4e00 and 0x3a61a0).

**Confirmed. Start and stop bytes.** `do_send_cmd(sock, cmd)` (c8a40) does the following:

- It accepts only cmd 1 or 2.
- It builds 24 bytes: `strh 0x9999 @0`, `strh cmd @2`, and zeros elsewhere.
- It sends the packet **11 times back-to-back** (c8a98 to c8b38).

| Command | Bytes |
|---|---|
| Start / keepalive | `99 99 01 00` + 20 × `00` |
| Stop | `99 99 02 00` + 20 × `00`, sent at reader exit (c98cc) |

**Confirmed. Control channel.** For example, `sendGetBattery` (c2fd8) works like this:

- It opens a UDP socket to `ip:50000` (`mov w1,#0xc350` at c300c).
- It sends 24 bytes: u16 `0x9999`, u16 cmd = `0x1017`, u32 seq (global `cmdSendIndex`, pre-incremented), then 16 zero bytes.
- It accepts a reply whose first 4 bytes match the request, with up to 4 attempts at the 200 ms receive timeout.
- The battery value is the u32 at reply offset 8 (c3204).
- `sendResetEncryption` (c1f84) is the same, with cmd `0x1064`.

## (b) Video header (0x66 path) and accelerometer

**Confirmed.** In `do_read_udp_stream` (c8bb0) each `recvfrom` reads up to 4296 bytes into `p`. If `p[0] == 0x66` (c8d8c), the 24-byte header below applies. All fields are little-endian.

| Off | Size | Field | Evidence |
|---|---|---|---|
| 0 | u8 | magic `0x66` | c8d8c |
| 1 | u8 | chunk type: 1 = first, 3 = middle, 2 = last | c8d98 to c8db4 |
| 2 | u8 | frame/format type, stored in `this+0x8` and returned as `video_format` by `nativeGetVideoFormat` | c9048, c9070, c77a8 |
| 3 | u8 | frame sequence id (all chunks of a frame must match) | c8dbc, c8ff4, c90fc |
| 4 | u32 | total frame length (checked when the last chunk arrives) | c9030 to c903c |
| 8 | u16 | width, stored in `this+0xc` (`video_width`) | c9078, c9088 |
| 10 | u16 | height, stored in `this+0x10` (`video_height`) | c907c, c9088 |
| 12 | u16 | chunk index: first = 0, then +1 each chunk | c9008, c9120 |
| 14 | u16 | payload length of this chunk | c8db8, c901c, c9134 |
| 16 | u32 | accelerometer word, stored in `this+0x18` | c906c, c9074 |
| 20 | u32 | stored in `frame->ts` (timestamp or counter) | c9058, c9060 |
| 24 | … | payload | `p+0x18` at c8dc0 |

**Reassembly rules** (confirmed):

- Type 1 resets the buffer, copies the payload and records the sequence id.
- Type 3 must have the same sequence id and index = previous + 1. The accumulated size must stay ≤ 0xF0001. Any break discards the frame.
- Type 2 must have the same sequence id and index = previous + 1. It appends the payload and then requires the accumulated size to equal the u32 at offset 4.
- Only after that is the frame pushed to the queue. The queue is flushed when it holds 2 or more frames and the new frame's type ≠ 3.
- There are no ACKs or resend requests.

**Accelerometer.** `nativeGetAccelerometer` (c75dc) is just `return cam->field_0x18`, the raw u32 from header bytes 16 to 19. The native code does no bit unpacking. The 3 × 10-bit layout claimed by the write-up has to happen in Java (`classes6.dex`, wrapper call at 0x1b711c), and we did not trace it. **Unverified natively.**

**Not the 0x66 path, for reference.** `do_read_udp_stream` also handles two other packet formats:

- **8-byte header, triggered by 1472-byte packets** (c8e10). The layout is `[0] seq`, `[1] last flag`, `[2] chunk count`, `[3..6] accelerometer`. The resolution is hard-coded to 1280×720.
- **51-byte header, triggered by packet sizes 1439, 1441, 2951 or 4096** (c8f34). It uses two reassembly slots with a received-chunk bitmap and logs `"warn repeat data."`.

This device should not use either. **Inferred:** a tcpdump showing `0x66` as the first byte settles it.

## (c) Encryption / stream password

- **Confirmed: there is no obfuscation on the 0x66 path.** The code between c8d88 and c90f0 does nothing to the payload except copy it. The payload should be a plain JPEG. **Inferred:** check for an `FF D8` start and `FF D9` end. `nativeGetFrameBuffer` (c7514) passes the raw bytes to Java.
- **Confirmed: obfuscation exists only on the other paths**, and it is a fixed transform, not a keyed cipher:
  - **51-byte UDP path.** Unless the u32 at header offset 0x10 equals `0x22`, one byte is inverted: `data[encode_index(hdr_u32@0x2f, size)] ^= 0xFF` (c9540 to c9564). `encode_index` (cbee8) is `t = ((a ^ n) + n + (~n & 1)) ^ n; return t % n`.
  - **TCP `BoundaryS` path.** `decode_one_frame` (c8190 to c81a0) inverts `jpeg[len/2]` when header byte 1 is 0.
- **Confirmed: `nativeSetStreamPasswd`** (c781c) only does `strcpy(cam+0x20, pw)`. Nothing in `SelfCamera` reads `+0x20`. `stream_pass_ok` (`+0x1c`) is only zeroed in the constructor (c7fa8) and read by `nativeGetVideoFormat` (c778c), so it is always 0.
- **Confirmed: `nativeResetEncryption`** (c5d78) only sends control cmd `0x1064` to UDP 50000.
- **Confirmed: AIR-Look 3.0 never calls either one.** Neither `nativeSetStreamPasswd` nor `nativeResetEncryption` appears as a string in any of the 7 dex files, so the Java side does not declare them.

## (d) Keepalive and timeouts

- **Confirmed:**
  - At start, one burst of 11 × `99 99 01 00 …` is sent (c8c70).
  - In the receive loop, the burst is re-sent whenever `now - last >= 1001 ms` (c8d08 to c8d28: `cmp x8,#0x3e9; b.lt`).
  - The check runs once per loop iteration, and `recvfrom` blocks for at most 200 ms. A failed receive adds a 100 ms `usleep` (c8de4).
  - So the effective interval is 1.0 to about 1.3 s, with 11 packets per burst.
- **Contradiction:** the write-up says "about every 600 ms". That may come from a different app version. Either interval is probably fine, but sending every 500 to 1000 ms is safe.
- **Confirmed:**
  - There is no other heartbeat on the video socket. The control port 50000 is used only on demand: battery, key and so on, each from a fresh socket.
  - On stop, the thread sends a burst of 11 × `99 99 02 00 …` and closes the socket (c98cc to c98dc).
- **Inferred:** the device's power-off-when-idle timer is probably fed by these `0x9999/1` packets. We have not seen what timeout the device uses.

## Open checks on the live device

These are for later, when we are allowed to send packets:

1. Run `tcpdump -i en0 udp and host 192.168.0.10`. Expect the client to send bursts of 24-byte packets to :8032 about every 1 s, and the device to reply to the client's ephemeral port with packets starting `66 01 …`, `66 03 …`, `66 02 …`.
2. Check whether the payload starts with `FF D8` (plain JPEG), and what values header byte 2 (format) and bytes 8 to 11 (width and height) take.
3. Check how the accelerometer u32 (bytes 16 to 19) changes when the device is tilted, to confirm the 3 × 10-bit split.

## Live checks (2026-11-27, EarWatch implementation)

Checked against the user's ear camera (`AIR-ES-…`, 192.168.0.10) with only the commands ADR 0001 allows: stream start/keepalive/stop, battery query, camera button poll. Recordings were made with a small Python client; a 3 s excerpt is the test fixture `Tests/EarWatchCoreTests/Fixtures/ear-camera-traffic.bin`.

- **Video.** Only the `0x66` path appears. About 16 fps. Header byte 2 (format) is always 1 and byte 3 counts frames (wraps at 255). **Width and height (bytes 8–11) are 0** on this firmware, so the size must come from the JPEG (640×480). Bytes 20–23 are always 0. Payloads start with `FF D8`; some frames carry trailing zero padding after `FF D9`. A keepalive every 500 ms (plus the 11× burst at start) keeps the stream running.
- **Accelerometer.** The three 10-bit fields are **signed two's complement**, about 256 counts per g. `x` = bits 0–9, `y` = bits 10–19, `z` = bits 20–29. At rest on the table: (180, 184, −56), magnitude ≈ 260. `z` runs along the probe; turning the ear camera about the probe moves gravity within x/y. Bits 30–31 are always 0.
- **Rotation direction.** With `s = atan2(x, y)`: when `s` grows, the picture's content turns **clockwise** on screen by about the same angle. So the live view must turn counter-clockwise by `s − upright` to keep "up" up. Checked on two frame pairs with printed text and confirmed with the EarWatch renderer and live by the user.
- **Battery (`0x1017`).** Reply is 88 bytes. u16 @8 = 3771 (mV), u16 @10 = status `0x0500`, **u16 @16 = 67 (%)**, a slightly noisy percentage-like value at @24. EarWatch shows u16 @16. (The disassembly's "value at offset 8" is the voltage.)
- **Camera button (`SETCMD 0x90`).** The reply is 20 bytes: `RETCMD`, u32 sequence, `90 00`, `04 00`, 4 data bytes, 2 zero bytes. **The data stayed zero through every capture, including while the camera button was pressed**, and nothing in the video headers or battery replies changed either. So this firmware does not report the camera button through GetRemoteKey polling, or reports it in a way not yet found. EarWatch keeps polling and treats non-zero data as a press, which fails silently (no photo) on this ear camera.
- **Power.** With continuous keepalive and polling the ear camera stayed on for minutes. Once the client stopped, it powered itself off within a few minutes. What exactly resets the idle timer is still unknown.
