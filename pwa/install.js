/* RR: instalação opcional. Não altera sessão, permissões ou dados. */
(() => {
  const panel = document.getElementById("rrInstallPanel");
  const button = document.getElementById("rrInstallButton");
  const help = document.getElementById("rrInstallHelp");
  const status = document.getElementById("rrInstallStatus");
  const standalone = window.matchMedia("(display-mode: standalone)");
  let promptEvent = null;
  const installed = () => standalone.matches || navigator.standalone === true;
  const showHelp = () => {
    help.hidden = false;
    button.setAttribute("aria-expanded", "true");
  };
  const refresh = () => { panel.hidden = installed(); };
  window.addEventListener("beforeinstallprompt", event => {
    event.preventDefault();
    promptEvent = event;
    refresh();
  });
  button.addEventListener("click", async () => {
    if (!promptEvent) { showHelp(); return; }
    const event = promptEvent;
    promptEvent = null;
    button.disabled = true;
    try {
      await event.prompt();
      const choice = await event.userChoice;
      status.textContent = choice.outcome === "accepted"
        ? "Solicitação aceita. Siga as instruções do celular para concluir."
        : "Você poderá instalar mais tarde pelo menu do navegador.";
      if (choice.outcome !== "accepted") showHelp();
    } catch {
      showHelp();
      status.textContent = "Use as instruções de instalação do navegador.";
    } finally { button.disabled = false; }
  });
  window.addEventListener("appinstalled", () => {
    promptEvent = null;
    panel.hidden = true;
  });
  if (standalone.addEventListener) standalone.addEventListener("change", refresh);
  refresh();
})();
/* RR: instalação opcional, sem alterar sessão ou permissões. */
if ("serviceWorker" in navigator && window.isSecureContext) {
  window.addEventListener("load", () => {
    navigator.serviceWorker.register("/sw.js", {scope: "/", updateViaCache: "none"}).catch(() => {});
  }, {once: true});
}
