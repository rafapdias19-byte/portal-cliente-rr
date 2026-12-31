-- Exclusivamente fixtures de laboratorio. Nao testa RPC de producao.
BEGIN;
DO $$ BEGIN IF current_database()<>'rr_homologacao_descartavel' THEN RAISE EXCEPTION 'Banco nao autorizado'; END IF; END $$;
SET LOCAL search_path=rr_lab,pg_catalog;
DO $$
DECLARE
 a uuid := '00000000-0000-4000-8000-000000000001';
 b uuid := '00000000-0000-4000-8000-000000000002';
 u uuid := '00000000-0000-4000-8000-000000000003';
 e uuid; t text; n bigint; antes jsonb; alvo jsonb; depois jsonb; protegido jsonb;
 tabelas text[] := ARRAY['rr_comunicados','rr_convites','rr_documentos','rr_dre','rr_mensagens_clientes','rr_notificacoes_leituras','rr_obrigacoes','rr_orcamentos','rr_planejamentos_tributarios','rr_vinculos'];
BEGIN
 SELECT count(*) INTO n FROM pg_tables WHERE schemaname='rr_lab' AND rowsecurity;
 IF n<>13 OR (SELECT count(*) FROM pg_tables WHERE schemaname='rr_lab')<>13 THEN RAISE EXCEPTION 'Esperadas 13 tabelas com RLS'; END IF;
 INSERT INTO rr_lab_auth.users VALUES(u);
 INSERT INTO rr_admins VALUES(u);
 INSERT INTO rr_push_dispositivos(endpoint,user_id,p256dh,auth) VALUES('https://example.invalid/push',u,repeat('A',87),repeat('B',22));
 INSERT INTO rr_empresas(id,nome,cnpj,ambiente_teste) VALUES(a,'Empresa ficticia alvo',NULL,true),(b,'Empresa ficticia protegida','00000000000000',false);
 FOREACH e IN ARRAY ARRAY[a,b] LOOP
  INSERT INTO rr_comunicados(empresa_id,titulo,mensagem) VALUES(e,'Teste','Conteudo ficticio');
  INSERT INTO rr_convites(empresa_id,nome,email,criado_por) VALUES(e,'Pessoa ficticia','fixture@example.invalid',u);
  INSERT INTO rr_documentos(empresa_id,titulo,categoria,arquivo_path,criado_por) VALUES(e,'Documento','Fiscal',e::text||'/teste.txt',u);
  INSERT INTO rr_dre(empresa_id,competencia,receita) VALUES(e,'2026-12-01',1000),(e,'2026-11-01',900);
  INSERT INTO rr_mensagens_clientes(empresa_id,remetente_id,assunto,mensagem) VALUES(e,u,'Teste','Mensagem ficticia');
  INSERT INTO rr_notificacoes_leituras(user_id,empresa_id,chave) VALUES(u,e,'teste');
  INSERT INTO rr_obrigacoes(empresa_id,titulo,vencimento,valor) VALUES(e,'DAS','2027-01-20',200);
  INSERT INTO rr_orcamentos(empresa_id,competencia_base,cenario,status,receita_base,crescimento,deducoes,custos,despesas,outras_receitas,outras_despesas,irpj_csll,meta,criado_por) VALUES(e,'2026-12-01','Realista','publicado',100000,10,5,20,1000,0,0,100,10000,u);
  INSERT INTO rr_planejamentos_tributarios(empresa_id,competencia_base,status,versao_motor,premissas,resultados,criado_por) VALUES(e,'2026-12-01','publicado','rr12-2026-12-18','{"fixture":true}','{"fixture":true}',u);
  INSERT INTO rr_vinculos VALUES(u,e);
 END LOOP;
 RAISE NOTICE 'OK: fixtures em todas as 13 tabelas, incluindo usuario compartilhado';
 antes := jsonb_build_object('empresa',(SELECT to_jsonb(x) FROM rr_empresas x WHERE id=b));
 protegido := jsonb_build_object('admin',(SELECT to_jsonb(x) FROM rr_admins x WHERE user_id=u),'usuario',(SELECT to_jsonb(x) FROM rr_lab_auth.users x WHERE id=u),'dispositivo',(SELECT to_jsonb(x) FROM rr_push_dispositivos x WHERE user_id=u));
 FOREACH t IN ARRAY tabelas LOOP
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text),''[]''::jsonb) FROM rr_lab.%I x WHERE empresa_id=$1',t) INTO depois USING b;
  antes := antes || jsonb_build_object(t,depois);
 END LOOP;
 BEGIN INSERT INTO rr_dre(empresa_id,competencia) VALUES(a,'2026-12-01'); RAISE EXCEPTION 'Duplicidade DRE nao bloqueada'; EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'OK: chave composta DRE'; END;
 BEGIN INSERT INTO rr_vinculos VALUES(u,a); RAISE EXCEPTION 'Duplicidade vinculo nao bloqueada'; EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'OK: chave composta vinculos'; END;
 BEGIN INSERT INTO rr_notificacoes_leituras(user_id,empresa_id,chave) VALUES(u,a,'teste'); RAISE EXCEPTION 'Duplicidade notificacao nao bloqueada'; EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'OK: chave composta notificacoes'; END;
 BEGIN DELETE FROM rr_empresas WHERE id=a; RAISE EXCEPTION 'Exclusao direta nao bloqueada'; EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'OK: exclusao direta bloqueada por FK'; END;
 IF NOT EXISTS(SELECT 1 FROM rr_vinculos WHERE empresa_id=a) OR NOT EXISTS(SELECT 1 FROM rr_convites WHERE empresa_id=a) THEN RAISE EXCEPTION 'Cascata indevida'; END IF;
 -- Remocao explicita exclusivamente de vinculos e convites ficticios. Nao valida autorizacao da RPC.
 DELETE FROM rr_vinculos WHERE empresa_id=a;
 DELETE FROM rr_convites WHERE empresa_id=a;
 alvo := jsonb_build_object('empresa',(SELECT to_jsonb(x) FROM rr_empresas x WHERE id=a));
 FOREACH t IN ARRAY tabelas LOOP
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text),''[]''::jsonb) FROM rr_lab.%I x WHERE empresa_id=$1',t) INTO depois USING a;
  alvo := alvo || jsonb_build_object(t,depois);
 END LOOP;
 BEGIN
  FOREACH t IN ARRAY tabelas LOOP EXECUTE format('DELETE FROM rr_lab.%I WHERE empresa_id=$1',t) USING a; END LOOP;
  DELETE FROM rr_empresas WHERE id=a AND ambiente_teste AND cnpj IS NULL;
  RAISE EXCEPTION USING ERRCODE='P0002',MESSAGE='Falha intencional de laboratorio';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 IF (SELECT to_jsonb(x) FROM rr_empresas x WHERE id=a) IS DISTINCT FROM alvo->'empresa' THEN RAISE EXCEPTION 'Rollback incompleto da empresa'; END IF;
 FOREACH t IN ARRAY tabelas LOOP
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text),''[]''::jsonb) FROM rr_lab.%I x WHERE empresa_id=$1',t) INTO depois USING a;
  IF depois IS DISTINCT FROM alvo->t THEN RAISE EXCEPTION 'Rollback incompleto em %',t; END IF;
 END LOOP;
 RAISE NOTICE 'OK: rollback estrutural integral apos falha intencional';
 FOREACH t IN ARRAY tabelas LOOP EXECUTE format('DELETE FROM rr_lab.%I WHERE empresa_id=$1',t) USING a; END LOOP;
 DELETE FROM rr_empresas WHERE id=a AND ambiente_teste AND cnpj IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Fixture alvo nao removida'; END IF;
 FOREACH t IN ARRAY tabelas LOOP
  EXECUTE format('SELECT count(*) FROM rr_lab.%I WHERE empresa_id=$1',t) INTO n USING a;
  IF n<>0 THEN RAISE EXCEPTION 'Residuo em %',t; END IF;
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text),''[]''::jsonb) FROM rr_lab.%I x WHERE empresa_id=$1',t) INTO depois USING b;
  IF depois IS DISTINCT FROM antes->t THEN RAISE EXCEPTION 'Empresa protegida alterada em %',t; END IF;
 END LOOP;
 IF (SELECT to_jsonb(x) FROM rr_empresas x WHERE id=b) IS DISTINCT FROM antes->'empresa' OR jsonb_build_object('admin',(SELECT to_jsonb(x) FROM rr_admins x WHERE user_id=u),'usuario',(SELECT to_jsonb(x) FROM rr_lab_auth.users x WHERE id=u),'dispositivo',(SELECT to_jsonb(x) FROM rr_push_dispositivos x WHERE user_id=u)) IS DISTINCT FROM protegido THEN RAISE EXCEPTION 'Dados protegidos alterados'; END IF;
 DELETE FROM rr_empresas WHERE id=a AND ambiente_teste AND cnpj IS NULL;
 IF FOUND THEN RAISE EXCEPTION 'Segunda exclusao alterou registros'; END IF;
 RAISE NOTICE 'OK: ausencia de residuos, outra empresa integralmente preservada, usuario/admin/dispositivo preservados, segunda exclusao sem efeito';
END $$;
ROLLBACK;
