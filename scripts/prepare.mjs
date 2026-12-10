import './prepare-flags.mjs';
import './prepare-tray.mjs';
import {writeFileSync} from 'node:fs';const u=new URL(process.env.VEILNEST_API_URL||'');if(u.protocol!=='https:'||u.pathname!=='/'||u.search||u.hash||u.username||u.password)throw Error('VEILNEST_API_URL must be an HTTPS origin');writeFileSync('renderer/runtime.json',JSON.stringify({apiUrl:u.origin})+'\n');
