APP     := LoopbackMic.app
BIN     := .build/release/LoopbackMic
ZIP     := LoopbackMic.zip
PLIST   := $(APP)/Contents/Info.plist

# Version comes from git tags (vX.Y.Z). On a tagged commit it's X.Y.Z; otherwise it's
# the last tag plus -dev+<commit>, or 0.0.0-dev+<commit> before the first tag.
# Override with `make app VERSION=1.2.3`.
GIT_SHA   := $(shell git rev-parse --short HEAD 2>/dev/null || echo unknown)
GIT_TAG   := $(shell git describe --tags --exact-match --match 'v[0-9]*' 2>/dev/null)
LAST_TAG  := $(shell git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null)
ifneq ($(GIT_TAG),)
VERSION   ?= $(patsubst v%,%,$(GIT_TAG))
else ifneq ($(LAST_TAG),)
VERSION   ?= $(patsubst v%,%,$(LAST_TAG))-dev+$(GIT_SHA)
else
VERSION   ?= 0.0.0-dev+$(GIT_SHA)
endif
# Build number: commit count, so it only goes up.
BUILD     ?= $(shell git rev-list --count HEAD 2>/dev/null || echo 1)

.PHONY: app build run clean test test-page zip version icon

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(BIN) $(APP)/Contents/MacOS/LoopbackMic
	cp Resources/Info.plist $(PLIST)
	xcrun actool Resources/AppIcon.icon --compile $(APP)/Contents/Resources \
		--platform macosx --minimum-deployment-target 26.0 --target-device mac \
		--app-icon AppIcon --output-partial-info-plist .build/icon-info.plist \
		--errors --warnings --output-format human-readable-text >/dev/null
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" $(PLIST)
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD)" $(PLIST)
	codesign --force --sign - $(APP)
	@echo "Built $(APP) $(VERSION) ($(BUILD))"

# Zip for a GitHub release. ditto keeps the code signature intact; plain zip can break it.
zip: app
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
	@echo "Created $(ZIP)"

# Regenerate the app icon (light and dark) after changing Tools/make-icon.swift.
icon:
	swift Tools/make-icon.swift Resources/AppIcon.icon

version:
	@echo "$(VERSION) ($(BUILD))"

build:
	swift build -c release

run: app
	open $(APP)

test:
	swift test

test-page:
	@echo "Open http://localhost:8765/capture-test.html in Safari (Ctrl-C to stop)"
	python3 -m http.server 8765 --bind 127.0.0.1 --directory Tools

clean:
	rm -rf .build $(APP) $(ZIP)
