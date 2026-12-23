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

/* Web Push: alerta neutro, sem informações fiscais ou identificação da empresa.
   A assinatura e o envio dependem da integração autorizada com o servidor. */
self.addEventListener("push", event => {
  event.waitUntil(self.registration.showNotification("RR Contabilidade", {
    body: "Você tem uma nova atualização no Portal RR. Abra o portal para consultar.",
    icon: "/pwa/icon-192.png",
    badge: "/pwa/icon-192.png",
    tag: "rr-atualizacao",
    renotify: false
  }));
});
self.addEventListener("notificationclick", event => {
  event.notification.close();
  event.waitUntil((async () => {
    const target = new URL("/", self.location.origin).href;
    const windows = await self.clients.matchAll({type: "window", includeUncontrolled: true});
    for (const win of windows) {
      if (new URL(win.url).origin === self.location.origin && new URL(win.url).pathname === "/" && !new URL(win.url).search && !new URL(win.url).hash) {
        await win.focus();
        return;
      }
    }
    await self.clients.openWindow(target);
  })());
});
