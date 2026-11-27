# Prototype: app icon (throwaway)

Question: what should EarWatch's app icon look like? It replaces the icon that used to be drawn in code (stylised ear with a lens ring).

How:
- Codex (codex-cli 0.169, image generation) got `prompt-round1.md` and made six radically different concepts: `concept-1…6.png`, described in `concepts.md`.
- The constraints: no text, readable at 16 px, macOS icon grid, not cartoonish, no vendor or medical look.
- `Entwuerfe.png` is the comparison sheet: each concept large, plus 32/16 px on dark and light. It was made with `icon-sheet.swift`.

Verdict: **concept 5, "Canal Relief"** (a matte ceramic ear canal spiralling toward a pinpoint of light).
- Codex refined it with `prompt-round2.md` into `final.png`: same motif, placed on Apple's grid (824 px body, 100 px margins), with more contrast in the ridges and a warmer light point.
- `comparison-concept5-vs-final.png` compares it with the concept.

On main, the final icon is `Support/AppIcon.png`, and the Makefile builds `AppIcon.icns` from it.
