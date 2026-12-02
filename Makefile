PROJECT  := Tlumach.xcodeproj
SCHEME   := Tlumach
CONFIG   ?= Debug
DERIVED  := build
APP      := $(DERIVED)/Build/Products/$(CONFIG)/Tlumach.app
XCB      := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIG) \
            -derivedDataPath $(DERIVED) -destination 'platform=macOS,arch=$(shell uname -m)'

.PHONY: all gen build run test check-strings clean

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

test: $(PROJECT)
	$(XCB) test -quiet

check-strings: build
	python3 -I scripts/check-strings.py

clean:
	rm -rf $(DERIVED) $(PROJECT)
