import {readFile} from 'node:fs/promises';import {join} from 'node:path';import {homedir} from 'node:os';import https from 'node:https';
// Only retry read-only startup probes on transient transport failures; never retry a mutation or bypass TLS.
export async function waitForHelper(status,{attempts=12,pause=ms=>new Promise(r=>setTimeout(r,ms))}={}){
 for(let i=0;i<attempts;i++){
  try{return await status()}catch(e){
   if(!['ECONNREFUSED','ECONNRESET','ETIMEDOUT','EPIPE'].includes(e.code)||i===attempts-1)throw e;
   await pause(Math.min(500*(i+1),1500));
  }
 }
}
// Report only fixed diagnostic codes; never log tokens, certificates or private keys.
export function helperTransportError(code){
 const safe=typeof code==='string'&&/^[A-Z0-9_]{1,60}$/.test(code)?code:'UNKNOWN';
 const tls=/CERT|TLS|SSL|VERIFY|SELF_SIGNED/.test(safe);
 const message=tls?'VPN service certificate verification failed. Repair with the latest installer.':safe==='ECONNREFUSED'?'Local VPN service is not listening. Restart Windows or repair Veilnest.':safe==='ETIMEDOUT'?'Local VPN service timed out. Try again or restart Veilnest.':'Local VPN service connection failed. Restart Veilnest or repair the installation.';
 return Object.assign(Error(message+' ('+safe+')'),{code:safe});
}
export function createHelper(test){if(test){let up=false;return {simulated:true,async connect(){up=true},async disconnect(){up=false},async status(){return {up,handshake:up}}}}
 const dir=process.platform==='win32'?join(process.env.LOCALAPPDATA||homedir(),'Veilnest'):join(homedir(),'Library','Application Support','Veilnest');
 const machine=process.platform==='win32'?join(process.env.ProgramW6432||process.env.ProgramFiles||'C:\\Program Files','VeilnestHelper','client'):null;
 const credentials=async()=>{if(machine){try{return await Promise.all([readFile(join(machine,'helper-token'),'utf8'),readFile(join(machine,'helper-cert.pem'))])}catch(e){if(e.code!=='ENOENT')throw e}}return Promise.all([readFile(join(dir,'helper-token'),'utf8'),readFile(join(dir,'helper-cert.pem'))])};
 const call=async(action,body={})=>{let token,ca;try{[token,ca]=await credentials();token=token.trim()}catch(e){const code=e?.code==='EACCES'||e?.code==='EPERM'?'HELPER_ACCESS_DENIED':'HELPER_CREDENTIALS_MISSING';throw Object.assign(Error('VPN service credentials '+(code==='HELPER_ACCESS_DENIED'?'are inaccessible to this Windows user.':'could not be read.')+' Repair using the latest installer. ('+code+')'),{code})}if(!/^[a-f0-9]{64}$/.test(token))throw Error('VPN installation credentials are invalid. Repair Veilnest.');return new Promise((resolve,reject)=>{const payload=JSON.stringify(body);const r=https.request({hostname:'127.0.0.1',port:47683,path:'/'+action,method:'POST',agent:false,ca,rejectUnauthorized:true,minVersion:'TLSv1.3',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json','Content-Length':Buffer.byteLength(payload)},timeout:action==='status'?12000:45000},res=>{let s='';res.on('data',x=>{s+=x;if(s.length>8192)r.destroy()});res.on('end',()=>{try{const d=JSON.parse(s);if(res.statusCode===401)reject(Object.assign(Error('VPN service credentials do not match. Repair Veilnest. (HELPER_UNAUTHORIZED)'),{code:'HELPER_UNAUTHORIZED'}));else if(res.statusCode!==200)reject(Error(d.error||'VPN service rejected request'));else resolve(d)}catch{reject(Error('Invalid VPN service response'))}})});r.on('error',e=>reject(helperTransportError(e.code)));r.on('timeout',()=>r.destroy(Object.assign(Error('VPN service timed out'),{code:'ETIMEDOUT'})));r.end(payload)})};
 return {connect:(config,kill)=>call('connect',{config,kill}),disconnect:()=>call('disconnect'),status:()=>call('status'),shieldStatus:()=>call('shield-status'),shieldSet:level=>call('shield-set',{level}),localShieldStatus:()=>call('local-shield-status'),localShieldSet:enabled=>call('local-shield-set',{enabled}),ready:()=>waitForHelper(()=>call('status'))};
}
