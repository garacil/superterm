"""Resume los archivos JSONL. En echo y scroll cada par son ms y bytes."""
import json
import math
import statistics
import sys
from pathlib import Path

med = statistics.median

def pct95(vals):
    return sorted(vals)[math.ceil(.95 * len(vals)) - 1]

def group(r):
    return r['mode'], r['compression'], r['phase']

def summary(file):
    rows = [json.loads(line) for line in Path(file).read_text().splitlines()]
    print(file)
    for key in sorted({group(r) for r in rows}):
        sub = [r for r in rows if group(r) == key]
        print(*key, 'conexiones', len(sub))
        for field in ('ssh_ms','ready_ms','init_bytes','ssh_received','flow_ms','flow_bytes'):
            vals = [r[field] for r in sub if field in r]
            if vals:
                print(field, round(med(vals), 3), end='  ')
        print()
        print('consultas por conexión', sorted({len(r['cpr_ms']) for r in sub}))
        for field in ('echo','scroll'):
            flat = [pair for r in sub for pair in r.get(field, [])]
            if flat:
                ms, b = zip(*flat)
                print(field, len(ms), 'mediana y p95 en ms', round(med(ms), 3), pct95(ms),
                      'bytes med/min/max', med(b), min(b), max(b))
    print('ssh mediana general', round(med(r['ssh_ms'] for r in rows), 3))
    queries = [r['cpr_ms'][2]-r['cpr_ms'][0] for r in rows if len(r['cpr_ms'])==3]
    if queries:
        print('primera a tercera consulta, ms', round(med(queries), 3))
    print('historial', [r['hist'] for r in rows if 'hist' in r])

for path in sys.argv[1:]:
    summary(path)
