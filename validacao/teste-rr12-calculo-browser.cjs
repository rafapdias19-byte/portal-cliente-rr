// Executa o bloco real RR12 em Chromium, sem SDK remoto, credenciais ou dados reais.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {chromium} = require('playwright');
const html = fs.readFileSync('index.html','utf8');
const start=html.indexOf('function rr12Tax('),end=html.indexOf('function rr8PrintReport(',start);
assert.ok(start>=0&&end>start);
const block=html.slice(start,end);
const harness = [
 "const $=id=>document.getElementById(id);",
 "let documentUserId='admin-ficticio',activeUserId=documentUserId,generation=1,busy=false;",
 "const admin={hidden:false};",
 "const rr7Money=n=>new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'}).format(n/100);",
 "const rr7Cents=n=>Math.round(Number(n)*100);",
 "let scopeValid=true;const rr7Context=(o,c,p,g)=>scopeValid&&o===documentUserId&&c==='empresa-ficticia'&&p==='2027-01-01'&&g===generation;",
 "let writes=[];const ensureClientAdmin=async()=>{};",
 "const client={auth:{getUser:async()=>({data:{user:{id:documentUserId}}})},from:()=>({insert:x=>{writes.push(x);return {select:()=>({single:async()=>({data:{...x,id:'rascunho-ficticio'},error:null})})}},select:()=>({eq:()=>({order:()=>({limit:async()=>({data:[],error:null})})})})})};",
 "window.testState={stale:()=>{scopeValid=false;},restore:()=>{scopeValid=true;},writes,clientView:()=>{admin.hidden=true;document.getElementById('root').replaceChildren();rr12Render([],'2027-01-01',document.getElementById('root'));}};"
].join('\n');
(async()=>{
 const browser=await chromium.launch({headless:true});
 try{
  for(const viewport of [{width:1280,height:900},{width:393,height:873}]){
   const page=await browser.newPage({viewport});
   const errors=[];page.on('pageerror',e=>errors.push(e.message));
   await page.route('**/*',route=>route.abort());
   await page.setContent('<select id="rr7Company"><option value="empresa-ficticia">Empresa fictícia</option></select><div id="root"></div>');
   await page.addScriptTag({content:harness+'\n'+block+"\nrr12Render([],'2027-01-01',document.getElementById('root'));"});
   const calc=page.getByRole('button',{name:'Calcular planejamento tributário'});
   const form=page.locator('form');
   const status=form.getByRole('status');
   const pdf=page.getByRole('button',{name:'Salvar relatório tributário em PDF'});
   await calc.click();
   assert.match(await status.textContent(),/Revise \d+ campo/);
   assert.match(await status.textContent(),/Faturamento bruto mensal/);
   assert.equal(await pdf.isDisabled(),true);
   assert.equal(await page.locator('[aria-invalid=true]').count()>0,true);
   const fill=async(label,value)=>page.getByLabel(label,{exact:true}).fill(String(value));
   // Todos os valores abaixo são premissas fictícias, não uma recomendação fiscal.
   const values=[
    ['Faturamento bruto mensal projetado (R$)',100000],
    ['Receita bruta acumulada em 12 meses (RBT12, R$)',1200000],
    ['Compras mensais totais (R$; referência para conferir créditos)',70000],
    ['Folha mensal sujeita aos encargos patronais (R$)',5000],
    ['Tributos mensais atuais comparáveis (R$)',0],
    ['Vendas para empresas B2B (%)',50],
    ['Base mensal de débito CBS/IBS (R$, sem tributos excluídos legalmente)',100000],
    ['Base de compras e despesas com direito a crédito CBS (R$)',70000],
    ['Base de compras e despesas com direito a crédito IBS (R$)',70000],
    ['Base de ICMS ou ISS no regime regular (R$)',100000],
    ['Alíquota de ICMS ou ISS aplicável (%)',20],
    ['Crédito ICMS utilizável (zero para ISS) (R$)',14000],
    ['Encargos patronais fora do DAS, quando devidos (% da folha; inclua RAT/terceiros aplicáveis)',20],
    ['Lucro Real: base mensal equivalente de IRPJ, após ajustes fiscais (R$)',15000],
    ['Lucro Real: base mensal equivalente de CSLL, após ajustes fiscais (R$)',15000]
   ];
   for(const [l,v] of values)await fill(l,v);
   await calc.click();
   assert.match(await status.textContent(),/Cálculo concluído/);
   assert.equal(await pdf.isEnabled(),true);
   assert.equal(await page.getByText('Total mensal:',{exact:false}).count(),4);
   assert.match(await page.locator('#root').innerText(),/8[.,]825,00/);
   assert.equal(await page.evaluate(()=>testState.writes.length),0);
   await fill(values[0][0],0);await calc.click();
   assert.match(await status.textContent(),/faturamento superior a zero/);
   assert.equal(await pdf.isDisabled(),true);
   await fill(values[0][0],100000);await fill(values[1][0],4000000);await calc.click();
   assert.match(await status.textContent(),/RBT12 maior que zero/);
   await fill(values[1][0],1200000);
   await page.evaluate(()=>testState.stale());await calc.click();
   assert.match(await status.textContent(),/Sessão, empresa ou competência alterada/);
   await page.evaluate(()=>testState.restore());
   await page.getByLabel('Modo de cálculo',{exact:true}).selectOption('manual');
   // Valores de manual gerados pelo primeiro cálculo; preencher explicitamente os campos ativos.
   await form.locator('fieldset').evaluateAll(sets=>{for(const s of sets)for(const i of s.querySelectorAll('input'))if(!i.disabled&&!s.disabled&&!i.value)i.value='0';});
   await calc.click();
   assert.match(await status.textContent(),/Cálculo concluído/);
   assert.equal(await page.getByText('Total mensal:',{exact:false}).count(),4);
   assert.equal(await page.evaluate(()=>testState.writes.length),0);
   await page.evaluate(()=>testState.clientView());
   assert.equal(await page.getByRole('button',{name:'Calcular planejamento tributário'}).count(),0);
   assert.equal(await page.getByRole('button',{name:'Salvar simulação como rascunho'}).count(),0);
   assert.deepEqual(errors,[]);
   console.log('OK RR12 '+viewport.width+': campos vazios, cálculo automático e manual, quatro resultados, PDF habilitado, limites, contexto e cliente somente leitura; sem rede.');
   await page.close();
  }
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
