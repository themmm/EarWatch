# EarWatch: build, test and assemble a local, ad-hoc signed .app bundle.

APP := build/EarWatch.app
CONFIG ?= release
BIN := $(shell swift build -c $(CONFIG) --show-bin-path 2>/dev/null)/EarWatch

.PHONY: all build test app run icon clean

all: app

build:
	swift build -c $(CONFIG) --product EarWatch

test:
	swift test

icon: build/AppIcon.icns

# The app icon master is a 1024×1024 PNG (made with Codex; drafts on branch prototype/app-icon).
build/AppIcon.icns: Support/AppIcon.png
	rm -rf build/AppIcon.iconset
	mkdir -p build/AppIcon.iconset
	for size in 16 32 128 256 512; do \
		sips -z $$size $$size $< --out build/AppIcon.iconset/icon_$${size}x$${size}.png </dev/null >/dev/null; \
		sips -z $$((size * 2)) $$((size * 2)) $< --out build/AppIcon.iconset/icon_$${size}x$${size}@2x.png </dev/null >/dev/null; \
	done
	iconutil -c icns build/AppIcon.iconset -o $@

app: build icon
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(BIN) $(APP)/Contents/MacOS/EarWatch
	cp Support/Info.plist $(APP)/Contents/Info.plist
	cp build/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --sign - $(APP)
	@echo "Built $(APP)"

run: app
	open $(APP)

clean:
	rm -rf build .build
