"""Generate small, decodable JPEGs with explicit standard EXIF fields.

No private photographs or third-party metadata are used. The base image is
resized from this repository's own library hero. Run from the project root.
"""
from pathlib import Path
import io
import struct

from PIL import Image

OUT = Path(__file__).resolve().parent
ROOT = OUT.parents[2]
base_image = Image.open(ROOT / 'assets/images/library-hero.jpg').convert('RGB')
base_image.thumbnail((96, 64))
base_io = io.BytesIO()
base_image.save(base_io, 'JPEG', quality=85)
BASE = base_io.getvalue()


def ascii_tag(value):
    return (2, value.encode('utf-8') + b'\0')


def short_tag(value):
    return (3, [value])


def rational_tag(numerator, denominator=1, signed=False):
    return (10 if signed else 5, [(numerator, denominator)])


def tiff_bytes(image, exif, endian='<'):
    image = dict(image)
    if exif:
        image[0x8769] = (4, [8 + 2 + 12 * (len(image) + 1) + 4])
    first_end = 8 + 2 + 12 * len(image) + 4
    second_end = first_end + (2 + 12 * len(exif) + 4 if exif else 0)
    tail = bytearray()

    def directory(tags):
        entries = []
        for tag, (kind, values) in sorted(tags.items()):
            if kind == 2:
                data = values
                count = len(data)
            elif kind == 3:
                data = struct.pack(endian + 'H' * len(values), *values)
                count = len(values)
            elif kind == 4:
                data = struct.pack(endian + 'I' * len(values), *values)
                count = len(values)
            else:
                data = b''.join(struct.pack(endian + ('ii' if kind == 10 else 'II'), *v) for v in values)
                count = len(values)
            if len(data) <= 4:
                payload = data.ljust(4, b'\0')
            else:
                payload = struct.pack(endian + 'I', second_end + len(tail))
                tail.extend(data)
                if len(tail) % 2:
                    tail.extend(b'\0')
            entries.append(struct.pack(endian + 'HHI', tag, kind, count) + payload)
        return struct.pack(endian + 'H', len(entries)) + b''.join(entries) + struct.pack(endian + 'I', 0)

    image_ifd = directory(image)
    exif_ifd = directory(exif) if exif else b''
    return (b'II' if endian == '<' else b'MM') + struct.pack(endian + 'HI', 42, 8) + image_ifd + exif_ifd + tail


def write(name, image=None, exif=None, endian='<', malformed=False, tiff_override=None):
    if image is None and exif is None and not malformed and tiff_override is None:
        result = BASE
    else:
        tiff = tiff_override if tiff_override is not None else (
            b'II*\0\xff\xff\xff\x7f' if malformed else tiff_bytes(image or {}, exif or {}, endian)
        )
        app1 = b'Exif\0\0' + tiff
        result = BASE[:2] + b'\xff\xe1' + struct.pack('>H', len(app1) + 2) + app1 + BASE[2:]
    path = OUT / name
    path.write_bytes(result)
    with Image.open(path) as image_check:
        image_check.load()
        assert image_check.width == base_image.width
        assert image_check.height == base_image.height


write('full-little.jpg', {
    0x010F: ascii_tag('FUJIFILM'), 0x0110: ascii_tag('X-H2'),
    0x013B: ascii_tag('Sanxia'), 0x8298: ascii_tag('Copyright fallback'),
}, {
    0xA434: ascii_tag('17-70mm F/2.8 DiIII-A VC RXD B070X'),
    0x920A: rational_tag(48), 0x829D: rational_tag(63, 10),
    0x829A: rational_tag(1, 5400), 0x8827: short_tag(500),
    0x9204: rational_tag(1, 3, signed=True),
})
write('full-big.jpg', {
    0x010F: ascii_tag('FUJIFILM'), 0x0110: ascii_tag('FUJIFILM X-T5'),
    0x8298: ascii_tag('Fixture Copyright'),
}, {
    0xA434: ascii_tag('XF33mmF1.4 R LM WR'),
    0x920A: rational_tag(33), 0x829D: rational_tag(14, 10),
    0x829A: rational_tag(3, 2), 0x8827: short_tag(125),
    0x9204: rational_tag(0, 1, signed=True),
}, endian='>')
write('partial.jpg', {0x010F: ascii_tag('FUJIFILM')}, {
    0xA432: (5, [(17, 1), (70, 1), (28, 10), (28, 10)]),
    0x829D: rational_tag(4), 0x829A: rational_tag(1, 160),
    0x9204: rational_tag(-2, 3, signed=True),
})
write('rational.jpg', {0x0110: ascii_tag('X-T20')}, {
    0x920A: rational_tag(75, 2), 0x829D: rational_tag(0),
    0x829A: rational_tag(3, 10), 0x8827: short_tag(0),
})
write('invalid-values.jpg', {}, {
    0x920A: rational_tag(0), 0x829D: rational_tag(-2, 1, signed=True),
    0x829A: rational_tag(1, 0), 0x8827: short_tag(0),
    0x9204: rational_tag(1, 0, signed=True),
})
write('apex-only.jpg', {0x010F: ascii_tag('Canon')}, {
    0x9201: rational_tag(8, 1, signed=True),
    0x9202: rational_tag(3),
    0xA432: (5, [(24, 1), (70, 1), (28, 10), (28, 10)]),
})
write('no-exif.jpg')
write('malformed-exif.jpg', malformed=True)
write('utf8-artist.jpg', {
    0x010F: ascii_tag('FUJIFILM'), 0x0110: ascii_tag('X-T5'),
    0x013B: ascii_tag('三峡之巅 | 不到120不名字'),
})
# Two structurally in-bounds IFDs with no entries, linked 8 -> 14 -> 8.
# exif 3.3.0 listIfd() only guards a self-link, so parsing this directly never
# returns; readPhotoMetadata must terminate its worker on the real deadline.
write('cyclic-ifd.jpg', tiff_override=(
    b'II' + struct.pack('<HI', 42, 8) +
    struct.pack('<HI', 0, 14) + struct.pack('<HI', 0, 8)
))
print(f'Wrote 10 decodable JPEG fixtures in {OUT}')
