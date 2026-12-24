# Set BUILD_DIR to keep builds apart, such as BUILD_DIR=/some/folder make check
BUILD_DIR ?= build
BUILD := $(abspath $(BUILD_DIR))
APP := $(BUILD)/DerivedData/Build/Products/Debug/Goatola.app
PACKAGES := $(patsubst %/Package.swift,%,$(wildcard Packages/*/Package.swift Tools/*/Package.swift))

.PHONY: check run app app-test project test signing $(PACKAGES)

check: app app-test test
	@if [ -f mcp/check.sh ]; then sh mcp/check.sh; fi
	@echo "make check passed"

run: app
	@scripts/run.sh "$(APP)"

project:
	@xcodegen generate --quiet

app: project
	@echo "Building Goatola"
	@identity=$$(scripts/signing.sh) && xcodebuild -quiet \
		-project Goatola.xcodeproj -scheme Goatola -configuration Debug \
		-destination "platform=macOS,arch=arm64" -derivedDataPath "$(BUILD)/DerivedData" \
		CODE_SIGN_IDENTITY="$$identity" CODE_SIGN_STYLE=Manual build

app-test: project
	@echo "Testing App/Shared"
	@identity=$$(scripts/signing.sh) && xcodebuild -quiet \
		-project Goatola.xcodeproj -scheme Goatola -configuration Debug \
		-destination "platform=macOS,arch=arm64" -derivedDataPath "$(BUILD)/DerivedData" \
		CODE_SIGN_IDENTITY="$$identity" CODE_SIGN_STYLE=Manual test

test: $(PACKAGES)

$(PACKAGES):
	@echo "Testing $@"
	@swift test --quiet --package-path $@ --scratch-path "$(BUILD)/packages/$(notdir $@)"

signing:
	@if [ "$$(scripts/signing.sh 2>/dev/null)" = "-" ]; then \
		echo "No Apple Development certificate yet."; \
		echo "1. Open Xcode, then Settings, then Apple Accounts. Add your Apple Account. The free one is fine."; \
		echo "2. Select your Personal Team, choose Manage Certificates, click + and pick Apple Development."; \
		echo "3. Run make signing again."; \
	else \
		echo "Builds are signed with:"; \
		security find-identity -v -p codesigning | grep '"Apple Development' | head -1; \
	fi
