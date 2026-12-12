.PHONY: build run app test format clean

APP := dist/DesktopPet.app

build:
	swift build

run:
	swift run DesktopPet

app:
	swift build -c release --product DesktopPet
	mkdir -p "$(APP)/Contents/MacOS"
	cp Packaging/Info.plist "$(APP)/Contents/"
	install -m 755 .build/release/DesktopPet "$(APP)/Contents/MacOS/"
	codesign --force --sign - "$(APP)"
	codesign --verify --strict "$(APP)"

# Без полного Xcode SwiftPM не находит макро-плагин Swift Testing сам — подсказываем путь.
TESTING_PLUGINS := $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing

test:
	swift test -Xswiftc -plugin-path -Xswiftc $(TESTING_PLUGINS)

format:
	swift format --in-place --recursive Sources Tests Package.swift

clean:
	swift package clean
	rm -rf dist/DesktopPet.app
