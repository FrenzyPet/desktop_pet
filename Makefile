.PHONY: build run app dmg test format clean

APP := dist/DesktopPet.app
APP_BUILD := .build

build:
	swift build

run:
	swift run DesktopPet

app:
	swift build -c release --product DesktopPet --scratch-path $(APP_BUILD) $(APP_FLAGS)
	mkdir -p "$(APP)/Contents/MacOS"
	cp Packaging/Info.plist "$(APP)/Contents/"
	install -m 755 $(APP_BUILD)/release/DesktopPet "$(APP)/Contents/MacOS/"
	ditto $(APP_BUILD)/release/DesktopPet_DesktopPet.bundle "$(APP)/Contents/Resources/DesktopPet_DesktopPet.bundle"
	cp Packaging/AppIcon.icns "$(APP)/Contents/Resources/"
	codesign --force --sign - "$(APP)"
	codesign --verify --strict "$(APP)"
	# Обновляем дату пакета, чтобы macOS перечитала иконку при повторной сборке.
	touch "$(APP)"

# Установщик для друга, без отладки. Собираем в новой папке: в dist могли остаться ресурсы,
# удалённые из проекта. Каталог сборки свой, чтобы флаги не сбрасывали кэш `make app`.
# `-S` убирает из программы отладочную карту с путями к исходникам на этом Mac.
# shortcut: hdiutil устарел, но `diskutil image create from` теряет .DS_Store с раскладкой окна.
# Когда hdiutil уберут из macOS, копировать файлы в пустой образ из `diskutil image create blank`.
dmg:
	mkdir -p dist
	dir=$$(mktemp -d) && trap 'rm -rf "$$dir"' EXIT && chmod 755 "$$dir" && \
	$(MAKE) app APP="$$dir/Seneca.app" APP_BUILD=.build/distribution \
		APP_FLAGS="-Xswiftc -DDISTRIBUTION -Xlinker -S" && \
	ln -s /Applications "$$dir/Программы" && \
	mkdir "$$dir/.background" && cp Packaging/dmg/background.tiff "$$dir/.background/" && \
	cp Packaging/dmg/DS_Store "$$dir/.DS_Store" && \
	version=$$(plutil -extract CFBundleShortVersionString raw Packaging/Info.plist) && \
	hdiutil create -srcfolder "$$dir" -volname Seneca -fs APFS -format UDZO -ov \
		"dist/Seneca-$$version.dmg"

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
