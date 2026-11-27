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

build/AppIcon.icns: scripts/make-icon.swift
	rm -rf build/AppIcon.iconset
	mkdir -p build
	swift scripts/make-icon.swift build/AppIcon.iconset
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
