"""Genera code.zip de forma determinista a partir de src/ (mismo contenido, mismos bytes). Sin compresión, para no depender de la versión de zlib."""
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile, ZipInfo

root = Path(__file__).parent


def build(destination):
    with ZipFile(destination, 'w', ZIP_STORED) as archive:
        for path in sorted((root / 'src').iterdir()):
            if path.suffix == '.py':
                info = ZipInfo(path.name)  # fecha fija 1980-01-01
                info.external_attr = 0o100644 << 16
                info.compress_type = ZIP_STORED
                archive.writestr(info, path.read_bytes())


if __name__ == '__main__':
    build(root / 'code.zip')
