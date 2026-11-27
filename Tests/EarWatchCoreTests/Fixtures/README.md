# Test fixtures

`ear-camera-traffic.bin`: 3 s of real traffic received from the ear camera (2026-11-27), while it pointed at a printed label and was turned about its probe axis. It holds video chunks from UDP 8032, plus battery and camera button replies from UDP 50000.

Format: repeated records, little-endian.

| Field | Type | Meaning |
|---|---|---|
| channel | u8 | 0 = video (8032), 1 = control (50000) |
| time | u32 | milliseconds since the start of the excerpt |
| length | u16 | datagram length |
| bytes | … | the datagram as received |

The excerpt starts in the middle of a frame (frame 89). It holds 48 complete frames (ids 92…140), and every battery reply reads 67 %. The expected values in the tests were computed with an independent Python reassembler, not with the Swift code under test.
