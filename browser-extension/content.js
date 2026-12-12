(() => {
 'use strict';
 const STYLE_ID='veilnest-shield-cosmetics';
 const YOUTUBE_HOST=/^(?:www\.)?youtube\.com$/i.test(location.hostname);
 const YOUTUBE_CSS=[
  'ytd-ad-slot-renderer','ytd-display-ad-renderer','ytd-promoted-sparkles-web-renderer',
  'ytd-in-feed-ad-layout-renderer','ytd-action-companion-ad-renderer',
  'ytd-companion-slot-renderer','#masthead-ad','#player-ads',
  '.ytp-ad-overlay-container','.ytp-ad-overlay-image','.ytp-ad-text-overlay'
 ];
 let enabled=true,cosmetic={generic:[],domains:{},exceptions:{}},scheduled=false;
 const host=location.hostname.toLowerCase();
 const domainCandidates=[];
 for(let domain=host;domain.includes('.');domain=domain.slice(domain.indexOf('.')+1))domainCandidates.push(domain);
 function selectorsForPage(){
  const selected=[...cosmetic.generic];
  const excluded=new Set();
  for(const domain of domainCandidates)for(const item of cosmetic.exceptions?.[domain]||[])excluded.add(item);
  for(const domain of domainCandidates)selected.push(...(cosmetic.domains?.[domain]||[]));
  return [...new Set(selected.filter(item=>!excluded.has(item)))];
 }
 function installStyle(){
  let style=document.getElementById(STYLE_ID);
  if(!enabled){style?.remove();return}
  if(!style){style=document.createElement('style');style.id=STYLE_ID;(document.head||document.documentElement)?.appendChild(style)}
  if(!style.isConnected)(document.head||document.documentElement)?.appendChild(style);
  const selectors=selectorsForPage();
  if(YOUTUBE_HOST)selectors.push(...YOUTUBE_CSS);
  style.textContent=selectors.map(selector=>selector+'{display:none!important;visibility:hidden!important}').join('\n');
 }
 function skipVisibleYoutubeAd(){
  if(!enabled||!YOUTUBE_HOST)return;
  const skip=document.querySelector('button.ytp-ad-skip-button:not([disabled]),button.ytp-skip-ad-button:not([disabled]),.ytp-ad-skip-button-modern:not([disabled]),.ytp-ad-skip-button-slot button:not([disabled])');
  if(skip&&skip.getAttribute('aria-disabled')!=='true'&&skip.getClientRects().length){try{skip.click()}catch{}}
 }
 function schedule(){
  if(scheduled)return;scheduled=true;
  setTimeout(()=>{scheduled=false;installStyle();skipVisibleYoutubeAd()},180);
 }
 async function start(){
  try{
   const [saved,response]=await Promise.all([chrome.storage.local.get({enabled:true}),fetch(chrome.runtime.getURL('cosmetic.json'))]);
   enabled=saved.enabled!==false;
   if(response.ok)cosmetic=await response.json();
  }catch{enabled=true}
  if(!document.documentElement){
   const rootObserver=new MutationObserver(()=>{if(document.documentElement){rootObserver.disconnect();installStyle()}});
   rootObserver.observe(document,{childList:true,subtree:true});
  }else installStyle();
  if(YOUTUBE_HOST){
   const observer=new MutationObserver(schedule);
   const begin=()=>{if(document.body)observer.observe(document.body,{childList:true,subtree:true,attributes:true,attributeFilter:['class','hidden','style']});schedule()};
   if(document.body)begin();else document.addEventListener('DOMContentLoaded',begin,{once:true});
   window.addEventListener('yt-navigate-finish',schedule,true);
   window.addEventListener('yt-navigate-start',schedule,true);
  }
  chrome.storage.onChanged.addListener((changes,area)=>{
   if(area==='local'&&Object.hasOwn(changes,'enabled')){enabled=changes.enabled.newValue!==false;if(!enabled)document.getElementById(STYLE_ID)?.remove();else schedule()}
  });
 }
 start();
})();
