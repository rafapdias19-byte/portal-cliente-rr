import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,rm,readFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {backupLocal} from './rr-backup-supabase-local.mjs';
const id='00000000-0000-4000-8000-000000000002';
const empresa={id,nome:'Empresa fictícia',cnpj:null,ambiente_teste:true};
const path=id+'/teste.txt';
const diagnostic={itens:[{origem:'public.rr_documentos',quantidade:1},{origem:'storage.rr-documentos',quantidade:1}],total:2,revisao_manual:false};
const options={url:'http://127.0.0.1:54321',key:'ficticia',jwt:'ficticio',id,nome:empresa.nome,senha:'senha ficticia de teste com 30 caracteres'};
const json=x=>new Response(JSON.stringify(x),{headers:{'Content-Type':'application/json'}});
function fake({unauthorized=false,wrongCount=false,changed=false,badPath=false}={}){
 let downloads=0;
 return async(url,opts)=>{
  assert.ok(url.startsWith(options.url+'/'));
  assert.equal(opts.headers.Authorization,'Bearer ficticio');
  assert.ok(opts.method===undefined||opts.method==='POST');
  if(url.includes('/rpc/'))return unauthorized?new Response('',{status:403}):json(diagnostic);
  if(url.includes('/rr_empresas?'))return json([empresa]);
  if(url.includes('/rr_documentos?'))return json(wrongCount?[]:[{id:'ficticio',empresa_id:id,arquivo_path:badPath?'outra/pasta.txt':path}]);
  if(url.includes('/storage/v1/'))return new Response(changed&&++downloads>1?'mudou':'arquivo fictício');
  return json([]);
 };
}
test('backup criptografado, verificado e sem sobrescrita',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'rr-backup-test-'));const destino=join(dir,'teste.rrbackup');
 try{
  const r=await backupLocal({...options,destino,transport:fake()});
  assert.equal(r.arquivos,1);assert.equal(r.registros,1);assert.equal(r.somenteBackup,true);assert.match(r.sha256,/^[a-f0-9]{64}$/);
  const b=await readFile(destino,'utf8');assert.ok(!b.includes('Empresa fictícia'));assert.ok(!b.includes('arquivo fictício'));
  await assert.rejects(backupLocal({...options,destino,transport:fake()}),/EEXIST/);
 }finally{await rm(dir,{recursive:true,force:true});}
});
test('recusa ambiente remoto, falta de autorização, contagem, arquivo externo e alteração durante leitura',async()=>{
 const dir=await mkdtemp(join(tmpdir(),'rr-backup-test-'));const destino=join(dir,'teste.rrbackup');
 try{
  await assert.rejects(backupLocal({...options,url:'https://example.invalid',destino,transport:fake()}),/loopback/);
  for(const flags of [{unauthorized:true},{wrongCount:true},{changed:true},{badPath:true}]){
   await assert.rejects(backupLocal({...options,destino,transport:fake(flags)}));
   await assert.rejects(readFile(destino),/ENOENT/);
  }
 }finally{await rm(dir,{recursive:true,force:true});}
});
