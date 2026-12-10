import {deflateSync} from 'node:zlib';
import {join} from 'node:path';
// Raster PNG, not SVG: nativeImage accepts PNG on Windows, macOS and Linux.
const phases=new Set(['disconnected','connected','connecting','disconnecting','error','paused','checking','brand']);
export function trayPhaseFor(state){return state?.phase==='connected'&&state.healthWarning?'checking':phases.has(state?.phase)&&state.phase!=='brand'?state.phase:'disconnected'}
function crc32(bytes){let c=0xffffffff;for(const b of bytes){c^=b;for(let i=0;i<8;i++)c=(c>>>1)^((c&1)?0xedb88320:0)}return(c^0xffffffff)>>>0}
function chunk(type,data){const body=Buffer.concat([Buffer.from(type,'ascii'),data]),n=Buffer.alloc(4),crc=Buffer.alloc(4);n.writeUInt32BE(data.length);crc.writeUInt32BE(crc32(body));return Buffer.concat([n,body,crc])}
function inside(x,y,points){let hit=false;for(let i=0,j=points.length-1;i<points.length;j=i++){const [a,b]=points[i],[c,d]=points[j];if((b>y)!==(d>y)&&x<(c-a)*(y-b)/(d-b)+a)hit=!hit}return hit}
function distance(x,y,a,b,c,d){const t=Math.max(0,Math.min(1,((x-a)*(c-a)+(y-b)*(d-b))/((c-a)**2+(d-b)**2)));return Math.hypot(x-a-t*(c-a),y-b-t*(d-b))}
// Keep the app/installer icon unbadged. The tray uses a high-contrast lock at every DPI.
function rounded(x,y,l,t,r,b,rad){const dx=Math.max(l+rad-x,0,x-(r-rad)),dy=Math.max(t+rad-y,0,y-(b-rad));return x>=l&&x<=r&&y>=t&&y<=b&&Math.hypot(dx,dy)<=rad}
function badgePixel(u,v,phase){
 if(phase==='brand'||!rounded(u,v,.43,.40,.998,.998,.12))return null;
 const x=(u-.43)/.568,y=(v-.40)/.598,closed=phase==='connected',opened=['disconnected','paused','error'].includes(phase);
 const color=closed?[76,231,141]:opened?[255,86,111]:[255,205,105];
 const bg=[28,21,42];
 if(!closed&&!opened){const dash=distance(x,y,.23,.5,.77,.5)<.065;return dash?color:bg}
 // An open shackle is raised on the right, with a visible gap above the lock body.
 const cx=closed?.50:.52,cy=closed?.36:.29,rad=.20,stroke=.067;
 const arc=y<=cy&&Math.abs(Math.hypot(x-cx,y-cy)-rad)<stroke;
 const left=Math.abs(x-(cx-rad))<stroke&&y>=cy&&y<.56;
 const right=Math.abs(x-(cx+rad))<stroke&&y>=cy&&y<(closed?.56:.35);
 const body=rounded(x,y,.16,.51,.84,.91,.075);
 if(body){const hole=Math.hypot(x-.50,y-.66)<.055||distance(x,y,.5,.67,.5,.77)<.033;return hole?bg:color}
 return arc||left||right?color:bg;
}
export function trayPng(size,phase){const rows=Buffer.alloc(size*(1+4*size)),points=[[.18,.25],[.35,.25],[.5,.57],[.65,.25],[.82,.25],[.5,.82]];for(let y=0;y<size;y++)for(let x=0;x<size;x++){let count=0,r=0,g=0,b=0;for(let sy=0;sy<4;sy++)for(let sx=0;sx<4;sx++){const u=(x+(sx+.5)/4)/size,v=(y+(sy+.5)/4)/size;const badge=badgePixel(u,v,phase),base=rounded(u,v,.015,.015,.985,.985,.145);if(!badge&&!base)continue;count++;const mark=inside(u,v,points);const col=badge||(mark?[248,242,255]:[Math.round(100+35*(1-v)),Math.round(57+24*(1-v)),Math.round(185+35*(1-v))]);r+=col[0];g+=col[1];b+=col[2]}const o=y*(1+4*size)+1+4*x;if(count){rows[o]=Math.round(r/count);rows[o+1]=Math.round(g/count);rows[o+2]=Math.round(b/count);rows[o+3]=Math.round(count*255/16)}}const header=Buffer.alloc(13);header.writeUInt32BE(size,0);header.writeUInt32BE(size,4);header[8]=8;header[9]=6;return Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',header),chunk('IDAT',deflateSync(rows)),chunk('IEND',Buffer.alloc(0))])}
// A native Windows ICO file is preferable to a synthesized empty image.
export function trayIco(phase){const sizes=[16,20,24,32,40,48,64,256],parts=sizes.map(s=>trayPng(s,phase)),header=Buffer.alloc(6+16*sizes.length);header.writeUInt16LE(1,2);header.writeUInt16LE(sizes.length,4);let offset=header.length;for(let i=0;i<sizes.length;i++){const pos=6+16*i,s=sizes[i];header[pos]=s===256?0:s;header[pos+1]=header[pos];header.writeUInt16LE(1,pos+4);header.writeUInt16LE(32,pos+6);header.writeUInt32LE(parts[i].length,pos+8);header.writeUInt32LE(offset,pos+12);offset+=parts[i].length}return Buffer.concat([header,...parts])}
export function trayImage(nativeImage,phase,platform,assets){const safe=phases.has(phase)&&phase!=='brand'?phase:'disconnected';if(platform==='win32'&&assets){const image=nativeImage.createFromPath(join(assets,safe+'.ico'));if(!image.isEmpty())return image}const size=platform==='darwin'?18:24;const image=nativeImage.createFromBuffer(trayPng(size,safe),{scaleFactor:1});if(image.isEmpty())throw Error('Tray image is empty');for(const scaleFactor of [2,3])image.addRepresentation({scaleFactor,buffer:trayPng(size*scaleFactor,safe)});return image}
