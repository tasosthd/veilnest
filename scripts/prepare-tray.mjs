import {mkdirSync,writeFileSync} from 'node:fs';import {join} from 'node:path';import {trayIco,trayPng} from '../main/tray-icon.mjs';
mkdirSync('tray-dist',{recursive:true});mkdirSync('assets',{recursive:true});
for(const phase of ['disconnected','connected','connecting','disconnecting','error','paused'])writeFileSync(join('tray-dist',phase+'.ico'),trayIco(phase));
writeFileSync('assets/icon.ico',trayIco('disconnected'));writeFileSync('assets/icon.png',trayPng(512,'disconnected'));
const chunks=[[ 'icp4',16],['icp5',32],['icp6',64],['ic07',128],['ic08',256],['ic09',512],['ic10',1024]].map(([type,size])=>{const png=trayPng(size,'disconnected'),h=Buffer.alloc(8);h.write(type,0,'ascii');h.writeUInt32BE(8+png.length,4);return Buffer.concat([h,png])});const h=Buffer.alloc(8);h.write('icns');h.writeUInt32BE(8+chunks.reduce((n,c)=>n+c.length,0),4);writeFileSync('assets/icon.icns',Buffer.concat([h,...chunks]));
