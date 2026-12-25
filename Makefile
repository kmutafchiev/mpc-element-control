SOURCES := $(filter-out app/main.m,$(wildcard app/*.m))
HEADERS := $(wildcard app/*.h)
FRAMEWORKS := -framework Foundation -framework CoreMIDI -framework IOKit -framework IOUSBHost
# The oldest macOS the app may run on. Clang warns about anything newer that is used without a check.
CFLAGS := -mmacosx-version-min=13.0 -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter $(WARNINGS)

mpc-element-control: app/main.m $(SOURCES) $(HEADERS)
	clang $(CFLAGS) $(FRAMEWORKS) app/main.m $(SOURCES) -o $@

# Beyond the default checks. The one switched off objects to every fprintf.
ANALYZER := -Xclang -analyzer-output=text -Xclang -analyzer-werror \
	-Xclang -analyzer-checker=nullability,optin.osx,optin.performance,security \
	-Xclang -analyzer-disable-checker=security.insecureAPI.DeprecatedOrUnsafeBufferHandling

.PHONY: test install lint lint-app lint-js
test:
	tests/run.sh
install: mpc-element-control
	./install.sh

lint: lint-app lint-js
lint-app:
	clang --analyze $(ANALYZER) -fobjc-arc app/*.m
	@echo "app: no findings"
# Needs npm, which comes with Node.js. Installs exactly the versions in lint/package-lock.json, and runs none of their scripts.
lint-js:
	@if command -v npm > /dev/null; then \
		npm ci --prefix lint --ignore-scripts --no-audit --no-fund --silent && \
		lint/node_modules/.bin/eslint --config lint/eslint.config.mjs --max-warnings 0 \
			live-device/mpc-element-panel.js live-device/mpc-element-link.js tests/link_test.js && \
		echo "scripts: no findings"; \
	elif [ -n "$(REQUIRE_ALL)" ]; then echo "npm was not found"; exit 1; \
	else echo "scripts: SKIPPED, npm was not found"; fi
