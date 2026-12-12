import {convertWithAdguard} from '@ghostery/urlfilter2dnr';
import {createHash} from 'node:crypto';
import {mkdir,writeFile,readFile} from 'node:fs/promises';
import {join} from 'node:path';

const root=process.cwd();
const pkg=JSON.parse(await readFile(join(root,'package.json'),'utf8'));
const arg=process.argv.find(x=>x.startsWith('--version='));
const version=arg?arg.slice('--version='.length):pkg.version;
if(!/^\d+\.\d+\.\d+$/.test(version))throw Error('A stable x.y.z Shield version is required');
const sources=[
 {id:'easylist',url:'https://easylist.to/easylist/easylist.txt'},
 {id:'easyprivacy',url:'https://easylist.to/easylist/easyprivacy.txt'}
];
globalThis.chrome={
 runtime:{lastError:null},
 declarativeNetRequest:{
  isRegexSupported:(_options,callback)=>{const result={isSupported:false};if(typeof callback==='function')callback(result);return Promise.resolve(result)}
 }
};
async function download(source){
 const response=await fetch(source.url,{headers:{'user-agent':'Veilnest-Shield-Builder/1.0','cache-control':'no-cache'},signal:AbortSignal.timeout(45000)});
 if(!response.ok)throw Error('Filter list download failed: '+source.id+' HTTP '+response.status);
 const text=await response.text();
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
  if(!domainPart){if(!exception)output.generic.add(selector);continue}
  for(const entry of domainPart.split(',')){
   const domain=entry.trim().toLowerCase();
   if(!domain||domain.startsWith('~')||!/^(?:[a-z0-9-]+\.)*[a-z0-9-]+$/.test(domain))continue;
   const target=exception?output.exceptions:output.domains;
   if(!target.has(domain))target.set(domain,new Set());
   target.get(domain).add(selector);
  }
 }
}
const downloaded=[];
for(const source of sources)downloaded.push({source,text:await download(source)});
const cosmetics={generic:new Set(),domains:new Map(),exceptions:new Map()};
for(const item of downloaded)parseCosmetics(item.text,cosmetics);
const networkLines=downloaded.flatMap(({text})=>text.split(/\r?\n/).map(x=>x.trim()).filter(line=>
 line&&!line.startsWith('!')&&!line.startsWith('[')&&
 !line.includes('##')&&!line.includes('#@#')&&!line.includes('#?#')&&!line.includes('#$#')&&!line.includes('#%#')
));
if(networkLines.length<5000)throw Error('Too few network filters were downloaded');
const converted=await convertWithAdguard(networkLines,{resourcesPath:'/veilnest'});
const accepted=converted.rules.filter(rule=>{
 if(!rule||!rule.condition||!rule.action)return false;
 if(!['block','allow','allowAllRequests','upgradeScheme'].includes(rule.action.type))return false;
 if(rule.condition.regexFilter)return false;
 return Boolean(rule.condition.urlFilter||rule.condition.requestDomains?.length||rule.condition.initiatorDomains?.length);
});
if(accepted.length<2500)throw Error('Filter conversion produced too few usable network rules: '+accepted.length);
const MAX_RULES=28000;
if(accepted.length>MAX_RULES)throw Error('Converted filter rules exceed the safe 28,000-rule budget ('+accepted.length+'). Review the ruleset allocation instead of silently dropping exceptions.');
const rules=accepted.map((rule,index)=>({...rule,id:index+1,priority:Number.isInteger(rule.priority)&&rule.priority>0?rule.priority:1}));
const domainObject={};
for(const [domain,selectors] of cosmetics.domains)domainObject[domain]=[...selectors].slice(0,120);
const exceptionObject={};
for(const [domain,selectors] of cosmetics.exceptions)exceptionObject[domain]=[...selectors];
const cosmeticData={
 generic:[...cosmetics.generic].slice(0,1800),
 domains:domainObject,
 exceptions:exceptionObject
};
const out=join(root,'browser-extension','dist');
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
 declarative_net_request:{rule_resources:[{id:'veilnest_filters',enabled:true,path:'rules.json'}]},
 content_scripts:[{matches:['http://*/*','https://*/*'],js:['content.js'],run_at:'document_start',all_frames:false}],
 web_accessible_resources:[{resources:['cosmetic.json'],matches:['http://*/*','https://*/*']}]
};
const metadata={version,generatedAt:new Date().toISOString(),sources:downloaded.map(({source,text})=>({id:source.id,url:source.url,sha256:createHash('sha256').update(text).digest('hex'),bytes:Buffer.byteLength(text)})),networkRules:rules.length,cosmeticGeneric:cosmeticData.generic.length,cosmeticDomains:Object.keys(domainObject).length,cosmeticExceptions:Object.keys(exceptionObject).length,converterErrors:converted.errors.length,converterLimitations:converted.limitations.length};
await Promise.all([
 writeFile(join(out,'manifest.json'),JSON.stringify(manifest,null,2)+'\n'),
 writeFile(join(out,'rules.json'),JSON.stringify(rules)+'\n'),
 writeFile(join(out,'cosmetic.json'),JSON.stringify(cosmeticData)+'\n'),
 writeFile(join(out,'filter-metadata.json'),JSON.stringify(metadata,null,2)+'\n'),
 writeFile(join(out,'background.js'),await readFile(join(root,'browser-extension','background.js'))),
 writeFile(join(out,'content.js'),await readFile(join(root,'browser-extension','content.js'))),
 writeFile(join(out,'popup.html'),await readFile(join(root,'browser-extension','popup.html'))),
 writeFile(join(out,'popup.js'),await readFile(join(root,'browser-extension','popup.js'))),
 writeFile(join(out,'popup.css'),await readFile(join(root,'browser-extension','popup.css'))),
 writeFile(join(out,'README.md'),await readFile(join(root,'browser-extension','README.md'))),
 writeFile(join(out,'THIRD-PARTY-NOTICES.md'),await readFile(join(root,'browser-extension','THIRD-PARTY-NOTICES.md')))
]);
console.log(JSON.stringify({version,networkRules:rules.length,cosmeticGeneric:cosmeticData.generic.length,cosmeticDomains:Object.keys(domainObject).length,converterErrors:converted.errors.length,converterLimitations:converted.limitations.length}));
