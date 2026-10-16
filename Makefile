# slot-reminder-ios — commands are described in README.md, the rules in CLAUDE.md.

SCHEME      := SlotRemind
PROJECT     := SlotRemind.xcodeproj
DERIVED     := DerivedData
RESULTS     := TestResults.xcresult
PACKAGE     := Packages/APIClient
# Narrow-screen check: DESTINATION='platform=iOS Simulator,name=iPhone SE (3rd generation)' make test
DESTINATION ?= platform=iOS Simulator,name=iPhone 16

# -skipPackagePluginValidation: the swift-openapi-generator build plugin otherwise has to be trusted in the Xcode UI.
XCODEBUILD := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination '$(DESTINATION)' \
	-derivedDataPath $(DERIVED) -skipPackagePluginValidation -quiet

LINT_PATHS := SlotRemind SlotRemindWidget SlotRemindTests SlotRemindUITests $(PACKAGE)/Package.swift $(PACKAGE)/Sources $(PACKAGE)/Tests

.PHONY: spec generate build test lint format clean

## spec: copy ../server/api/openapi.yaml into the APIClient package and record the server commit
spec:
	scripts/sync-spec.sh

## generate: project.yml → SlotRemind.xcodeproj (generated, not committed)
generate:
	xcodegen generate --spec project.yml

$(PROJECT)/project.pbxproj: project.yml
	xcodegen generate --spec project.yml

## build: Debug build for the simulator
build: $(PROJECT)/project.pbxproj
	$(XCODEBUILD) -configuration Debug build

## test: unit tests (Swift Testing), APIClient package tests and the UI smoke test on the simulator
test: $(PROJECT)/project.pbxproj
	rm -rf $(RESULTS)
	$(XCODEBUILD) -configuration Debug -resultBundlePath $(RESULTS) test

## lint: swift-format in lint mode plus the design rules a grep can check (docs/design.md §8.2) — in the app and in the
## widget — and the main-actor rule for system delegates (docs/app-ios.md §5.3); findings fail the build. `make format`
## rewrites in place
lint:
	swift format lint --strict --recursive $(LINT_PATHS)
	scripts/check-design.sh
	scripts/check-design.sh SlotRemindWidget
	scripts/check-isolation.sh

format:
	swift format --in-place --recursive $(LINT_PATHS)

clean:
	rm -rf $(DERIVED) $(PROJECT) $(RESULTS) $(PACKAGE)/.build
