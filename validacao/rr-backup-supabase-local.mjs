// Integração de backup SOMENTE para Supabase local, sem nenhuma operação de exclusão.
// Node 20+. Não usar dados reais. Não expor JWT/chaves em logs ou argumentos.
import {createCipheriv,createDecipheriv,randomBytes,scryptSync,createHash} from 'node:crypto';
import {writeFile,readFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
const TABLES=['rr_comunicados','rr_convites','rr_documentos','rr_dre','rr_mensagens_clientes','rr_notificacoes_leituras','rr_obrigacoes','rr_orcamentos','rr_planejamentos_tributarios','rr_vinculos'];
const MAX_BYTES=25*1024*1024;
const canonical=v=>Array.isArray(v)?'['+v.map(canonical).join(',')+']':v!==null&&typeof v==='object'?'{'+Object.keys(v).sort().map(k=>JSON.stringify(k)+':'+canonical(v[k])).join(',')+'}':JSON.stringify(v);
const hash=b=>createHash('sha256').update(b).digest('hex');
const requireOk=(v,msg)=>{if(!v)throw new Error(msg);};
export async function backupLocal({url,key,jwt,id,nome,senha,destino,transport=fetch}){
  requireOk(url==='http://127.0.0.1:54321','Apenas Supabase local em loopback permitido');
  requireOk(typeof key==='string'&&key.length>0&&typeof jwt==='string'&&jwt.length>0,'Credenciais locais obrigatórias');
  requireOk(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id),'ID inválido');
  requireOk(typeof nome==='string'&&nome.trim().length>0,'Nome exato obrigatório');
  requireOk(typeof senha==='string'&&senha.length>=24,'Senha de backup de no mínimo 24 caracteres');
  requireOk(typeof destino==='string'&&destino.endsWith('.rrbackup'),'Destino .rrbackup obrigatório');
  const headers={apikey:key,Authorization:'Bearer '+jwt};
  async function request(path,options={}){
    const r=await transport(url+path,{...options,headers:{...headers,...options.headers},redirect:'error',signal:AbortSignal.timeout(30000)});
    requireOk(r.ok,'Consulta local recusada ou indisponível');
    return r;
  }
  async function json(path,options){return (await request(path,options)).json();}
  async function snapshot(){
    // RPC existente verifica auth.uid, admin, MFA AAL2, marcação de teste e ausência de CNPJ.
    const d=await json('/rest/v1/rpc/rr_gestao_empresa_teste_diagnostico',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({p_id:id})});
    requireOk(d&&Array.isArray(d.itens)&&d.revisao_manual===false&&Number.isSafeInteger(d.total)&&d.total>=0,'Diagnóstico indisponível ou exige revisão');
    const counts=new Map();
    for(const item of d.itens){
      requireOk((TABLES.map(t=>'public.'+t).includes(item.origem)||item.origem==='storage.rr-documentos')&&!counts.has(item.origem)&&Number.isSafeInteger(item.quantidade)&&item.quantidade>0,'Dependência desconhecida');
      counts.set(item.origem,item.quantidade);
    }
    requireOk([...counts.values()].reduce((a,b)=>a+b,0)===d.total,'Inventário incoerente');
    // Convites e vínculos requerem revisão separada: não exportar tokens ou usuários de autenticação.
    requireOk(!counts.has('public.rr_convites')&&!counts.has('public.rr_vinculos'),'Convites ou vínculos exigem revisão manual');
    const emp=await json('/rest/v1/rr_empresas?select=*&id=eq.'+id);
    requireOk(Array.isArray(emp)&&emp.length===1&&emp[0].id===id&&emp[0].nome===nome&&emp[0].cnpj===null&&emp[0].ambiente_teste===true,'Empresa inelegível');
    const registros={};
    for(const t of TABLES){
      const expected=counts.get('public.'+t)||0;
      requireOk(expected<=500,'Quantidade excede limite deste protótipo');
      if(t==='rr_convites'||t==='rr_vinculos'){registros[t]=[];continue;}
      const rows=await json('/rest/v1/'+t+'?select=*&empresa_id=eq.'+id+'&limit=501');
      requireOk(Array.isArray(rows)&&rows.length===expected&&rows.every(x=>x.empresa_id===id),'Contagem ou permissão divergente');
      registros[t]=rows.sort((a,b)=>canonical(a).localeCompare(canonical(b)));
    }
    const paths=registros.rr_documentos.map(x=>x.arquivo_path).filter(x=>typeof x==='string'&&x.length>0).sort();
    requireOk(paths.length===(counts.get('storage.rr-documentos')||0)&&new Set(paths).size===paths.length,'Arquivos sem correspondência exigem revisão');
    const arquivos=[];let size=0;
    for(const path of paths){
      const parts=path.split('/');
      requireOk(parts.length>=2&&parts[0]===id&&parts.every(p=>p.length>0&&p!=='.'&&p!=='..'&&!p.includes('\\')),'Caminho de arquivo inválido');
      const r=await request('/storage/v1/object/authenticated/rr-documentos/'+parts.map(encodeURIComponent).join('/'));
      requireOk(r.body&&typeof r.body.getReader==='function','Download sem conteúdo');
      const reader=r.body.getReader();const chunks=[];
      try{
        while(true){const {value,done}=await reader.read();if(done)break;size+=value.byteLength;requireOk(size<=MAX_BYTES,'Limite de backup excedido');chunks.push(Buffer.from(value));}
      }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
      const bytes=Buffer.concat(chunks);
      arquivos.push({path,sha256:hash(bytes),base64:bytes.toString('base64')});
    }
    return {versao:1,empresa:emp[0],registros,arquivos};
  }
  const first=await snapshot(),second=await snapshot();
  const clear=Buffer.from(canonical(first));
  requireOk(canonical(first)===canonical(second),'Dados mudaram durante leitura; backup recusado');
  requireOk(clear.length<=MAX_BYTES*2,'Backup excede limite');
  const salt=randomBytes(16),iv=randomBytes(12),derived=scryptSync(senha,salt,32);
  const cipher=createCipheriv('aes-256-gcm',derived,iv);
  const ciphertext=Buffer.concat([cipher.update(clear),cipher.final()]);
  const out=Buffer.from(JSON.stringify({format:'RR-backup-local-v1',salt:salt.toString('hex'),iv:iv.toString('hex'),tag:cipher.getAuthTag().toString('hex'),ciphertext:ciphertext.toString('base64')}));
  // Exclusivo, sem substituir backup existente; permissões de leitura só para o proprietário em Unix.
  await writeFile(destino,out,{flag:'wx',mode:0o600});
  const saved=await readFile(destino);
  requireOk(hash(saved)===hash(out),'Arquivo salvo divergente');
  const envelope=JSON.parse(saved);
  const dec=createDecipheriv('aes-256-gcm',scryptSync(senha,Buffer.from(envelope.salt,'hex'),32),Buffer.from(envelope.iv,'hex'));
  dec.setAuthTag(Buffer.from(envelope.tag,'hex'));
  const recovered=Buffer.concat([dec.update(Buffer.from(envelope.ciphertext,'base64')),dec.final()]);
  requireOk(recovered.equals(clear),'Recuperação de backup divergente');
  return {sha256:hash(saved),arquivos:first.arquivos.length,registros:Object.values(first.registros).reduce((n,a)=>n+a.length,0),somenteBackup:true};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(resolve(process.argv[1])).href){
  try{
    const result=await backupLocal({url:process.env.RR_LOCAL_URL,key:process.env.RR_LOCAL_KEY,jwt:process.env.RR_LOCAL_JWT,id:process.env.RR_TEST_ID,nome:process.env.RR_TEST_NOME,senha:process.env.RR_BACKUP_PASSWORD,destino:process.env.RR_BACKUP_PATH});
    console.log(JSON.stringify(result));
  }catch{console.error('Backup local não confirmado. Nenhuma exclusão foi executada.');process.exitCode=1;}
}
