const RULESET_ID='veilnest_filters';
async function reconcileProtection(){
 const saved=await chrome.storage.local.get({enabled:true});
 const enabled=saved.enabled!==false;
 const current=await chrome.declarativeNetRequest.getEnabledRulesets();
 const active=current.includes(RULESET_ID);
 if(enabled&&!active)await chrome.declarativeNetRequest.updateEnabledRulesets({enableRulesetIds:[RULESET_ID]});
 if(!enabled&&active)await chrome.declarativeNetRequest.updateEnabledRulesets({disableRulesetIds:[RULESET_ID]});
 await chrome.storage.local.set({rulesetReady:true,lastError:''});
}
chrome.runtime.onInstalled.addListener(async()=>{
 const saved=await chrome.storage.local.get('enabled');
 if(typeof saved.enabled!=='boolean')await chrome.storage.local.set({enabled:true});
 try{await reconcileProtection()}catch(error){await chrome.storage.local.set({rulesetReady:false,lastError:String(error.message||error)})}
});
chrome.runtime.onStartup.addListener(()=>reconcileProtection().catch(error=>chrome.storage.local.set({rulesetReady:false,lastError:String(error.message||error)})));
chrome.storage.onChanged.addListener((changes,area)=>{
 if(area==='local'&&Object.hasOwn(changes,'enabled'))reconcileProtection().catch(error=>chrome.storage.local.set({rulesetReady:false,lastError:String(error.message||error)}));
});
