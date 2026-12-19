#!/bin/bash
# Runs the rules tests. With only the Command Line Tools installed (no Xcode), Swift Testing
# is there but not on the default search paths, so they are added.
set -euo pipefail
cd "$(dirname "$0")/.."
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
if ! xcode-select -p 2>/dev/null | grep -q Xcode.app && [ -d "$F/Testing.framework" ]; then
  exec swift test -Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
fi
exec swift test "$@"
