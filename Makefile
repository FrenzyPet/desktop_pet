.PHONY: build run app zip test format clean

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
	ditto .build/release/DesktopPet_DesktopPet.bundle "$(APP)/Contents/Resources/DesktopPet_DesktopPet.bundle"
	cp Packaging/AppIcon.icns "$(APP)/Contents/Resources/"
	codesign --force --sign - "$(APP)"
	codesign --verify --strict "$(APP)"
	# Обновляем дату пакета, чтобы macOS перечитала иконку при повторной сборке.
	touch "$(APP)"

# Архив для друга. Собираем в новой папке: в dist могли остаться ресурсы, удалённые из проекта.
# Расширенные атрибуты не берём, чтобы распаковка не добавила в пакет файлы `._*`.
zip:
	mkdir -p dist
	dir=$$(mktemp -d) && $(MAKE) app APP="$$dir/DesktopPet.app" && \
	version=$$(plutil -extract CFBundleShortVersionString raw Packaging/Info.plist) && \
	ditto -c -k --keepParent --norsrc --noextattr --noqtn \
		"$$dir/DesktopPet.app" "dist/DesktopPet-$$version.zip"

# Без полного Xcode SwiftPM не находит макро-плагин Swift Testing сам — подсказываем путь.
TESTING_PLUGINS := $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing

# Часть тестов: make test ARGS="--filter PetCoreTests"
test:
	swift test $(ARGS) -Xswiftc -plugin-path -Xswiftc $(TESTING_PLUGINS)

format:
	swift format --in-place --recursive Sources Tests Package.swift

clean:
	swift package clean
	rm -rf dist/DesktopPet.app
