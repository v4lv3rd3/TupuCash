#!/usr/bin/env python3
"""Huella de N casos acumulados de ML-KEM-768 calculada SOLO con OpenSSL (≥ 3.5), sin nuestro código, para comprobar
MlKem768 en test/ml_kem_test.dart y test/ml_kem_platform_test.dart.

Procedimiento de C2SP (github.com/C2SP/CCTV/tree/main/ML-KEM): las entradas (d, z, m y un texto cifrado al azar) salen
de un SHAKE-128 vacío; ek, dk, ct, k y el secreto del texto cifrado al azar van a otro SHAKE-128, del que se sacan 32
bytes. Las huellas que publica C2SP son del borrador FIPS 203 ipd; estas son de la norma final.

    python3 tool/mlkem_accumulated_openssl.py 1000
"""
import hashlib, os, subprocess, sys, tempfile
from concurrent.futures import ProcessPoolExecutor
N = int(sys.argv[1]); CT = 1088; per = 96 + CT
stream = hashlib.shake_128(b"").digest(per * N)
def run(*a): subprocess.run(['openssl', *a], check=True, capture_output=True)
def case(i):
    b = stream[i*per:(i+1)*per]; d, z, m, bad = b[:32], b[32:64], b[64:96], b[96:]
    with tempfile.TemporaryDirectory() as t:
        p = lambda n: os.path.join(t, n)
        run('genpkey', '-algorithm', 'ML-KEM-768', '-pkeyopt', 'hexseed:' + (d+z).hex(), '-out', p('k.pem'))
        run('pkey', '-in', p('k.pem'), '-pubout', '-outform', 'DER', '-out', p('pub.der'))
        run('pkey', '-in', p('k.pem'), '-pubout', '-out', p('pub.pem'))
        run('pkey', '-in', p('k.pem'), '-outform', 'DER', '-provparam', 'ml-kem.output_formats=priv-only', '-out', p('priv.der'))
        run('pkeyutl', '-encap', '-inkey', p('pub.pem'), '-pubin', '-pkeyopt', 'hexikme:' + m.hex(), '-out', p('c'), '-secret', p('k'))
        open(p('bad'), 'wb').write(bad)
        run('pkeyutl', '-decap', '-inkey', p('k.pem'), '-in', p('bad'), '-secret', p('kb'))
        r = lambda n: open(p(n), 'rb').read()
        return r('pub.der')[-1184:] + r('priv.der')[-2400:] + r('c') + r('k') + r('kb')
o = hashlib.shake_128()
with ProcessPoolExecutor(os.cpu_count()) as ex:
    for chunk in ex.map(case, range(N), chunksize=50): o.update(chunk)
print(o.hexdigest(32).upper())
