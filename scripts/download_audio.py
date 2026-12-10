#!/usr/bin/env python3
"""Fetch the user-selected game sounds, pin their revision and verify Git blobs."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import subprocess, json, hashlib
root=Path(__file__).resolve().parents[1]
api='https://api.github.com/repos/palemoky/fight-the-landlord'
def read(url):
    return subprocess.check_output(['curl','-fsSL','--retry','3','--max-time','45',url])
commit=json.loads(read(api+'/commits/main'))['sha']
tree=json.loads(read(api+'/git/trees/'+commit+'?recursive=1'))
prefix='internal/sound/gaming/'
files=[entry for entry in tree['tree'] if entry['type']=='blob' and entry['path'].startswith(prefix)]
def download(entry):
    data=read('https://raw.githubusercontent.com/palemoky/fight-the-landlord/'+commit+'/'+entry['path'])
    assert len(data)==entry['size']
    assert hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()==entry['sha']
    relative=entry['path'][len(prefix):]
    path=root/'Sources/DoudizhuApp/Resources/gaming'/relative
    path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data)
    return {'path':relative,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}
with ThreadPoolExecutor(max_workers=8) as pool: manifest=list(pool.map(download,files))
notice=root/'THIRD_PARTY';notice.mkdir(exist_ok=True)
(notice/'fight-the-landlord-LICENSE').write_bytes(read('https://raw.githubusercontent.com/palemoky/fight-the-landlord/'+commit+'/LICENSE'))
(notice/'audio-manifest.json').write_text(json.dumps({'source':'https://github.com/palemoky/fight-the-landlord','commit':commit,'files':manifest},ensure_ascii=False,indent=2)+'\n')
print(f'Downloaded and verified {len(files)} audio files, {sum(f["bytes"] for f in manifest)} bytes at {commit}')
