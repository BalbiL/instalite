// @version 1.0.0
// Instalite JS — Bloque le flux infini /reels/ et l'onglet Reels,
// tout en autorisant un Reel unique reçu en DM (/reel/<id>/) sans scroll au suivant.

(function () {
  "use strict";

  if (window.__INSTALITE_LOADED__) return;
  window.__INSTALITE_LOADED__ = true;

  let activeSingleReelId = null;
  let lastTouchY = null;
  let cleanupScheduled = false;

  function isBlockedReelsPath(pathname) {
    if (!pathname) return false;
    const p = pathname.toLowerCase();
    // Flux global /reels ou /reels/...
    if (/^\/reels(\/|$)/.test(p)) return true;
    // Onglet Reels sur un profil /<username>/reels/
    if (/^\/[^/]+\/reels(\/|$)/.test(p)) return true;
    return false;
  }

  function extractSingleReelId(pathname) {
    if (!pathname) return null;
    const match = pathname.match(/^\/reel\/([^/?#]+)/i);
    return match ? match[1] : null;
  }

  function redirectHome() {
    try {
      if (window.location.pathname !== "/") {
        window.location.replace("https://www.instagram.com/");
      }
    } catch (_) {
      window.location.href = "https://www.instagram.com/";
    }
  }

  function enforceRoutePolicy() {
    const pathname = window.location.pathname || "/";

    // 1. Blocage radical du flux infini /reels/ et des onglets Reels
    if (isBlockedReelsPath(pathname)) {
      activeSingleReelId = null;
      document.documentElement.removeAttribute("data-instalite-single-reel");
      redirectHome();
      return;
    }

    // 2. Gestion d'un Reel unique (ex: envoyé en DM -> /reel/<id>/)
    const reelId = extractSingleReelId(pathname);
    if (reelId) {
      if (activeSingleReelId && activeSingleReelId !== reelId) {
        // Tentative de passage automatique ou par scroll à un autre Reel -> sortie !
        activeSingleReelId = null;
        document.documentElement.removeAttribute("data-instalite-single-reel");
        redirectHome();
        return;
      }
      activeSingleReelId = reelId;
      document.documentElement.setAttribute("data-instalite-single-reel", "true");
    } else {
      activeSingleReelId = null;
      document.documentElement.removeAttribute("data-instalite-single-reel");
    }
  }

  // Empêche le scroll vertical sur un Reel unique (sauf dans un tiroir de commentaires/dialog)
  function isInsideScrollableOverlay(target) {
    if (!target || typeof target.closest !== "function") return false;
    return Boolean(target.closest('[role="dialog"], [aria-modal="true"]'));
  }

  window.addEventListener(
    "touchstart",
    function (e) {
      if (!activeSingleReelId) return;
      if (e.touches && e.touches.length === 1) {
        lastTouchY = e.touches[0].clientY;
      }
    },
    { passive: true, capture: true }
  );

  window.addEventListener(
    "touchmove",
    function (e) {
      if (!activeSingleReelId) return;
      if (isInsideScrollableOverlay(e.target)) return;
      if (e.touches && e.touches.length === 1 && lastTouchY !== null) {
        const dy = Math.abs(e.touches[0].clientY - lastTouchY);
        if (dy > 8) {
          e.preventDefault();
        }
      }
    },
    { passive: false, capture: true }
  );

  window.addEventListener(
    "wheel",
    function (e) {
      if (!activeSingleReelId) return;
      if (isInsideScrollableOverlay(e.target)) return;
      if (Math.abs(e.deltaY) > 0) {
        e.preventDefault();
      }
    },
    { passive: false, capture: true }
  );

  // Interception des navigations SPA (React Router / History API)
  const originalPushState = history.pushState;
  history.pushState = function () {
    const result = originalPushState.apply(this, arguments);
    enforceRoutePolicy();
    scheduleCleanup();
    return result;
  };

  const originalReplaceState = history.replaceState;
  history.replaceState = function () {
    const result = originalReplaceState.apply(this, arguments);
    enforceRoutePolicy();
    scheduleCleanup();
    return result;
  };

  window.addEventListener("popstate", function () {
    enforceRoutePolicy();
    scheduleCleanup();
  });

  // Nettoyage DOM : onglet Reels + bannières "Ouvrir dans l'app"
  function hideElement(el) {
    if (!el || el.getAttribute("data-instalite-hidden") === "true") return;
    el.setAttribute("data-instalite-hidden", "true");
  }

  function cleanDOM() {
    cleanupScheduled = false;

    // 1. Liens Reels dans la navigation et les profils
    const links = document.querySelectorAll('a[href*="/reels"]');
    for (const link of links) {
      try {
        const url = new URL(link.getAttribute("href"), window.location.origin);
        if (isBlockedReelsPath(url.pathname)) {
          // Si le lien est dans un item de barre de navigation, cacher son wrapper direct s'il ne contient que ce lien
          const parent = link.parentElement;
          if (parent && parent.children.length === 1 && parent.closest("nav, [role='tablist']")) {
            hideElement(parent);
          } else {
            hideElement(link);
          }
        }
      } catch (_) {
        hideElement(link);
      }
    }

    // 2. Fallback par aria-label / SVG title pour l'icône Reels si Instagram retire le href
    const reelsLabeled = document.querySelectorAll(
      '[aria-label="Reels"], [aria-label="Réels"], svg[aria-label="Reels"], svg[aria-label="Réels"]'
    );
    for (const el of reelsLabeled) {
      const container = el.closest("a, [role='tab'], [role='link'], [role='button']");
      if (container && container.closest("nav, [role='tablist'], header, footer")) {
        hideElement(container);
      }
    }

    // 3. Masquage des bannières incitant à ouvrir l'application officielle Instagram
    const appBannerButtons = document.querySelectorAll("a, button, [role='button']");
    for (const btn of appBannerButtons) {
      const text = (btn.textContent || "").trim().toLowerCase();
      if (
        text === "open app" ||
        text === "open in app" ||
        text === "use the app" ||
        text === "ouvrir l'application" ||
        text === "ouvrir dans l'application" ||
        text === "utiliser l'application"
      ) {
        const banner = btn.closest("[role='banner'], [role='dialog']");
        if (banner && banner.innerText.length < 220) {
          hideElement(banner);
        } else {
          hideElement(btn);
        }
      }
    }
  }

  function scheduleCleanup() {
    if (cleanupScheduled) return;
    cleanupScheduled = true;
    requestAnimationFrame(cleanDOM);
  }

  // Exécution immédiate au chargement
  enforceRoutePolicy();

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () {
      enforceRoutePolicy();
      cleanDOM();
      startObserver();
    });
  } else {
    cleanDOM();
    startObserver();
  }

  function startObserver() {
    const target = document.body || document.documentElement;
    if (!target) return;
    const observer = new MutationObserver(scheduleCleanup);
    observer.observe(target, { childList: true, subtree: true });
  }
})();
