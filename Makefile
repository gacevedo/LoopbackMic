APP     := LoopbackMic.app
BIN     := .build/release/LoopbackMic

.PHONY: app build run clean test test-page

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp $(BIN) $(APP)/Contents/MacOS/LoopbackMic
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	codesign --force --sign - $(APP)
	@echo "Built $(APP)"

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
	rm -rf .build $(APP)
