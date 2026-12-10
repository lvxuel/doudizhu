#!/usr/bin/env python3
"""Verify pinned hashes and decode all bundled sounds with Apple's audio player."""
from pathlib import Path
import hashlib,json,subprocess,tempfile
root=Path(__file__).resolve().parents[1]
manifest=json.loads((root/'THIRD_PARTY/audio-manifest.json').read_text())
assets=root/'Sources/DoudizhuApp/Resources/gaming'
for item in manifest['files']:
    data=(assets/item['path']).read_bytes()
    assert len(data)==item['bytes'] and hashlib.sha256(data).hexdigest()==item['sha256'],item['path']
with tempfile.TemporaryDirectory(prefix='doudizhu-audio-') as work:
    source=Path(work)/'main.swift';binary=Path(work)/'check'
    source.write_text('''import Foundation
import AVFoundation
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let urls = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!.allObjects.compactMap { $0 as? URL }.filter { $0.pathExtension == "mp3" }
for url in urls { let player = try AVAudioPlayer(contentsOf: url); precondition(player.duration > 0, url.path) }
print("PASS: decoded \\(urls.count) bundled MP3 files")
''')
    subprocess.run(['swiftc',str(source),'-o',str(binary)],check=True)
    subprocess.run([str(binary),str(assets)],check=True)
print('PASS: pinned SHA-256 hashes match')
