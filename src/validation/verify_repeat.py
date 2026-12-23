"""Usage: python verify_repeat.py results/validation results/repeat"""
import hashlib,sys
from pathlib import Path
a,b=map(Path,sys.argv[1:]);files=[x for x in a.iterdir() if x.name!='repeat_test.txt']
for f in sorted(files):
    assert (b/f.name).is_file(),f.name
    assert hashlib.sha256(f.read_bytes()).digest()==hashlib.sha256((b/f.name).read_bytes()).digest(),f.name
print(f'PASS {len(files)} / {len(files)} byte-identical artifacts')
