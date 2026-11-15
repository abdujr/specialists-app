#!/usr/bin/env python3
"""zipalign + APK Signature Scheme v2 (RSA-PKCS1-v1.5 / SHA-256), pure Python."""
import sys, struct, zipfile, hashlib
from cryptography.hazmat.primitives.serialization import pkcs12, Encoding, PublicFormat
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives import hashes

def align(src, dst):
    zin = zipfile.ZipFile(src); out = open(dst, 'wb'); cd = []
    raw = open(src, 'rb').read()
    for zi in zin.infolist():
        off = zi.header_offset
        nlen, elen = struct.unpack('<HH', raw[off+26:off+30])
        data = raw[off+30+nlen+elen: off+30+nlen+elen+zi.compress_size]
        name = raw[off+30:off+30+nlen]
        pos = out.tell(); extra = b''
        if zi.compress_type == 0:
            a = 4096 if zi.filename.endswith('.so') else 4
            pad = (-(pos + 30 + nlen)) % a
            extra = b'\0' * pad
        flags = zi.flag_bits & ~0x08
        hdr = struct.pack('<IHHHHHIIIHH', 0x04034b50, 20, flags, zi.compress_type, raw[off+10] | raw[off+11] << 8, raw[off+12] | raw[off+13] << 8, zi.CRC, zi.compress_size, zi.file_size, nlen, len(extra))
        out.write(hdr + name + extra + data)
        cd.append(struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, 20, 20, flags, zi.compress_type, raw[off+10] | raw[off+11] << 8, raw[off+12] | raw[off+13] << 8, zi.CRC, zi.compress_size, zi.file_size, nlen, 0, 0, 0, 0, 0, pos) + name)
    cdo = out.tell(); cdb = b''.join(cd); out.write(cdb)
    out.write(struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(cd), len(cd), len(cdb), cdo, 0)); out.close()

def lp(b): return struct.pack('<I', len(b)) + b
def digest(parts):
    ds = []
    for p in parts:
        for i in range(0, len(p), 1 << 20):
            c = p[i:i + (1 << 20)]; ds.append(hashlib.sha256(b'\xa5' + struct.pack('<I', len(c)) + c).digest())
    return hashlib.sha256(b'\x5a' + struct.pack('<I', len(ds)) + b''.join(ds)).digest()

def sign(path, p12, pw):
    key, cert, _ = pkcs12.load_key_and_certificates(open(p12, 'rb').read(), pw.encode())
    raw = open(path, 'rb').read()
    eo = raw.rfind(b'PK\x05\x06'); cdo = struct.unpack('<I', raw[eo+16:eo+20])[0]
    entries, cdir, eocd = raw[:cdo], raw[cdo:eo], raw[eo:]
    dg = digest([entries, cdir, eocd])
    ALG = 0x0103
    signed = lp(lp(struct.pack('<I', ALG) + lp(dg))) + lp(lp(cert.public_bytes(Encoding.DER))) + lp(b'')
    sig = key.sign(signed, padding.PKCS1v15(), hashes.SHA256())
    signer = lp(signed) + lp(lp(struct.pack('<I', ALG) + lp(sig))) + lp(key.public_key().public_bytes(Encoding.DER, PublicFormat.SubjectPublicKeyInfo))
    v2 = lp(lp(signer))
    pair = struct.pack('<QI', len(v2) + 4, 0x7109871a) + v2
    size = len(pair) + 24
    block = struct.pack('<Q', size) + pair + struct.pack('<Q', size) + b'APK Sig Block 42'
    eocd2 = eocd[:16] + struct.pack('<I', cdo + len(block)) + eocd[20:]
    open(path, 'wb').write(entries + block + cdir + eocd2)

if __name__ == '__main__':
    src, dst, p12, pw = sys.argv[1:5]
    align(src, dst); sign(dst, p12, pw); print('aligned + v2 signed', dst)
