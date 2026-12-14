/* Ag47+ Direct Android Checkout (Creem.io) & Self-Service Order Recovery (#redeem) */
const PURCHASE_CONFIG = {
  creemCheckoutUrl: "https://www.creem.io/payment/prod_2vbuUZz6jXPf4CCQ7pkJwK",
  redeemApiUrl: "https://license.foxlaoy.com/v1/redeem-order",
  activateLinkBase: "https://license.foxlaoy.com/activate",
  supportEmail: "ag47@foxlaoy.com",
  // [P1-3b 修复] 显式 12 秒请求超时上限，防止弱网或边缘网关挂起时按钮永久锁定在 disabled 态
  redeemTimeoutMs: 12000,
};

(function () {
  "use strict";

  let purchaseCopy;
  let recovering = false;

  document.addEventListener("ag47:locale", (event) => {
    purchaseCopy = Object.fromEntries(
      Object.entries(event.detail)
        .filter(([key]) => key.startsWith("purchase_"))
        .map(([key, value]) => [key.slice("purchase_".length), value])
    );
    applyPurchaseCopy(purchaseCopy);
  });

  function renderSupportLink(container, message, subject, body) {
    const link = document.createElement("a");
    link.textContent = PURCHASE_CONFIG.supportEmail;
    link.dir = "ltr";
    link.href = `mailto:${PURCHASE_CONFIG.supportEmail}?subject=${encodeURIComponent(subject)}`;
    if (body) link.href += `&body=${encodeURIComponent(body)}`;
    container.replaceChildren(message, " ", link);
    container.hidden = false;
  }

  function applyPurchaseCopy(c) {
    const set = (id, text) => {
      const el = document.getElementById(id);
      if (el) el.textContent = text;
    };
    set("buySectionLabel", c.sectionLabel);
    set("buySectionHint", c.sectionHint);
    set("buyCheckoutBtn", c.btn);
    set("buyRedeemToggle", c.btnRedeem);
    set("redeemHint", c.redeemHint);
    set("redeemSubmitBtn", c.submit);
    set("buyPolicyLead", c.policyLead);
    set("buyTermsLink", c.terms);
    set("buyRefundLink", c.refund);
    const input = document.getElementById("redeemQueryInput");
    if (input) {
      input.placeholder = c.placeholder;
      input.setAttribute("aria-label", c.placeholder);
    }
    document.getElementById("redeemSubmitBtn").disabled = recovering;
  }

  function resolvePromoCode() {
    const params = new URLSearchParams(window.location.search || "");
    return [params.get("discount_code"), params.get("promo")]
      .find(code => /^[A-Za-z0-9_-]{2,40}$/.test(code ?? "")) || "";
  }

  function openCheckout() {
    const baseUrl = PURCHASE_CONFIG.creemCheckoutUrl;
    if (baseUrl && /^https:\/\//i.test(baseUrl)) {
      let targetUrl = baseUrl;
      const promoCode = resolvePromoCode();
      if (promoCode) {
        try {
          const parsed = new URL(baseUrl);
          parsed.searchParams.set("discount_code", promoCode);
          targetUrl = parsed.toString();
        } catch (_) {}
      }
      window.open(targetUrl, "_blank", "noopener");
      return;
    }
    const note = document.getElementById("buyInlineNote");
    if (note && purchaseCopy) {
      renderSupportLink(note, purchaseCopy.pending, "[Ag47+] Android Lifetime License Request");
    }
  }

  function openBuyModal(showRedeem) {
    const dlModal = document.getElementById("dlModal");
    if (dlModal) dlModal.classList.add("open");
    const panel = document.getElementById("redeemPanel");
    if (showRedeem && panel) {
      panel.hidden = false;
      const input = document.getElementById("redeemQueryInput");
      if (input) requestAnimationFrame(() => input.focus());
    }
  }

  function handleLocationHash() {
    const hash = (window.location.hash || "").toLowerCase();
    const params = new URLSearchParams(window.location.search || "");
    const modal = (params.get("modal") || "").toLowerCase();
    const isRedeem = hash === "#redeem" || hash === "#recover" || modal === "redeem";
    const isBuy = hash === "#buy" || hash === "#download" || modal === "buy" || modal === "download";
    if (isRedeem || isBuy) {
      openBuyModal(isRedeem);
    }
  }

  /**
   * [P1-3b 修复] 使用纯 DOM API 构造找回激活码结果区：
   * - 彻底消除服务端返回字段经 `innerHTML` 拼接的潜在 DOM 注入面；
   * - 当微信/内置浏览器 WebView 禁用 `navigator.clipboard.writeText` 时，自动通过 Selection Range 选中 `<code>` 节点，
   *   避免把按钮文案直接替换成 18 位激活码导致布局挤压变形。
   */
  function renderRecoveredCodeResult(container, c, rawCode, activateHttps) {
    container.textContent = "";

    const labelEl = document.createElement("div");
    labelEl.className = "redeem-label";
    labelEl.textContent = c.found;

    const barEl = document.createElement("div");
    barEl.className = "redeem-codebar";

    const codeEl = document.createElement("code");
    codeEl.className = "tnum";
    codeEl.dir = "ltr";
    codeEl.textContent = String(rawCode);

    const copyBtn = document.createElement("button");
    copyBtn.type = "button";
    copyBtn.className = "redeem-mini-btn";
    copyBtn.id = "redeemCopyCodeBtn";
    copyBtn.textContent = c.copy;
    copyBtn.addEventListener("click", async () => {
      try {
        if (!navigator.clipboard || typeof navigator.clipboard.writeText !== "function") {
          throw new Error("Clipboard API unavailable");
        }
        await navigator.clipboard.writeText(String(rawCode));
        copyBtn.textContent = c.copied;
      } catch (_) {
        try {
          const range = document.createRange();
          range.selectNodeContents(codeEl);
          const sel = window.getSelection();
          if (sel) {
            sel.removeAllRanges();
            sel.addRange(range);
          }
        } catch (_err) {}
        copyBtn.textContent = c.selectFallback;
      }
    });

    const openLink = document.createElement("a");
    openLink.className = "redeem-mini-btn redeem-mini-btn--ink";
    openLink.href = activateHttps;
    openLink.target = "_blank";
    openLink.rel = "noopener";
    openLink.textContent = c.openActivate;

    barEl.appendChild(codeEl);
    barEl.appendChild(copyBtn);
    barEl.appendChild(openLink);
    container.appendChild(labelEl);
    container.appendChild(barEl);
  }

  function init() {
    const checkoutBtn = document.getElementById("buyCheckoutBtn");
    const toggleBtn = document.getElementById("buyRedeemToggle");
    const redeemPanel = document.getElementById("redeemPanel");
    const redeemForm = document.getElementById("redeemForm");
    const redeemInput = document.getElementById("redeemQueryInput");
    const redeemSubmit = document.getElementById("redeemSubmitBtn");
    const redeemResult = document.getElementById("redeemResult");
    const pledgeRedeemLink = document.getElementById("openRedeemBottom");

    if (checkoutBtn) checkoutBtn.addEventListener("click", () => openCheckout());
    if (toggleBtn && redeemPanel) {
      toggleBtn.addEventListener("click", () => {
        redeemPanel.hidden = !redeemPanel.hidden;
        if (!redeemPanel.hidden && redeemInput) {
          requestAnimationFrame(() => redeemInput.focus());
        }
      });
    }
    if (pledgeRedeemLink) {
      pledgeRedeemLink.addEventListener("click", () => openBuyModal(true));
    }

    if (redeemForm && redeemInput && redeemResult) {
      redeemForm.addEventListener("submit", async (e) => {
        e.preventDefault();
        if (!purchaseCopy || redeemSubmit.disabled) return;
        const c = purchaseCopy;
        const query = redeemInput.value.trim();
        const looksEmail = query.includes("@");
        if (query.length < 5 || (looksEmail && !query.includes("."))) {
          redeemResult.textContent = c.invalid;
          redeemResult.hidden = false;
          return;
        }

        recovering = true;
        redeemSubmit.disabled = true;
        redeemResult.textContent = c.loading;
        redeemResult.hidden = false;

        const controller = typeof AbortController !== "undefined" ? new AbortController() : null;
        const timerId = controller
          ? window.setTimeout(() => controller.abort(), PURCHASE_CONFIG.redeemTimeoutMs)
          : null;

        try {
          const payload = {
            app_id: "ag47",
            channel: "web_lookup",
            ...(looksEmail ? { email: query.toLowerCase() } : { order_id: query, out_trade_no: query }),
          };
          const resp = await fetch(PURCHASE_CONFIG.redeemApiUrl, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(payload),
            ...(controller ? { signal: controller.signal } : {}),
          });
          const data = await resp.json().catch(() => null);
          const rawCode = data && (data.raw_code || data.code || data.license_code);
          if (!resp.ok || !rawCode) {
            throw new Error((data && (data.error || data.message)) || `HTTP ${resp.status}`);
          }
          const activateHttps = `${PURCHASE_CONFIG.activateLinkBase}?code=${encodeURIComponent(String(rawCode))}`;
          renderRecoveredCodeResult(redeemResult, purchaseCopy, String(rawCode), activateHttps);
        } catch (err) {
          if (err && err.name === "AbortError") {
            redeemResult.textContent = purchaseCopy.timeout;
          } else {
            const body = `Order ID / Checkout Email: ${query}\nApp: Ag47 (Android Direct)\nDetail: ${err?.message || "offline"}`;
            renderSupportLink(redeemResult, purchaseCopy.notFound, "[Ag47+] License Key Recovery", body);
          }
        } finally {
          if (timerId !== null) window.clearTimeout(timerId);
          recovering = false;
          redeemSubmit.disabled = false;
        }
      });
    }

    window.addEventListener("hashchange", handleLocationHash);
    handleLocationHash();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
