// Tarefas Diárias — service worker v1.5.2 (confirmacao da troca na tela da crianca)
// Guarda a "casca" do app para abrir rápido e instalar como PWA.
// Os dados (tarefas e pontos) vêm do Supabase e precisam de internet nesta v1.
const CACHE_VERSION = 'tarefas-diarias-v8';
const ARQUIVOS = [
  './',
  './index.html',
  './manifest.webmanifest',
  './icon-192.png',
  './icon-512.png',
  './icon-maskable-512.png',
  './apple-touch-icon.png'
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_VERSION).then((cache) => cache.addAll(ARQUIVOS))
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((nomes) => Promise.all(nomes.filter((n) => n !== CACHE_VERSION).map((n) => caches.delete(n))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);
  // Nunca guarda respostas do Supabase: ponto e confirmação têm que ser ao vivo.
  if (url.hostname.endsWith('.supabase.co')) return;
  if (event.request.method !== 'GET') return;

  // Página principal: tenta a rede primeiro (versão nova entra sem esperar),
  // e usa a cópia guardada se estiver sem internet.
  if (event.request.mode === 'navigate') {
    event.respondWith(
      fetch(event.request)
        .then((resp) => {
          const copia = resp.clone();
          caches.open(CACHE_VERSION).then((cache) => cache.put('./index.html', copia));
          return resp;
        })
        .catch(() => caches.match('./index.html'))
    );
    return;
  }

  // Ícones, manifest e biblioteca: cópia guardada primeiro, rede depois.
  event.respondWith(
    caches.match(event.request).then((guardado) => {
      const rede = fetch(event.request)
        .then((resp) => {
          if (resp.ok) {
            const copia = resp.clone();
            caches.open(CACHE_VERSION).then((cache) => cache.put(event.request, copia));
          }
          return resp;
        })
        .catch(() => guardado);
      return guardado || rede;
    })
  );
});
