#!/usr/bin/env python3
"""Local CLT workaround: ignore SwiftPM overlay of stale private module interfaces.
Only use when installed CLT's PackageDescription public/private interfaces disagree.
"""
import os
import subprocess
import sys
import shutil
from pathlib import Path
source = Path(subprocess.check_output(["xcrun", "--find", "swiftc"], text=True).strip()).parent.parent / "lib/swift/pm/ManifestAPI"
local = Path(__file__).resolve().parent.parent / ".build/manifest-api"
local.mkdir(parents=True, exist_ok=True)
shutil.copy2(source / "libPackageDescription.dylib", local)
module = local / "PackageDescription.swiftmodule"
module.mkdir(exist_ok=True)
for interface in (source / "PackageDescription.swiftmodule").glob("*.swiftinterface"):
    if ".private." not in interface.name:
        shutil.copy2(interface, module)
compiler = subprocess.check_output(['xcrun', '--find', 'swiftc'], text=True).strip()
args = iter(sys.argv[1:])
clean = []
for arg in args:
    if arg == '-vfsoverlay':
        next(args)
    else:
        clean.append(str(local) if arg == str(source) else arg)
os.execv(compiler, [compiler, *clean, "-module-cache-path", str(local / "cache")])
