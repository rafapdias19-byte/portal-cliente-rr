// Teste isolado do manipulador real da interface; RPC e DOM simulados.
// Não conecta ao Supabase, não usa credenciais e não altera dados reais.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const html = fs.readFileSync('index.html', 'utf8');
const start = html.indexOf(' if(testFlags.has(c.id)){');
const end = html.indexOf("\n $('companyList').append(li);", start);
assert.ok(start >= 0 && end > start, 'Bloco de gestão não localizado');
const block = new vm.Script(html.slice(start, end));
async function scenario({marked=false, cnpj=null, action='Marcar como teste', prompts=['Empresa fictícia',' Motivo fictício '], confirm=true, error=null, data=null, adminError=false, stale=false, hidden=false, busy=false}={}) {
  const nodes=[], calls=[], alerts=[], status={textContent:''};
  let rendered=0, finished=0, adminChecks=0;
  const c={id:'empresa-ficticia',nome:'Empresa fictícia',cnpj};
  const context=vm.createContext({
    c, testFlags:new Map([[c.id,marked]]), li:{append:(...n)=>nodes.push(...n)},
    document:{},
    window:{prompt:()=>prompts.shift(),confirm:()=>confirm,alert:m=>alerts.push(m)},
    busy,activeUserId:'admin',user:{id:'admin'},admin:{hidden},current:1,generation:stale?2:1,
    setBusy:()=>{},finish:()=>{finished++},render:async()=>{rendered++},
    ensureClientAdmin:async()=>{adminChecks++;if(adminError)throw {code:'42501'}},
    client:{rpc:async(name,args)=>{calls.push({name,args:JSON.parse(JSON.stringify(args))});return {error,data}}},
    rrFilterValue:c.id,rrFilterOwner:'admin',$:()=>status
  });
  context.document.createElement=()=>{const n={style:{},setAttribute(){}};n.addEventListener=(event,fn)=>{assert.equal(event,'click');n.click=fn};return n};
  block.runInContext(context);
  const button=nodes.find(n=>n.textContent===action);
  if(button)await button.click();
  return {nodes,calls,alerts,status,rendered,finished,adminChecks,context,button};
}
(async()=>{
  let t=await scenario();
  assert.deepEqual(t.calls,[{name:'rr_gestao_empresa_teste',args:{p_id:'empresa-ficticia',p_acao:'marcar_teste',p_nome_confirmado:'Empresa fictícia',p_motivo:'Motivo fictício'}}]);
  assert.equal(t.rendered,1);assert.equal(t.finished,1);assert.equal(t.adminChecks,1);assert.match(t.alerts[0],/marcada como teste/);
  t=await scenario({prompts:['Nome errado']});assert.equal(t.calls.length,0);assert.match(t.alerts[0],/Nome diferente/);
  t=await scenario({prompts:['Empresa fictícia','x']});assert.equal(t.calls.length,0);assert.match(t.alerts[0],/motivo entre/);
  t=await scenario({confirm:false});assert.equal(t.calls.length,0);
  t=await scenario({marked:true,action:'Excluir empresa de teste',error:{code:'P0001'}});assert.equal(t.calls.length,1);assert.equal(t.rendered,0);assert.match(t.alerts[0],/vinculados/);assert.equal(t.context.rrFilterValue,'empresa-ficticia');
  t=await scenario({marked:true,action:'Excluir empresa de teste'});assert.equal(t.calls[0].args.p_acao,'excluir_teste');assert.equal(t.context.rrFilterValue,'');assert.equal(t.rendered,1);
  t=await scenario({marked:true,action:'Desmarcar teste'});assert.equal(t.calls[0].args.p_acao,'desmarcar_teste');assert.match(t.alerts[0],/removida/);
  t=await scenario({cnpj:'CNPJ-ficticio'});assert.equal(t.button,undefined);assert.equal(t.calls.length,0);
  t=await scenario({marked:true,cnpj:'CNPJ-ficticio',action:'Excluir empresa de teste'});assert.equal(t.button,undefined);
  t=await scenario({adminError:true});assert.equal(t.calls.length,0);assert.match(t.alerts[0],/Acesso administrativo negado/);
  for(const opts of [{stale:true},{hidden:true},{busy:true}]){t=await scenario(opts);assert.equal(t.calls.length,0);assert.equal(t.adminChecks,0);}
  t=await scenario({marked:true,action:'Consultar registros vinculados',data:{itens:[{origem:'public.rr_documentos',quantidade:1}],total:1,sem_vinculos:false,revisao_manual:false}});assert.equal(t.calls.length,1);assert.equal(t.calls[0].name,'rr_gestao_empresa_teste_diagnostico');assert.equal(t.rendered,0);assert.ok(t.nodes.some(n=>n.textContent?.includes('Documentos: 1')));
  t=await scenario({marked:true,action:'Consultar registros vinculados',data:{itens:[],total:0,sem_vinculos:true}});assert.ok(t.nodes.some(n=>n.textContent?.includes('Nenhum vínculo')));
  t=await scenario({marked:true,action:'Consultar registros vinculados',error:{code:'P0001'}});assert.ok(t.nodes.some(n=>n.textContent?.includes('Nenhum registro foi alterado')));assert.equal(t.rendered,0);
  t=await scenario({marked:true,cnpj:'CNPJ-ficticio',action:'Consultar registros vinculados'});assert.equal(t.button,undefined);assert.equal(t.calls.length,0);
  t=await scenario({marked:true,action:'Consultar registros vinculados',adminError:true});assert.equal(t.calls.length,0);assert.ok(t.nodes.some(n=>n.textContent?.includes('Acesso administrativo negado')));
  console.log('OK: interface, RPC simulado, confirmações, permissões e mensagens');
})().catch(e=>{console.error(e);process.exitCode=1});
