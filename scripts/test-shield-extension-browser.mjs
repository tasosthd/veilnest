import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {mkdtemp,cp,readFile,writeFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {chromium} from '@playwright/test';

const source=join(process.cwd(),'browser-extension','dist');
const temporary=await mkdtemp(join(tmpdir(),'veilnest-shield-smoke-'));
const extension=join(temporary,'extension');
let blockedRequests=0;
const server=createServer((request,response)=>{
 if(request.url==='/blocked'){
  blockedRequests++;
  response.writeHead(200,{'content-type':'text/plain'});
  response.end('This request should have been blocked by Veilnest Shield.');
  return;
 }
 response.writeHead(200,{'content-type':'text/html'});
 response.end('<!doctype html><html><head><title>Veilnest Shield smoke test</title></head><body><main>Shield smoke test</main></body></html>');
});
let context;
try{
 await cp(source,extension,{recursive:true});
 await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(0,'127.0.0.1',resolve)});
 const address=server.address();
 const port=address.port;
 const manifestPath=join(extension,'manifest.json');
 const manifest=JSON.parse(await readFile(manifestPath,'utf8'));
 manifest.declarative_net_request.rule_resources.push({id:'veilnest_smoke_test',enabled:true,path:'smoke-rules.json'});
 await writeFile(manifestPath,JSON.stringify(manifest,null,2)+'\n');
 await writeFile(join(extension,'smoke-rules.json'),JSON.stringify([{
  id:1,
  priority:100,
  action:{type:'block'},
  condition:{urlFilter:'|http://127.0.0.1:'+port+'/blocked|',resourceTypes:['xmlhttprequest']}
 }])+'\n');
 context=await chromium.launchPersistentContext(join(temporary,'profile'),{
  headless:false,
  viewport:{width:1100,height:800},
  args:['--no-sandbox','--disable-dev-shm-usage','--disable-extensions-except='+extension,'--load-extension='+extension]
 });
 let worker=context.serviceWorkers()[0];
 if(!worker)worker=await context.waitForEvent('serviceworker',{timeout:20000});
 assert.ok(worker.url().startsWith('chrome-extension://'),'Shield service worker did not load');
 const ready=await worker.evaluate(async()=>{
  for(let i=0;i<100;i++){
   const [saved,rulesets]=await Promise.all([chrome.storage.local.get({rulesetReady:false,activeRuleCount:0}),chrome.declarativeNetRequest.getEnabledRulesets()]);
   if(saved.rulesetReady&&rulesets.some(id=>id.startsWith('veilnest_filters_')))return {rulesets,activeRuleCount:saved.activeRuleCount};
   await new Promise(resolve=>setTimeout(resolve,100));
  }
  return null;
 });
 assert.ok(ready&&ready.rulesets.includes('veilnest_filters_01'),'Shield background worker did not activate its guaranteed core ruleset: '+JSON.stringify(ready));
 assert.ok(ready.activeRuleCount>0,'Shield reports zero active network rules: '+JSON.stringify(ready));
 console.log('Shield core ruleset active; stored rule count: '+String(ready.activeRuleCount));
 const page=await context.newPage();
 await page.goto('http://127.0.0.1:'+port+'/');
 await page.waitForSelector('#veilnest-shield-cosmetics',{state:'attached',timeout:10000});
 const result=await page.evaluate(async()=>{
  try{const response=await fetch('/blocked');return {blocked:false,status:response.status}}
  catch(error){return {blocked:true,error:String(error)}}
 });
 assert.equal(result.blocked,true,'DNR did not block the controlled test request');
 assert.equal(blockedRequests,0,'The blocked request reached the local test server');
 console.log('Shield browser smoke test passed: service worker active, '+ready.activeRuleCount+' network rules enabled, cosmetic content script injected, and controlled request blocked.');
}finally{
 if(context)await context.close();
 await new Promise(resolve=>server.close(resolve));
 await rm(temporary,{recursive:true,force:true});
}
