import {convertWithAdguard} from '@ghostery/urlfilter2dnr';
import {RE2} from '@adguard/re2-wasm';
import {createHash} from 'node:crypto';
import {mkdir,writeFile,readFile,rm} from 'node:fs/promises';
import {join} from 'node:path';
import https from 'node:https';

const root=process.cwd();
const pkg=JSON.parse(await readFile(join(root,'package.json'),'utf8'));
const arg=process.argv.find(x=>x.startsWith('--version='));
const version=arg?arg.slice('--version='.length):pkg.version;
if(!/^\d+\.\d+\.\d+$/.test(version))throw Error('A stable x.y.z Shield version is required');

const SOURCES=[
 {id:'easylist',url:'https://easylist.to/easylist/easylist.txt'},
 {id:'easyprivacy',url:'https://easylist.to/easylist/easyprivacy.txt'}
];
const MAX_STATIC_RULES=300000;
const RULES_PER_RULESET=25000;
const MAX_ENABLED_RULESETS=50;
const MAX_REGEX_RULES=1000;
const MAX_GENERIC_SELECTORS=1800;
const MAX_DOMAIN_SELECTORS=120;

globalThis.chrome={
 runtime:{lastError:null},
 declarativeNetRequest:{
  isRegexSupported(options,callback){
   let result;
   try{
    new RE2(options.regex,options.isCaseSensitive?'u':'ui',1990);
    result={isSupported:true};
   }catch(error){
    result={isSupported:false,reason:String(error?.message||error)};
   }
   if(typeof callback==='function')callback(result);
   return Promise.resolve(result);
  }
 }
};

function requestText(url,redirects=0){
 return new Promise((resolve,reject)=>{
  const request=https.get(url,{agent:false,headers:{'user-agent':'Veilnest-Shield-Builder/1.0','accept-encoding':'identity','cache-control':'no-cache'}},response=>{
   const status=response.statusCode||0;
   if([301,302,303,307,308].includes(status)&&response.headers.location){
    response.resume();
    if(redirects>=5){reject(Error('Too many redirects while downloading filter list'));return}
    const next=new URL(response.headers.location,url);
    if(next.protocol!=='https:'){reject(Error('Refusing non-HTTPS filter-list redirect'));return}
    requestText(next.toString(),redirects+1).then(resolve,reject);
    return;
   }
   if(status!==200){response.resume();reject(Error('Filter list download failed: HTTP '+status));return}
   const chunks=[];
   response.on('data',chunk=>chunks.push(Buffer.from(chunk)));
   response.on('end',()=>resolve(Buffer.concat(chunks).toString('utf8')));
   response.on('error',reject);
  });
  request.setTimeout(45000,()=>request.destroy(Error('Filter list download timed out')));
  request.on('error',reject);
 });
}
async function download(source){
 const text=await requestText(source.url);
 if(text.length<100000||!text.includes('[Adblock Plus'))throw Error('Filter list is unexpectedly small or malformed: '+source.id);
 return text;
}

