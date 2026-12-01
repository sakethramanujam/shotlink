APP_NAME    := ShotLink
BUNDLE_ID   := com.shotlink.app
BUILD_DIR   := .build
APP_DIR     := $(BUILD_DIR)/$(APP_NAME).app

.PHONY: all build bundle sign run install clean

all: bundle

build:
	swift build -c release --arch arm64 --arch x86_64

bundle: build
	rm -rf "$(APP_DIR)"
	mkdir -p "$(APP_DIR)/Contents/MacOS" "$(APP_DIR)/Contents/Resources"
	@BINARY=""; \
	for p in "$(BUILD_DIR)/out/Products/Release/$(APP_NAME)" \
	         "$(BUILD_DIR)/apple/Products/Release/$(APP_NAME)" \
	         "$(BUILD_DIR)/release/$(APP_NAME)"; do \
		if [ -f "$$p" ]; then BINARY="$$p"; break; fi; \
	done; \
	if [ -z "$$BINARY" ]; then echo "error: built binary not found"; exit 1; fi; \
	cp "$$BINARY" "$(APP_DIR)/Contents/MacOS/$(APP_NAME)"
	cp Resources/Info.plist "$(APP_DIR)/Contents/Info.plist"
	codesign --force --sign - --identifier $(BUNDLE_ID) "$(APP_DIR)"
	@echo "Built $(APP_DIR)"

run: bundle
	open "$(APP_DIR)"

install: bundle
	cp -R "$(APP_DIR)" /Applications/$(APP_NAME).app
	@echo "Installed to /Applications/$(APP_NAME).app"

clean:
	rm -rf "$(BUILD_DIR)"
