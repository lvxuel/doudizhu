#!/bin/bash
# Double-click in Finder. The first run requires Xcode account/team setup.
cd "$(dirname "$0")" || exit 1
exec /bin/bash scripts/install_ipad.sh --interactive
