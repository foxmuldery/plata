/* Ag47+ Direct Android Checkout (Creem.io) & One-Time Redirect Reveal / Email Recovery (#redeem) */
const PURCHASE_CONFIG = {
  creemCheckoutUrl: "https://www.creem.io/payment/prod_2vbuUZz6jXPf4CCQ7pkJwK",
  redeemApiUrl: "https://license.foxlaoy.com/api/v1/redeem",
  activateLinkBase: "https://license.foxlaoy.com/activate",
  supportEmail: "ag47@foxlaoy.com",
  // [P1-3b 修复] 显式 12 秒请求超时上限，防止弱网或边缘网关挂起时按钮永久锁定在 disabled 态
  redeemTimeoutMs: 12000,
};

(function () {
  "use strict";

  let purchaseCopy;
  let recovering = false;
  let signedRedirectQuery = "";
  let signedRedirectRef = "";
  let hideCodeTimer = null;

  function isChineseLocale() {
    const lang = String(document.documentElement.lang || navigator.language || "").toLowerCase();
    return lang.startsWith("zh");
  }

  function revealUiCopy() {
    if (isChineseLocale()) {
      return {
        btnReveal: "查看我的激活码（仅可查看一次）",
        btnRetry: "重新获取激活码",
        armedHint: "付款已返回，点击下方按钮立即查看本次激活码（10 分钟内有效，仅可查看一次；同时已发往您的下单邮箱）。",
        foundNote: "请立即复制并保存激活码（此付款页仅可查看一次，2 分钟后自动隐藏）。",
        emailPlaceholder: "下单邮箱（补发必填）",
        needBoth: "补发邮件需同时填写 Creem 订单号（ord_... / ch_...）与下单邮箱。",
        resendQueued: "如信息匹配且订单有效，激活码已重新发往您的原下单邮箱，请检查收件箱和垃圾邮件。",
      };
    }
    return {
      btnReveal: "Reveal License Key (One-Time)",
      btnRetry: "Retry License Key",
      armedHint: "Payment received. Tap below to reveal your license key once (valid for 10 minutes; a copy is also emailed to your checkout address).",
      foundNote: "Copy and save your key now (one-time view; hides automatically in 2 minutes).",
      emailPlaceholder: "Checkout email (required)",
      needBoth: "Please enter both your Creem order ID (ord_... / ch_...) and checkout email to resend.",
      resendQueued: "If the order and email match, your license key has been resent to your checkout inbox.",
    };
  }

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

  function syncRedeemModeUi() {
    const orderIn = document.getElementById("redeemQueryInput");
    const emailIn = document.getElementById("redeemEmailInput");
    const submitBtn = document.getElementById("redeemSubmitBtn");
    const hintEl = document.getElementById("redeemHint");
    const ui = revealUiCopy();
    const armed = Boolean(signedRedirectQuery);
    if (orderIn) orderIn.hidden = armed;
    if (emailIn) {
      emailIn.hidden = armed;
      emailIn.placeholder = ui.emailPlaceholder;
      emailIn.setAttribute("aria-label", ui.emailPlaceholder);
    }
    if (submitBtn) {
      submitBtn.textContent = armed ? ui.btnReveal : (purchaseCopy?.submit || (isChineseLocale() ? "补发到原下单邮箱" : "Resend to Email"));
      submitBtn.disabled = recovering;
    }
    if (hintEl && armed) {
      hintEl.textContent = ui.armedHint;
    } else if (hintEl && purchaseCopy) {
      hintEl.textContent = purchaseCopy.redeemHint;
    }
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
    set("buyPolicyLead", c.policyLead);
    set("buyTermsLink", c.terms);
    set("buyRefundLink", c.refund);
    const input = document.getElementById("redeemQueryInput");
    if (input) {
      input.placeholder = c.placeholder;
      input.setAttribute("aria-label", c.placeholder);
    }
    syncRedeemModeUi();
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
    const rawSearch = (window.location.search || "").replace(/^\?/, "");
    const params = new URLSearchParams(rawSearch);
    const hash = (window.location.hash || "").toLowerCase();
    const modal = (params.get("modal") || "").toLowerCase();
    const orderId = (params.get("order_id") || "").trim();
    const checkoutId = (params.get("checkout_id") || "").trim();
    const signature = (params.get("signature") || "").trim();
    const hasCreemRef = Boolean(orderId || checkoutId);
    const hasSignedRedirect = /^[a-f0-9]{64}$/i.test(signature) && hasCreemRef;
    const isRedeem = hash === "#redeem" || hash === "#recover" || modal === "redeem" || hasCreemRef;
    const isBuy = hash === "#buy" || hash === "#download" || modal === "buy" || modal === "download";

    if (hasCreemRef) {
      if (hasSignedRedirect) {
        signedRedirectQuery = rawSearch;
        signedRedirectRef = orderId || checkoutId;
      } else {
        const orderIn = document.getElementById("redeemQueryInput");
        if (orderIn) orderIn.value = orderId || checkoutId;
      }
      try {
        history.replaceState(null, "", window.location.pathname + "#redeem");
      } catch (_) {}
    }

    if (isRedeem || isBuy) {
      openBuyModal(isRedeem);
      syncRedeemModeUi();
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
    const redeemEmailInput = document.getElementById("redeemEmailInput");
    const redeemSubmit = document.getElementById("redeemSubmitBtn");
    const redeemResult = document.getElementById("redeemResult");
    const pledgeRedeemLink = document.getElementById("openRedeemBottom");

    function clearSensitiveCode() {
      if (hideCodeTimer !== null) {
        window.clearTimeout(hideCodeTimer);
        hideCodeTimer = null;
      }
      signedRedirectQuery = "";
      signedRedirectRef = "";
      if (redeemResult) {
        redeemResult.textContent = "";
        redeemResult.hidden = true;
      }
      syncRedeemModeUi();
    }
    window.addEventListener("pagehide", clearSensitiveCode);

    if (checkoutBtn) checkoutBtn.addEventListener("click", () => openCheckout());
    if (toggleBtn && redeemPanel) {
      toggleBtn.addEventListener("click", () => {
        redeemPanel.hidden = !redeemPanel.hidden;
        if (!redeemPanel.hidden && redeemInput && !redeemInput.hidden) {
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
        if (redeemSubmit.disabled) return;
        const c = purchaseCopy || {
          invalid: revealUiCopy().needBoth,
          loading: isChineseLocale() ? "正在确认，请稍候…" : "Checking your order…",
          timeout: isChineseLocale() ? "请求超时，请稍后重试。" : "Request timed out—please retry.",
          found: revealUiCopy().foundNote,
          copy: isChineseLocale() ? "复制激活码" : "Copy Key",
          copied: isChineseLocale() ? "已复制" : "Copied",
          selectFallback: isChineseLocale() ? "已选中，请长按复制" : "Selected—copy manually",
          openActivate: isChineseLocale() ? "一键打开激活页" : "Open Activation Link",
          notFound: isChineseLocale() ? "暂未匹配到激活码，请联系" : "Unable to locate license. Email",
        };
        const ui = revealUiCopy();
        const isSignedReveal = Boolean(signedRedirectQuery);
        let payload;

        if (isSignedReveal) {
          payload = {
            app_id: "ag47",
            redirect_query: signedRedirectQuery,
          };
        } else {
          const ref = redeemInput.value.trim();
          const emailVal = redeemEmailInput ? redeemEmailInput.value.trim().toLowerCase() : "";
          const validRef = /^(ord_|ch_)[A-Za-z0-9_-]{4,80}$/.test(ref);
          const validEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(emailVal);
          if (!validRef || !validEmail) {
            redeemResult.textContent = ui.needBoth;
            redeemResult.hidden = false;
            return;
          }
          payload = {
            app_id: "ag47",
            email: emailVal,
            [ref.startsWith("ch_") ? "checkout_id" : "order_id"]: ref,
          };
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
          const resp = await fetch(PURCHASE_CONFIG.redeemApiUrl, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            credentials: "omit",
            referrerPolicy: "no-referrer",
            cache: "no-store",
            redirect: "error",
            body: JSON.stringify(payload),
            ...(controller ? { signal: controller.signal } : {}),
          });
          const data = await resp.json().catch(() => null);

          if (isSignedReveal && resp.status === 200 && data && data.ok && data.order && data.order.code) {
            const rawCode = String(data.order.code);
            signedRedirectQuery = "";
            signedRedirectRef = "";
            const activateHttps = `${PURCHASE_CONFIG.activateLinkBase}?code=${encodeURIComponent(rawCode)}`;
            renderRecoveredCodeResult(redeemResult, { ...c, found: ui.foundNote }, rawCode, activateHttps);
            redeemResult.hidden = false;
            if (hideCodeTimer !== null) window.clearTimeout(hideCodeTimer);
            hideCodeTimer = window.setTimeout(clearSensitiveCode, 120000);
            syncRedeemModeUi();
            return;
          }

          if (isSignedReveal && resp.status === 202 && data && data.pending) {
            redeemResult.textContent = (data && (data.message || data.error)) || c.loading;
            redeemResult.hidden = false;
            redeemSubmit.textContent = ui.btnRetry;
            return;
          }

          if (!isSignedReveal && resp.status === 202) {
            redeemResult.textContent = (data && data.message) || ui.resendQueued;
            redeemResult.hidden = false;
            return;
          }

          if (isSignedReveal && (resp.status === 410 || resp.status === 400 || resp.status === 403)) {
            signedRedirectQuery = "";
            if (signedRedirectRef) redeemInput.value = signedRedirectRef;
            signedRedirectRef = "";
            syncRedeemModeUi();
          }
          throw new Error((data && (data.error || data.message)) || `HTTP ${resp.status}`);
        } catch (err) {
          if (err && err.name === "AbortError") {
            redeemResult.textContent = c.timeout;
          } else if (err && err.message && !/^HTTP \d+$/.test(err.message)) {
            renderSupportLink(redeemResult, `${err.message} `, "[Ag47+] License Key Recovery", `App: Ag47 (Android Direct)\nDetail: ${err.message}`);
          } else {
            const ref = redeemInput.value.trim();
            const body = `Order ID: ${ref}\nApp: Ag47 (Android Direct)\nDetail: ${err?.message || "offline"}`;
            renderSupportLink(redeemResult, c.notFound, "[Ag47+] License Key Recovery", body);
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
