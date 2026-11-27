---
status: accepted
---

# EarWatch sends no commands that alter the ear camera

For now EarWatch only sends stream start/stop (UDP 8032) and read-only status queries (battery, camera button poll on UDP 50000). It never writes to TCP 8060 (firmware update socket), and never sends shutdown, reboot, reset, password, WiFi name/channel, resolution, LED/PWM or calibration commands, even though the vendor library supports them (see `docs/research/airlook-protocol-re.md`). A malformed write to these could brick the ear camera, which we cannot recover. Adding any such command later is a deliberate decision that should supersede this ADR, not a quiet feature addition; LED brightness is the first expected candidate.
