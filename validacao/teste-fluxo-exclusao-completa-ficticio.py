"""Protótipo EXCLUSIVAMENTE sintético. Sem conexão, credenciais ou arquivos reais."""
import copy
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("backup_ficticio", Path(__file__).with_name("teste-backup-ficticio.py"))
backup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(backup)

class Recusado(Exception):
    pass

class AmbienteFicticio:
    def __init__(self):
        self.empresas = {
            "teste": {"nome":"Empresa fictícia", "cnpj":None, "ambiente_teste":True},
            "real": {"nome":"Outra empresa fictícia", "cnpj":"12345678901234", "ambiente_teste":False},
        }
        self.registros = {"teste":[{"id":1,"tipo":"obrigacao"},{"id":2,"tipo":"DRE"}], "real":[{"id":3,"tipo":"DRE"}]}
        self.arquivos = {"teste":{"a.txt":b"teste"}, "real":{"b.txt":b"outro"}}
        self.cofre = {}
        self.auditoria = []

    def autorizar(self, id, admin, aal, nome):
        e = self.empresas.get(id)
        if not admin or aal != "aal2" or e is None or e["ambiente_teste"] is not True or e["cnpj"] is not None or e["nome"] != nome:
            raise Recusado("Autorização ou cadastro inelegível")

    def snapshot(self, id):
        return {"empresa_id":id,"empresa":copy.deepcopy(self.empresas[id]),"registros":copy.deepcopy(self.registros.get(id,[]))},copy.deepcopy(self.arquivos.get(id,{}))

    def preparar(self, id, admin, aal, nome):
        self.autorizar(id,admin,aal,nome)
        registros, arquivos = self.snapshot(id)
        blob, sha = backup.archive(registros,arquivos)
        if backup.verify(blob,sha) != (registros,arquivos):
            raise Recusado("Backup não recuperável")
        self.cofre[(id,sha)] = blob
        return sha

    def excluir(self, id, admin, aal, nome, motivo, sha, confirmado=False, falha_arquivo=False, falha_banco=False):
        self.autorizar(id,admin,aal,nome)
        if confirmado is not True or not isinstance(motivo,str) or not 3<=len(motivo.strip())<=500:
            raise Recusado("Confirmação e motivo obrigatórios")
        blob = self.cofre.get((id,sha))
        if blob is None:
            raise Recusado("Backup obrigatório")
        try:
            anterior = backup.verify(blob,sha)
        except (ValueError, OSError, KeyError) as e:
            raise Recusado("Backup inválido") from e
        if anterior != self.snapshot(id):
            raise Recusado("Dados alterados desde o backup")
        # Simula Storage e transação de banco; não representa atomicidade real.
        try:
            self.arquivos.pop(id,None)
            if falha_arquivo:
                raise Recusado("Falha simulada no Storage")
            self.registros.pop(id,None)
            if falha_banco:
                raise Recusado("Falha simulada no banco")
            self.empresas.pop(id)
            self.auditoria.append({"empresa_id":id,"backup_sha256":sha,"motivo":motivo.strip(),"acao":"exclusao_teste_ficticia"})
        except Exception:
            registros, arquivos = anterior
            self.empresas[id] = registros["empresa"]
            self.registros[id] = registros["registros"]
            self.arquivos[id] = arquivos
            raise

class TesteFluxo(unittest.TestCase):
    def setUp(self):
        self.a = AmbienteFicticio()
        self.nome = "Empresa fictícia"
        self.sha = self.a.preparar("teste",True,"aal2",self.nome)
        self.outro = self.a.snapshot("real")
    def executar(self, **kwargs):
        opts=dict(id="teste",admin=True,aal="aal2",nome=self.nome,motivo="Limpeza fictícia",sha=self.sha,confirmado=True)
        opts.update(kwargs)
        return self.a.excluir(**opts)
    def test_exclusao_e_backup(self):
        anterior=self.a.snapshot("teste")
        self.executar()
        self.assertNotIn("teste",self.a.empresas)
        self.assertNotIn("teste",self.a.registros)
        self.assertNotIn("teste",self.a.arquivos)
        self.assertEqual(backup.verify(self.a.cofre[("teste",self.sha)],self.sha),anterior)
        self.assertEqual(self.a.snapshot("real"),self.outro)
        self.assertEqual(len(self.a.auditoria),1)
    def test_bloqueios(self):
        for opts in ({"admin":False},{"aal":"aal1"},{"nome":"Errado"},{"confirmado":False},{"motivo":"x"},{"sha":"ausente"},{"id":"real","nome":"Outra empresa fictícia"}):
            anterior=self.a.snapshot("teste")
            with self.assertRaises(Recusado): self.executar(**opts)
            self.assertEqual(self.a.snapshot("teste"),anterior)
            self.assertEqual(self.a.snapshot("real"),self.outro)
        self.assertEqual(self.a.auditoria,[])
    def test_backup_adulterado(self):
        self.a.cofre[("teste",self.sha)]+=b"alterado"
        with self.assertRaises(Recusado): self.executar()
        self.assertIn("teste",self.a.empresas)
    def test_dados_alterados(self):
        self.a.registros["teste"].append({"id":4,"tipo":"novo"})
        with self.assertRaises(Recusado): self.executar()
        self.assertEqual(len(self.a.registros["teste"]),3)
    def test_falhas_e_recuperacao(self):
        anterior=self.a.snapshot("teste")
        for falha in ("falha_arquivo","falha_banco"):
            with self.assertRaises(Recusado): self.executar(**{falha:True})
            self.assertEqual(self.a.snapshot("teste"),anterior)
            self.assertEqual(self.a.snapshot("real"),self.outro)
            self.assertEqual(self.a.auditoria,[])
    def test_segunda_exclusao_recusada(self):
        self.executar()
        with self.assertRaises(Recusado): self.executar()
        self.assertEqual(len(self.a.auditoria),1)

if __name__=="__main__":
    unittest.main(verbosity=2)
