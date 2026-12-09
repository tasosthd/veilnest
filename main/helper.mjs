import {readFile} from 'node:fs/promises';import {join} from 'node:path';import {homedir} from 'node:os';import https from 'node:https';
// Only retry read-only startup probes on transient transport failures; never retry a mutation or bypass TLS.
export async function waitForHelper(status,{attempts=8,pause=ms=>new Promise(r=>setTimeout(r,ms))}={}){
 for(let i=0;i<attempts;i++){
  try{return await status()}catch(e){
   if(!['ECONNREFUSED','ECONNRESET','ETIMEDOUT','EPIPE'].includes(e.code)||i===attempts-1)throw e;
   await pause(500);
  }
 }
}
export function createHelper(test){if(test){let up=false;return {simulated:true,async connect(){up=true},async disconnect(){up=false},async status(){return {up,handshake:up}}}}
 const dir=process.platform==='win32'?join(process.env.LOCALAPPDATA||homedir(),'Veilnest'):join(homedir(),'Library','Application Support','Veilnest');
 const machine=process.platform==='win32'?join(process.env.ProgramW6432||process.env.ProgramFiles||'C:\\Program Files','VeilnestHelper','client'):null;
 const credentials=async()=>{if(machine){try{return await Promise.all([readFile(join(machine,'helper-token'),'utf8'),readFile(join(machine,'helper-cert.pem'))])}catch(e){if(e.code!=='ENOENT')throw e}}return Promise.all([readFile(join(dir,'helper-token'),'utf8'),readFile(join(dir,'helper-cert.pem'))])};
 const call=async(action,body={})=>{let token,ca;try{[token,ca]=await credentials();token=token.trim()}catch{throw Error('VPN connection service unavailable. Repair Veilnest by running the latest installer.')}if(!/^[a-f0-9]{64}$/.test(token))throw Error('VPN installation credentials are invalid. Repair Veilnest.');return new Promise((resolve,reject)=>{const payload=JSON.stringify(body);const r=https.request({hostname:'127.0.0.1',port:47683,path:'/'+action,method:'POST',ca,rejectUnauthorized:true,minVersion:'TLSv1.3',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json','Content-Length':Buffer.byteLength(payload)},timeout:action==='status'?4000:45000},res=>{let s='';res.on('data',x=>{s+=x;if(s.length>8192)r.destroy()});res.on('end',()=>{try{const d=JSON.parse(s);if(res.statusCode!==200)reject(Error(d.error||'VPN service rejected request'));else resolve(d)}catch{reject(Error('Invalid VPN service response'))}})});r.on('error',e=>reject(Object.assign(Error('VPN connection service unavailable. Restart Veilnest or repair the installation.'),{code:e.code})));r.on('timeout',()=>r.destroy(Object.assign(Error('VPN service timed out'),{code:'ETIMEDOUT'})));r.end(payload)})};
 return {connect:(config,kill)=>call('connect',{config,kill}),disconnect:()=>call('disconnect'),status:()=>call('status'),ready:()=>waitForHelper(()=>call('status'))};
}
