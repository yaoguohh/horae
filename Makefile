BIN := $(HOME)/.local/bin/horae
PLIST := $(HOME)/Library/LaunchAgents/com.user.horae.plist
UID := $(shell id -u)

# 构建产物放入 .noindex 目录: Spotlight/LaunchServices 不索引以 .noindex 结尾的目录,
# 否则仓库内这份 bundle 会和已安装的 ~/Applications/Horae.app 同时出现在 Launchpad(两个图标)。
APP_DIR := app
APP_BUNDLE := $(APP_DIR)/build.noindex/Horae.app
APP_DEST := $(HOME)/Applications/Horae.app
DMG := dist/Horae.dmg

.PHONY: build test app-test vet fmt lint check install uninstall app app-icon install-app uninstall-app dmg release publish

build:
	go build -o horae .

test:
	go test ./...

vet:
	go vet ./...

fmt:
	golangci-lint fmt ./...

lint:
	golangci-lint run ./...

# Menu bar app unit tests (pure logic: Board, Engine result handling, ...).
app-test:
	cd $(APP_DIR) && swift test

# Quality gate before commit / merge: static checks (incl. format) + engine and app tests.
check: vet lint test app-test

install: build
	mkdir -p $(HOME)/.local/bin
	cp horae $(BIN)
	sed 's|__HOME__|$(HOME)|g' deploy/com.user.horae.plist > $(PLIST)
	launchctl bootout gui/$(UID)/com.user.horae 2>/dev/null || true
	launchctl bootstrap gui/$(UID) $(PLIST)
	@echo "Installed horae + LaunchAgent. Add sources from the menu bar app, or write ~/.config/horae/recipes.toml (see recipes.toml.example)."

uninstall:
	launchctl bootout gui/$(UID)/com.user.horae 2>/dev/null || true
	rm -f $(BIN) $(PLIST)
	@echo "Removed horae + LaunchAgent (config and logs under ~/.config and ~/Library/Logs kept)."

# Menu bar app: assemble the .app bundle (release build + icons + embedded Sparkle.framework,
# ad-hoc signed with a stable designated requirement). See scripts/package-app.sh.
# Engine must be installed separately (make install).
app:
	bash scripts/package-app.sh

# App icon: regenerate app/AppIcon.icns (the H mark on a pale blue plate) from scripts/make-app-icon.swift,
# and the README logo from it, so the two never drift apart.
app-icon:
	swift scripts/make-app-icon.swift app/AppIcon.icns
	sips -s format png -Z 512 app/AppIcon.icns --out assets/logo.png

# Installable disk image: Horae.app + an /Applications symlink, compressed (UDZO).
dmg: app
	mkdir -p dist && rm -f $(DMG)
	$(eval STAGE := $(shell mktemp -d))
	cp -R $(APP_BUNDLE) $(STAGE)/
	ln -s /Applications $(STAGE)/Applications
	hdiutil create -volname Horae -srcfolder $(STAGE) -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov $(DMG)
	rm -rf $(STAGE)
	@echo "Built $(DMG)"

install-app: app
	rm -rf $(APP_DEST)
	mkdir -p $(HOME)/Applications
	cp -R $(APP_BUNDLE) $(APP_DEST)
	@echo "Installed $(APP_DEST). Open it; turn on 登录时打开 in settings to keep it resident."

uninstall-app:
	rm -rf $(APP_DEST)
	@echo "Removed $(APP_DEST)."

# Prepare a release locally (no push): quality gate + version bump + commit + tag + DMG +
# signed appcast + notes draft. Usage: make release VERSION=0.2.1
release:
	@test -n "$(VERSION)" || { echo "用法: make release VERSION=x.y.z"; exit 1; }
	bash scripts/release.sh $(VERSION)

# Publish a prepared release (push main + tag, create GitHub release with assets).
# Run make release first and edit dist/RELEASE_NOTES.md. Usage: make publish VERSION=0.2.1
publish:
	@test -n "$(VERSION)" || { echo "用法: make publish VERSION=x.y.z"; exit 1; }
	bash scripts/publish.sh $(VERSION)
