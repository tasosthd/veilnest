import {readFileSync,writeFileSync,mkdirSync,copyFileSync} from 'node:fs';
import {join} from 'node:path';
const src='node_modules/flag-icons',dest='renderer/flags';
mkdirSync(dest,{recursive:true});
const data=readFileSync('renderer/countries.js','utf8');
const catalog=JSON.parse(data.match(/Object.freeze\((\[.*\])\.map/)[1]);
const extra={
 sol:'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 90"><path fill="#fff" d="M0 0h120v90H0z"/><path fill="#00843d" d="M0 0h120v30H0z"/><path fill="#d71920" d="M0 60h120v30H0z"/><text x="60" y="19" fill="#fff" font-size="9" text-anchor="middle" direction="rtl">لا إله إلا الله محمد رسول الله</text><path d="m60 32 3.2 9.5h10l-8.1 5.9 3.1 9.6-8.2-5.9-8.2 5.9 3.1-9.6-8.1-5.9h10z"/></svg>',
 cyn:'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 90"><path fill="#fff" d="M0 0h120v90H0z"/><path fill="#e30a17" d="M0 10h120v8H0zM0 72h120v8H0z"/><circle cx="53" cy="45" r="20" fill="#e30a17"/><circle cx="60" cy="45" r="16" fill="#fff"/><path fill="#e30a17" d="m77 35 2.4 7.1h7.5l-6 4.4 2.3 7.1-6.2-4.4-6.1 4.4 2.3-7.1-6-4.4h7.5z"/></svg>'
};
for(const n of catalog){if(!/^[a-z]{2,3}$/.test(n.code))throw Error('Invalid country code');const file=join(dest,n.code+'.svg');if(extra[n.code])writeFileSync(file,extra[n.code]);else copyFileSync(join(src,'flags','4x3',n.code+'.svg'),file)}
copyFileSync(join(src,'LICENSE'),join(dest,'LICENSE.txt'));
console.log('Bundled '+catalog.length+' offline flags');
