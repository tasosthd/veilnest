const $=id=>document.getElementById(id);
let busy=false;
async function render(){
 const [saved,enabledRulesets,response]=await Promise.all([
  chrome.storage.local.get({enabled:true,rulesetReady:true,lastError:''}),
  chrome.declarativeNetRequest.getEnabledRulesets(),
  fetch(chrome.runtime.getURL('filter-metadata.json'))
 ]);
 if(!response.ok)throw Error('Could not read Shield filter metadata');
 const metadata=await response.json();
 const enabled=saved.enabled!==false;
 const activeRulesets=metadata.rulesets.filter(item=>enabledRulesets.includes(item.id));
 const activeRules=activeRulesets.reduce((sum,item)=>sum+item.ruleCount,0);
 const totalRules=metadata.networkRules;
 const coreActive=metadata.rulesets.length>0&&enabledRulesets.includes(metadata.rulesets[0].id);
 const active=enabled&&coreActive&&saved.rulesetReady!==false;
 $('version').textContent='v'+chrome.runtime.getManifest().version;
 $('dot').className='dot '+(active?'on':'off');
 $('state').textContent=active?(activeRules<totalRules?'Protection active · partial capacity':'Protection active'):enabled?'Protection needs attention':'Protection paused';
 $('detail').textContent=active?activeRules.toLocaleString()+' of '+totalRules.toLocaleString()+' network rules active':enabled?'The core network ruleset could not be activated':'No browser requests are being filtered';
 $('network').textContent=active?activeRules.toLocaleString()+' rules':'Off';
 $('cosmetic').textContent=enabled?'Active':'Off';
 $('toggle').textContent=enabled?'Pause protection':'Enable protection';
 $('toggle').disabled=busy;
 $('error').textContent=saved.lastError||'';
}
$('toggle').addEventListener('click',async()=>{
 if(busy)return;busy=true;$('toggle').disabled=true;
 try{const saved=await chrome.storage.local.get({enabled:true});await chrome.storage.local.set({enabled:saved.enabled===false});await new Promise(r=>setTimeout(r,300));}
 catch(error){$('error').textContent=String(error.message||error)}
 finally{busy=false;await render()}
});
render().catch(error=>{$('state').textContent='Could not read protection status';$('error').textContent=String(error.message||error)});
