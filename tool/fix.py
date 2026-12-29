# Corrige un fallo de youtube_explode_dart al leer resultados de busqueda.
import json, pathlib, re
from urllib.parse import urlparse
from urllib.request import url2pathname

cfg = json.load(open('.dart_tool/package_config.json'))
root = next(p['rootUri'] for p in cfg['packages'] if p['name'] == 'youtube_explode_dart')
f = pathlib.Path(url2pathname(urlparse(root).path)) / 'lib/src/reverse_engineering/pages/search_page.dart'
s = f.read_text(encoding='utf-8')
s, n = re.subn(r"(\('(?:viewCountText|videoCountText)/runs'\))(?!\s*\?\.cast)",
               r"\1?.cast<Map<dynamic, dynamic>>()", s)
assert n or '?.cast<Map<dynamic, dynamic>>()' in s, 'No se pudo parchear search_page.dart'
f.write_text(s, encoding='utf-8')
print('Parches aplicados:', n)
