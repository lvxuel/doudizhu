#!/usr/bin/env python3
"""Verify pinned hashes and decode all bundled sounds via CardTableKit."""
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
kit_check = root.parents[1] / 'CardTableKit/scripts/check_audio.py'
subprocess.run([sys.executable, str(kit_check)], check=True)
