"""code.zip de infrastructure/lambda debe ser exactamente lo que produce package.py desde src/ (el plan guardado lo usa tal cual)."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from zipfile import ZipFile

DIR = Path(__file__).resolve().parents[1] / 'infrastructure' / 'lambda'
spec = importlib.util.spec_from_file_location('lambda_package', DIR / 'package.py')
package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package)


class CodigoVersionado(unittest.TestCase):
    def test_zip_versionado_igual_al_generado(self):
        with tempfile.TemporaryDirectory() as t:
            package.build(Path(t) / 'x.zip')
            self.assertEqual((Path(t) / 'x.zip').read_bytes(), (DIR / 'code.zip').read_bytes(),
                             'code.zip desactualizado: ejecutar python3 infrastructure/lambda/package.py')

    def test_pagina_hola_mundo(self):
        with ZipFile(DIR / 'code.zip') as z:
            self.assertEqual(z.namelist(), ['index.py'])
            ns = {}
            exec(z.read('index.py').decode(), ns)
        out = ns['handler']({}, None)
        self.assertEqual(out['statusCode'], 200)
        self.assertIn('Hola mundo', out['body'])
        self.assertTrue(out['headers']['content-type'].startswith('text/html'))


if __name__ == '__main__':
    unittest.main()
