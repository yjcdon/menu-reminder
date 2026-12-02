APP := build/Menu Reminder.app
empty :=
space := $(empty) $(empty)
BIN := $(subst $(space),\ ,$(APP))/Contents/MacOS/MenuReminder
SOURCES := $(wildcard Sources/*.swift)
SWIFT := xcrun swiftc -swift-version 6 -parse-as-library -target arm64-apple-macosx15.0
SIGN_IDENTITY := $(shell security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/{print $$2; exit}')
CODE_SIGN_IDENTITY := $(if $(SIGN_IDENTITY),$(SIGN_IDENTITY),-)

.PHONY: app test
app: $(BIN)
	codesign --verify --strict "$(APP)"

.DELETE_ON_ERROR:
$(BIN): $(SOURCES) Info.plist Resources/AppIcon.icns Makefile
	@test ! -L "$(APP)" || { echo "构建目录中的应用必须是独立目录"; exit 1; }
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	$(SWIFT) -O $(SOURCES) -o "$@"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	cp Info.plist "$(APP)/Contents/Info.plist"
	codesign --force --sign "$(CODE_SIGN_IDENTITY)" "$(APP)"

test: build/CycleTests
	./build/CycleTests

build/CycleTests: Sources/ReminderCycle.swift Tests/CycleTests.swift Makefile
	mkdir -p build
	$(SWIFT) Sources/ReminderCycle.swift Tests/CycleTests.swift -o "$@"
