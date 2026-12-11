#!/usr/bin/env python3
"""Rehace lib/data/inflation_bundled.dart con el IPC del INE (tabla 24077). Se ejecuta al preparar cada versión."""
import json
import os
import urllib.request

URL = 'https://servicios.ine.es/wstempus/js/ES/DATOS_TABLA/24077?date=20000101:21001231'
OUT = os.path.join(os.path.dirname(__file__), '..', 'lib', 'data', 'inflation_bundled.dart')

with urllib.request.urlopen(URL, timeout=60) as r:
    data = json.loads(r.read(2 * 1024 * 1024))
serie = next(s for s in data if 'índice general' in s['Nombre'].lower() and 'variación' not in s['Nombre'].lower())
pts = sorted((f"{p['Anyo']:04d}-{p['FK_Periodo']:02d}", float(p['Valor'])) for p in serie['Data'])
assert len(pts) > 100, 'el INE no ha devuelto la serie entera'
lines, row = [], []
for k, v in pts:
    row.append(f"('{k}', {v:g})")
    if len(row) == 4:
        lines.append('  ' + ', '.join(row) + ',')
        row = []
if row:
    lines.append('  ' + ', '.join(row) + ',')
with open(OUT, 'w') as f:
    f.write(f'''// Generado a partir de la API del INE (tabla 24077, índice general nacional). No editar a mano.

/// Copia del IPC que viene con la app ({pts[0][0]} a {pts[-1][0]}): sirve hasta que llegan datos nuevos (de tu servidor o del
/// INE). Se rehace en cada versión (`tool/update_inflation.py`); la inflación futura nunca sale de aquí (se estima con los datos).
const bundledInflation = <(String, double)>[
''' + '\n'.join(lines) + '\n];\n')
print(f'{len(pts)} meses, hasta {pts[-1][0]}')
