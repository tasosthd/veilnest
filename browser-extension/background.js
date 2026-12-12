const PREFIX='veilnest_filters_';
let reconcileInFlight=null;

async function readMetadata(){
 const response=await fetch(chrome.runtime.getURL('filter-metadata.json'));
 if(!response.ok)throw Error('Shield filter metadata could not be loaded');
 return response.json();
}

function reconcileProtection(){
 if(reconcileInFlight)return reconcileInFlight;
 reconcileInFlight=(async()=>{
  const manifest=chrome.runtime.getManifest();
  const resources=(manifest.declarative_net_request?.rule_resources||[]).filter(item=>item.id.startsWith(PREFIX));
  if(!resources.length)throw Error('No Veilnest Shield rulesets are installed');
  const metadata=await readMetadata();
  const counts=new Map(metadata.rulesets.map(item=>[item.id,item.ruleCount]));
  const saved=await chrome.storage.local.get({enabled:true});
  const enabled=saved.enabled!==false;
  const current=await chrome.declarativeNetRequest.getEnabledRulesets();
  const currentManaged=current.filter(id=>resources.some(item=>item.id===id));
  if(!enabled){
   if(currentManaged.length)await chrome.declarativeNetRequest.updateEnabledRulesets({disableRulesetIds:currentManaged});
   await chrome.storage.local.set({rulesetReady:false,activeRuleCount:0,totalRuleCount:metadata.networkRules,activeRulesets:[],lastError:''});
   return;
  }
  const selected=new Set(currentManaged);
  const core=resources[0];
  selected.add(core.id);
  let available=0;
  if(typeof chrome.declarativeNetRequest.getAvailableStaticRuleCount==='function'){
   try{available=await chrome.declarativeNetRequest.getAvailableStaticRuleCount()}catch{}
  }
  for(const resource of resources){
   if(selected.has(resource.id))continue;
   const count=counts.get(resource.id)||0;
   if(count>0&&count<=available){selected.add(resource.id);available-=count;}
  }
  const enableIds=[...selected].filter(id=>!current.includes(id));
  const disableIds=currentManaged.filter(id=>!selected.has(id));
  try{
   if(enableIds.length||disableIds.length)await chrome.declarativeNetRequest.updateEnabledRulesets({enableRulesetIds:enableIds,disableRulesetIds:disableIds});
  }catch(error){
   // Keep the guaranteed core ruleset active if other extensions consume the shared pool.
   const now=await chrome.declarativeNetRequest.getEnabledRulesets();
   const extras=now.filter(id=>resources.some(item=>item.id===id)&&id!==core.id);
   if(extras.length)try{await chrome.declarativeNetRequest.updateEnabledRulesets({disableRulesetIds:extras})}catch{}
   if(!now.includes(core.id))try{await chrome.declarativeNetRequest.updateEnabledRulesets({enableRulesetIds:[core.id]})}catch{}
  }
  const actual=await chrome.declarativeNetRequest.getEnabledRulesets();
  const active=metadata.rulesets.filter(item=>actual.includes(item.id));
  const activeRuleCount=active.reduce((sum,item)=>sum+item.ruleCount,0);
  const ready=actual.includes(core.id);
  const partial=activeRuleCount<metadata.networkRules;
  await chrome.storage.local.set({
   rulesetReady:ready,
   activeRuleCount,
   totalRuleCount:metadata.networkRules,
   activeRulesets:active.map(item=>item.id),
   lastError:!ready?'The core filter ruleset could not be enabled.':partial?'Some browser filtering capacity is being used by other extensions. Core protection remains active.':''
  });
 })().finally(()=>{reconcileInFlight=null});
 return reconcileInFlight;
}

async function ensureDefault(){
 const saved=await chrome.storage.local.get('enabled');
 if(typeof saved.enabled!=='boolean')await chrome.storage.local.set({enabled:true});
}
chrome.runtime.onInstalled.addListener(async()=>{
 try{await ensureDefault();await reconcileProtection()}
 catch(error){await chrome.storage.local.set({rulesetReady:false,lastError:String(error.message||error)})}
});
chrome.runtime.onStartup.addListener(()=>reconcileProtection().catch(error=>chrome.storage.local.set({rulesetReady:false,lastError:String(error.message||error)})));
chrome.storage.onChanged.addListener((changes,area)=>{
 if(area==='local'&&Object.hasOwn(changes,'enabled'))reconcileProtection().catch(error=>chrome.storage.local.set({rulesetReady:false,lastError:String(error.message||error)}));
});
reconcileProtection().catch(error=>chrome.storage.local.set({rulesetReady:false,lastError:String(error.message||error)}));
