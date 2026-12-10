const CACHE='aihub-pro-aurora-v11';
const scope=new URL(self.registration.scope);
const assets=['./','./index.html','./manifest.json','./icon-192.png','./icon-512.png'];
const allowed=new Set(assets.map(p=>new URL(p,scope).pathname));
self.addEventListener('install',e=>{e.waitUntil(caches.open(CACHE).then(c=>c.addAll(assets)).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(Promise.all([self.clients.claim(),caches.keys().then(ks=>Promise.all(ks.filter(k=>k.startsWith('aihub-pro-')&&k!==CACHE).map(k=>caches.delete(k))))]))});
self.addEventListener('fetch',e=>{const u=new URL(e.request.url);if(e.request.method!=='GET'||u.origin!==scope.origin||!u.pathname.startsWith(scope.pathname))return;
if(u.pathname===new URL('admin.html',scope).pathname){e.respondWith(fetch(e.request,{cache:'no-store'}));return;}
if(!allowed.has(u.pathname))return;
if(e.request.mode==='navigate'){e.respondWith(fetch(e.request,{cache:'no-cache'}).catch(()=>caches.match(e.request,{ignoreSearch:true}).then(r=>r||Response.error())));return;}
e.respondWith(caches.match(e.request).then(r=>r||fetch(e.request)))});
