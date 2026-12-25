#!/bin/bash
# Tests install.sh with a home folder of its own and stand-ins for the commands that would touch the running app.
# Its files stay in the system's temporary folder, which macOS empties by itself.
set -u
T=$(mktemp -d) || exit 1
checks=0
fails=0
check() {  # description, condition
    checks=$((checks + 1))
    eval "$2" || { fails=$((fails + 1)); echo "FAIL install: $1"; }
}

mkdir -p "$T/bin" "$T/home" "$T/release"
for command in launchctl pkill pgrep; do
    # They note how they were called. Only launchctl succeeds: the others find no running app.
    printf '#!/bin/bash\necho "%s $*" >> "%s/calls"\n[ %s = launchctl ]\n' "$command" "$T" "$command" > "$T/bin/$command"
done
printf '#!/bin/bash\necho "${FAKE_ARCH:-arm64}"\n' > "$T/bin/uname"
chmod +x "$T"/bin/*
cp "$(dirname "$0")/../install.sh" "$T/release/"
echo program > "$T/release/mpc-element-control"
chmod +x "$T/release/mpc-element-control"

APP="$T/home/Library/Application Support/MPC Element Control/MPC Element Control"
AGENT="$T/home/Library/LaunchAgents/local.mpc-element-control.plist"
run() {
    : > "$T/calls"
    HOME="$T/home" PATH="$T/bin:$PATH" bash "$T/release/install.sh" "$@" > "$T/out" 2>&1
    code=$?
}

run --help < /dev/null
check "an unknown argument installs nothing" '[ $code = 2 ] && [ ! -e "$APP" ] && [ ! -s "$T/calls" ]'
FAKE_ARCH=x86_64 run < /dev/null
check "refuses an Intel Mac" '[ $code = 1 ] && [ ! -e "$APP" ] && [ ! -s "$T/calls" ]'

run < /dev/null
check "installs a local build without asking" '[ $code = 0 ] && [ -x "$APP" ] && ! grep -q trust "$T/out"'
check "starts at login" '[ "$(plutil -extract RunAtLoad raw "$AGENT")" = true ]'
check "starts the installed copy" '[ "$(plutil -extract ProgramArguments.0 raw "$AGENT")" = "$APP" ]'
check "starts now" 'grep -q "launchctl bootstrap gui/$UID $AGENT" "$T/calls"'
run remove < /dev/null
check "removes everything it installed" '[ $code = 0 ] && [ ! -e "$APP" ] && [ ! -e "$AGENT" ] && grep -q bootout "$T/calls"'

xattr -w com.apple.quarantine "0083;00000000;Safari;" "$T/release/mpc-element-control"
run < /dev/null
check "a download needs an answer" '[ $code = 1 ] && [ ! -e "$APP" ] && [ ! -s "$T/calls" ]'
run <<< n
check "no installs nothing" '[ $code = 1 ] && [ ! -e "$APP" ] && [ ! -s "$T/calls" ]'
run <<< y
check "yes installs a copy that macOS will run" '[ $code = 0 ] && [ -x "$APP" ] && ! xattr -p com.apple.quarantine "$APP" 2> /dev/null'
check "the download itself keeps its mark" 'xattr -p com.apple.quarantine "$T/release/mpc-element-control" > /dev/null'

echo "install: $checks checks, $fails failed"
[ $fails = 0 ]
