const $=id=>document.getElementById(id);
let busy=false;
async function render(){
 const [saved,enabledRulesets]=await Promise.all([chrome.storage.local.get({enabled:true,rulesetReady:true,lastError:''}),chrome.declarativeNetRequest.getEnabledRulesets()]);
 const enabled=saved.enabled!==false,active=enabledRulesets.includes('veilnest_filters')&&saved.rulesetReady!==false;
 $('version').textContent='v'+chrome.runtime.getManifest().version;
 $('dot').className='dot '+(active?'on':'off');
 $('state').textContent=active?'Protection active':enabled?'Protection needs attention':'Protection paused';
 $('detail').textContent=active?'Filtering requests and removing common ad elements':enabled?'The network ruleset could not be activated':'No browser requests are being filtered';
 $('network').textContent=active?'Active':'Off';
 $('cosmetic').textContent=enabled?'Active':'Off';
 $('toggle').textContent=enabled?'Pause protection':'Enable protection';
 $('toggle').disabled=busy;
 $('error').textContent=saved.lastError||'';
}
$('toggle').addEventListener('click',async()=>{
 if(busy)return;busy=true;$('toggle').disabled=true;
 try{const saved=await chrome.storage.local.get({enabled:true});await chrome.storage.local.set({enabled:saved.enabled===false});await new Promise(r=>setTimeout(r,150));}
 catch(error){$('error').textContent=String(error.message||error)}
 finally{busy=false;await render()}
});
render().catch(error=>{$('state').textContent='Could not read protection status';$('error').textContent=String(error.message||error)});
