"""Teste local de integridade de backup fictício; não acessa o Portal RR."""
import hashlib
import io
import json
import zipfile


def digest(data):
    return hashlib.sha256(data).hexdigest()


def archive(records, files):
    entries = {'registros.json': json.dumps(records, sort_keys=True).encode()}
    entries.update({'arquivos/' + name: data for name, data in files.items()})
    manifest = {name: digest(data) for name, data in entries.items()}
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for name, data in entries.items():
            z.writestr(name, data)
        z.writestr('manifesto.json', json.dumps(manifest, sort_keys=True))
    result = out.getvalue()
    return result, digest(result)


def verify(blob, expected_hash):
    if digest(blob) != expected_hash:
        raise ValueError('Hash externo divergente')
    with zipfile.ZipFile(io.BytesIO(blob)) as z:
        names = z.namelist()
        manifest = json.loads(z.read('manifesto.json'))
        if len(names) != len(set(names)) or set(names) != set(manifest) | {'manifesto.json'}:
            raise ValueError('Inventário divergente')
        restored = {name: z.read(name) for name in manifest}
        if any(digest(data) != manifest[name] for name, data in restored.items()):
            raise ValueError('Conteúdo divergente')
    return json.loads(restored['registros.json']), {k[9:]: v for k, v in restored.items() if k.startswith('arquivos/')}


if __name__ == '__main__':
    records = {'empresa': {'nome': 'EMPRESA FICTICIA', 'ambiente_teste': True, 'cnpj': None}, 'obrigacoes': [{'valor': 200}]}
    files = {'teste.txt': b'arquivo exclusivamente ficticio'}
    blob, expected = archive(records, files)
    assert verify(blob, expected) == (records, files)
    print('OK: recuperacao integral de registros e bytes ficticios')
    try:
        verify(blob + b'alterado', expected)
    except ValueError:
        print('OK: backup alterado recusado')
    else:
        raise AssertionError('Backup adulterado aceito')
    out = io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(blob)) as original, zipfile.ZipFile(out, 'w') as modified:
        for name in original.namelist():
            if name != 'arquivos/teste.txt':
                modified.writestr(name, original.read(name))
    missing = out.getvalue()
    try:
        verify(missing, digest(missing))
    except ValueError:
        print('OK: arquivo ausente recusado mesmo com hash externo atualizado')
    else:
        raise AssertionError('Backup incompleto aceito')
