PROJECT  := Tlumach.xcodeproj
SCHEME   := Tlumach
CONFIG   ?= Debug
DERIVED  := build
APP      := $(DERIVED)/Build/Products/$(CONFIG)/Tlumach.app
INSTALL_DIR ?= /Applications
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
XCB      := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIG) \
            -derivedDataPath $(DERIVED) -destination 'platform=macOS,arch=$(shell uname -m)'

.PHONY: all gen build run install uninstall release dmg test check-strings clean

all: build

Configs/Signing.xcconfig:
	@echo "Configs/Signing.xcconfig is missing: copy Configs/Signing.example.xcconfig and set DEVELOPMENT_TEAM" >&2
	@exit 1

$(PROJECT): project.yml Configs/Signing.xcconfig
	xcodegen generate

gen: Configs/Signing.xcconfig
	xcodegen generate

build: $(PROJECT)
	$(XCB) build -quiet

run: build
	@pkill -x Tlumach || true
	@while pgrep -x Tlumach >/dev/null; do sleep 0.1; done
	@open "$(APP)" 2>/dev/null || (sleep 1 && open "$(APP)")

# Release build into $(INSTALL_DIR), replacing and relaunching a running copy.
# Build products are dropped from Launch Services so Services and "Open With"
# list only the installed app.
install:
	$(MAKE) build CONFIG=Release
	@pkill -x Tlumach || true
	@while pgrep -x Tlumach >/dev/null; do sleep 0.1; done
	rm -rf "$(INSTALL_DIR)/Tlumach.app"
	ditto "$(DERIVED)/Build/Products/Release/Tlumach.app" "$(INSTALL_DIR)/Tlumach.app"
	@for app in $(DERIVED)/Build/Products/*/Tlumach.app; do $(LSREGISTER) -u "$$PWD/$$app" 2>/dev/null || true; done
	@$(LSREGISTER) -f "$(INSTALL_DIR)/Tlumach.app"
	@/System/Library/CoreServices/pbs -update
	open "$(INSTALL_DIR)/Tlumach.app"
	@echo "Installed $(INSTALL_DIR)/Tlumach.app"

# Publish a release: DMG, tag, GitHub release, cask (scripts/release.sh).
release:
	scripts/release.sh

# Only build the DMG into build/.
dmg:
	scripts/release.sh --dry-run

uninstall:
	@pkill -x Tlumach || true
	@$(LSREGISTER) -u "$(INSTALL_DIR)/Tlumach.app" 2>/dev/null || true
	rm -rf "$(INSTALL_DIR)/Tlumach.app"
	@/System/Library/CoreServices/pbs -update

test: $(PROJECT)
	$(XCB) test -quiet

check-strings: build
	python3 -I scripts/check-strings.py

clean:
	rm -rf $(DERIVED) $(PROJECT)
