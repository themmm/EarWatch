# EarWatch

A macOS app for viewing, photographing and recording the live picture of a WiFi ear camera, replacing the vendor's Android app.

## Language

### Hardware

**Ear camera**:
The handheld WiFi otoscope/ear-cleaning device (sold as "AIR-ES"/Y38, vendor app AIR-Look) that opens its own WiFi network and streams video.
_Avoid_: Otoscope, scope, endoscope, device (when the ear camera is meant)

**Camera button**:
The physical push button on the ear camera.
_Avoid_: Remote key, trigger

### Viewing

**Live view**:
The continuously updating picture from the ear camera shown in the app.
_Avoid_: Preview, stream (in UI language), feed

**Auto-rotation**:
Turning the live view so that "up" in the picture stays up, based on the ear camera's own orientation sensor.
_Avoid_: Gyro, stabilisation

**Rotation lock**:
The state in which auto-rotation is suspended and the live view keeps its current angle.
_Avoid_: Freeze (a frozen picture is a different thing)

**Field of view**:
The round area in which the live view is shown; it always lies entirely inside the ear camera's picture, so it never shows anything that isn't real picture.
_Avoid_: Viewport, mask, circle

**Upright reference**:
The ear camera orientation the user has declared as "picture is upright"; auto-rotation measures from it.
_Avoid_: Calibration, zero point

**Manual rotation**:
An extra angle the user adds by hand on top of auto-rotation; "reset rotation" sets it back to zero.
_Avoid_: Offset, trim

**Adjustments**:
Viewer-side changes to the live view that do not touch the ear camera: zoom, mirroring and auto enhance.
_Avoid_: Filters, settings, camera settings

**Auto enhance**:
The adjustment that automatically corrects the live view's tone and colour; on or off, no manual levels. Replaced manual brightness and contrast, which made the picture look washed out or crushed.
_Avoid_: Auto-correct, auto levels, brightness/contrast

### Captures

**Photo**:
A single still image saved from the live view.
_Avoid_: Snapshot, screenshot, picture

**Recording**:
A video saved from the live view between a start and a stop.
_Avoid_: Video (ambiguous with the live view), clip, capture

**Capture**:
Either a photo or a recording.

**As shown**:
The default way captures are saved: exactly as the live view looks, with rotation, adjustments and the round field of view applied.
_Avoid_: Processed, WYSIWYG

**Original**:
The alternative way captures are saved: the ear camera's unaltered picture.
_Avoid_: Raw (the camera's data is already JPEG), unprocessed
