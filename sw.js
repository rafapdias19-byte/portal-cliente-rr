/* RR: rede obrigatória. Sem Cache API, dados fiscais, tokens ou PDFs offline. */
self.addEventListener("install", event => { event.waitUntil(self.skipWaiting()); });
self.addEventListener("activate", event => { event.waitUntil(self.clients.claim()); });
self.addEventListener("fetch", event => {
  const request = event.request;
  const url = new URL(request.url);
  // Nunca interceptar OAuth, APIs, PDFs, assets, POSTs ou URLs com parâmetros.
  if (request.method !== "GET" || request.mode !== "navigate" ||
      url.origin !== self.location.origin || url.search ||
      !["/", "/index.html"].includes(url.pathname)) return;
  event.respondWith(fetch(request, {cache: "no-store"}).catch(() => new Response(
    '<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Portal RR — Sem conexão</title><body style="background:#171717;color:#e7c77c;font:18px system-ui;padding:24px"><h1>Portal RR</h1><p>Sem conexão com a internet. Por segurança, os dados contábeis não ficam disponíveis offline.</p><a href="/" style="color:#e7c77c">Tentar novamente</a></body></html>',
    {status:503,headers:{"Content-Type":"text/html; charset=utf-8","Cache-Control":"no-store","Content-Security-Policy":"default-src 'none'; style-src 'unsafe-inline'","Referrer-Policy":"no-referrer"}}
  )));
});