function isSafeSelector(selector){
 return selector.length>0&&selector.length<=450&&!/[{}<>\r\n]/.test(selector)&&
  !/:has-text\(|:contains\(|:matches-css\(|:xpath\(|:remove\b|:upward\(|:style\(|:matches-path\(|:matches-prop\(|:watch-attr\(/i.test(selector);
}

function parseCosmetics(text,output){
 for(const raw of text.split(/\r?\n/)){
  const line=raw.trim();
  if(!line||line.startsWith('!')||line.startsWith('['))continue;
  const exceptionAt=line.indexOf('#@#');
  const normalAt=line.indexOf('##');
  const at=exceptionAt>=0?exceptionAt:normalAt;
  if(at<0)continue;
  const exception=exceptionAt>=0,marker=exception?'#@#':'##';
  const selector=line.slice(at+marker.length).trim();
  if(!isSafeSelector(selector))continue;
  const domainPart=line.slice(0,at).trim();
  if(!domainPart){
   if(!exception)output.generic.add(selector);
   continue;
  }
  const domains=domainPart.split(',').map(x=>x.trim().toLowerCase());
  // Negated-domain cosmetic rules need a richer selector model. Skip the whole
  // rule rather than accidentally hiding elements on an excluded domain.
  if(domains.some(domain=>domain.startsWith('~')))continue;
  for(const domain of domains){
   if(!domain||!/^(?:[a-z0-9-]+\.)+[a-z0-9-]+$/.test(domain))continue;
   const target=exception?output.exceptions:output.domains;
   if(!target.has(domain))target.set(domain,new Set());
   target.get(domain).add(selector);
  }
 }
}

const downloaded=[];
for(const source of SOURCES)downloaded.push({source,text:await download(source)});
const cosmetics={generic:new Set(),domains:new Map(),exceptions:new Map()};
for(const item of downloaded)parseCosmetics(item.text,cosmetics);

const networkLines=downloaded.flatMap(({text})=>text.split(/\r?\n/).map(x=>x.trim()).filter(line=>
 line&&!line.startsWith('!')&&!line.startsWith('[')&&
 !line.includes('##')&&!line.includes('#@#')&&!line.includes('#?#')&&!line.includes('#$#')&&!line.includes('#%#')
));
if(networkLines.length<5000)throw Error('Too few network filters were downloaded');

const converted=await convertWithAdguard(networkLines,{resourcesPath:'/veilnest'});
const supportedActions=new Set(['block','allow','allowAllRequests','upgradeScheme','modifyHeaders','redirect']);
const accepted=converted.rules.filter(rule=>{
 if(!rule?.condition||!rule?.action||!supportedActions.has(rule.action.type))return false;
 const condition=rule.condition;
 if(!condition.urlFilter&&!condition.regexFilter&&!condition.requestDomains?.length&&!condition.initiatorDomains?.length)return false;
 if(rule.action.type==='redirect'){
  const redirect=rule.action.redirect||{};
  // Extension-path redirects require bundled scriptlet resources. Keep only
  // self-contained redirects until those resources are packaged and tested.
  if(redirect.extensionPath||(!redirect.url&&!redirect.transform))return false;
 }
 if(rule.action.type==='modifyHeaders'){
  const action=rule.action;
  if(!action.requestHeaders?.length&&!action.responseHeaders?.length)return false;
 }
 return true;
});
if(accepted.length<2500)throw Error('Too few usable network rules were converted: '+accepted.length);
if(accepted.length>MAX_STATIC_RULES)throw Error('Converted filter rules exceed the conservative 300,000-rule static budget ('+accepted.length+').');
const regexRules=accepted.filter(rule=>rule.condition.regexFilter);
if(regexRules.length>MAX_REGEX_RULES)throw Error('Converted rules contain '+regexRules.length+' regex filters; Chromium permits at most 1,000 static regex rules.');
for(const rule of regexRules)if(Buffer.byteLength(rule.condition.regexFilter,'utf8')>2000)throw Error('A converted regex exceeds Chromium safe length limits.');

const actionRank={allow:0,allowAllRequests:1,block:2,upgradeScheme:3,modifyHeaders:4,redirect:5};
accepted.sort((a,b)=>{
 const priorityA=Number.isInteger(a.priority)&&a.priority>0?a.priority:1;
 const priorityB=Number.isInteger(b.priority)&&b.priority>0?b.priority:1;
 return priorityB-priorityA||(actionRank[a.action.type]??9)-(actionRank[b.action.type]??9);
});

const rulesets=[];
for(let offset=0;offset<accepted.length;offset+=RULES_PER_RULESET){
 const index=rulesets.length+1;
 const suffix=String(index).padStart(2,'0');
 const id='veilnest_filters_'+suffix;
 const path='rules-'+suffix+'.json';
 const rules=accepted.slice(offset,offset+RULES_PER_RULESET).map((rule,index)=>({
  ...rule,
  id:index+1,
  priority:Number.isInteger(rule.priority)&&rule.priority>0?rule.priority:1
 }));
 rulesets.push({id,path,ruleCount:rules.length,rules});
}
if(rulesets.length>MAX_ENABLED_RULESETS)throw Error('Too many static rulesets were generated for Chromium.');
const genericAll=[...cosmetics.generic];
const genericIncluded=genericAll.slice(0,MAX_GENERIC_SELECTORS);
const domainObject={};
let cosmeticDomainSelectorsTotal=0,cosmeticDomainSelectorsIncluded=0;
for(const [domain,selectors] of cosmetics.domains){
 const all=[...selectors];
 cosmeticDomainSelectorsTotal+=all.length;
 const included=all.slice(0,MAX_DOMAIN_SELECTORS);
 cosmeticDomainSelectorsIncluded+=included.length;
 if(included.length)domainObject[domain]=included;
}
const exceptionObject={};
for(const [domain,selectors] of cosmetics.exceptions)exceptionObject[domain]=[...selectors];
const cosmeticData={generic:genericIncluded,domains:domainObject,exceptions:exceptionObject};
const out=join(root,'browser-extension','dist');
await rm(out,{recursive:true,force:true});
await mkdir(out,{recursive:true});

const manifest={
 manifest_version:3,
 name:'Veilnest Shield',
 short_name:'Veilnest Shield',
 description:'Local ad and tracker filtering by Veilnest. No VPN connection required.',
 version,
 minimum_chrome_version:'120',
 permissions:['declarativeNetRequest','storage'],
 host_permissions:['http://*/*','https://*/*'],
 background:{service_worker:'background.js'},
 action:{default_title:'Veilnest Shield',default_popup:'popup.html'},
 declarative_net_request:{
  rule_resources:rulesets.map((ruleset,index)=>({id:ruleset.id,enabled:index===0,path:ruleset.path}))
 },
 content_scripts:[{matches:['http://*/*','https://*/*'],js:['content.js'],run_at:'document_start',all_frames:false}],
 web_accessible_resources:[{resources:['cosmetic.json'],matches:['http://*/*','https://*/*']}]
};
const actionCounts={};
for(const rule of accepted)actionCounts[rule.action.type]=(actionCounts[rule.action.type]||0)+1;
const metadata={
 version,
 generatedAt:new Date().toISOString(),
 sources:downloaded.map(({source,text})=>({id:source.id,url:source.url,sha256:createHash('sha256').update(text).digest('hex'),bytes:Buffer.byteLength(text)})),
 networkRules:accepted.length,
 regexRules:regexRules.length,
 actionCounts,
 rulesets:rulesets.map(({id,path,ruleCount})=>({id,path,ruleCount})),
 cosmeticGeneric:cosmeticData.generic.length,
 cosmeticGenericTotal:genericAll.length,
 cosmeticGenericOmitted:Math.max(0,genericAll.length-genericIncluded.length),
 cosmeticDomains:Object.keys(domainObject).length,
 cosmeticDomainSelectorsTotal,
 cosmeticDomainSelectorsIncluded,
 cosmeticDomainSelectorsOmitted:Math.max(0,cosmeticDomainSelectorsTotal-cosmeticDomainSelectorsIncluded),
 cosmeticExceptions:Object.keys(exceptionObject).length,
 converterErrors:converted.errors.length,
 converterErrorSamples:converted.errors.slice(0,20),
 converterLimitations:converted.limitations.length
};
await Promise.all([
 writeFile(join(out,'manifest.json'),JSON.stringify(manifest,null,2)+'\n'),
 writeFile(join(out,'cosmetic.json'),JSON.stringify(cosmeticData)+'\n'),
 writeFile(join(out,'filter-metadata.json'),JSON.stringify(metadata,null,2)+'\n'),
 writeFile(join(out,'background.js'),await readFile(join(root,'browser-extension','background.js'))),
 writeFile(join(out,'content.js'),await readFile(join(root,'browser-extension','content.js'))),
 writeFile(join(out,'popup.html'),await readFile(join(root,'browser-extension','popup.html'))),
 writeFile(join(out,'popup.js'),await readFile(join(root,'browser-extension','popup.js'))),
 writeFile(join(out,'popup.css'),await readFile(join(root,'browser-extension','popup.css'))),
 writeFile(join(out,'README.md'),await readFile(join(root,'browser-extension','README.md'))),
 writeFile(join(out,'THIRD-PARTY-NOTICES.md'),await readFile(join(root,'browser-extension','THIRD-PARTY-NOTICES.md'))),
 ...rulesets.map(ruleset=>writeFile(join(out,ruleset.path),JSON.stringify(ruleset.rules)+'\n'))
]);
console.log(JSON.stringify({
 version,
 networkRules:accepted.length,
 rulesets:rulesets.map(({id,ruleCount})=>({id,ruleCount})),
 regexRules:regexRules.length,
 actionCounts,
 cosmeticGeneric:cosmeticData.generic.length,
 cosmeticGenericTotal:genericAll.length,
 cosmeticGenericOmitted:Math.max(0,genericAll.length-genericIncluded.length),
 cosmeticDomains:Object.keys(domainObject).length,
 cosmeticDomainSelectorsTotal,
 cosmeticDomainSelectorsIncluded,
 cosmeticDomainSelectorsOmitted:Math.max(0,cosmeticDomainSelectorsTotal-cosmeticDomainSelectorsIncluded),
 converterErrors:converted.errors.length,
 converterLimitations:converted.limitations.length
}));
