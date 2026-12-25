SOURCES := $(filter-out app/main.m,$(wildcard app/*.m))
HEADERS := $(wildcard app/*.h)
FRAMEWORKS := -framework Foundation -framework CoreMIDI -framework IOKit -framework IOUSBHost
CFLAGS := -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter $(WARNINGS)

mpc-element-control: app/main.m $(SOURCES) $(HEADERS)
	clang $(CFLAGS) $(FRAMEWORKS) app/main.m $(SOURCES) -o $@

.PHONY: test install
test:
	tests/run.sh
install: mpc-element-control
	./install.sh
