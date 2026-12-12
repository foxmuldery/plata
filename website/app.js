/* Ag47+ Direct Android Checkout (Creem.io) & Self-Service Order Recovery (#redeem) */
const PURCHASE_CONFIG = {
  creemCnUrl: "https://www.creem.io/product/prod_7Zeqg2zoTB0MYZVTfOGQ33",
  creemGlobalUrl: "https://www.creem.io/product/prod_2vbuUZz6jXPf4CCQ7pkJwK",
  redeemApiUrl: "https://license.foxlaoy.com/v1/redeem-order",
  activateLinkBase: "https://license.foxlaoy.com/activate",
  supportEmail: "ag47@foxlaoy.com",
  // [P1-3b 修复] 显式 12 秒请求超时上限，防止弱网或边缘网关挂起时按钮永久锁定在 disabled 态
  redeemTimeoutMs: 12000,
};

(function () {
  "use strict";

  const COPY = {
    zh: {
      sectionLabel: "Android 直购版 Ag47+ 永久买断",
      sectionHint: "一次付款，彻底零订阅。支持最多 2 台 Android 设备并可自助换绑；14 天无理由退款保障。",
      btnCn: "中国大陆早鸟 · $6.99（约 ¥48）",
      btnGlobal: "全球早鸟 · $9.99",
      btnRedeem: "已付款？订单号 / 邮箱领码",
      redeemHint: "输入 Creem 订单号（如 ord_...）或下单邮箱，即刻找回 18 位 Ed25519 永久激活码。",
      placeholder: "订单号 ord_... 或下单邮箱",
      submit: "查询激活码",
      invalid: "请输入完整的 Creem 订单号（如 ord_...）或下单邮箱。",
      loading: "正在向授权服务查询订单与激活码…",
      timeout: "授权服务响应超时，请稍后重试",
      found: "已找回您的 Ag47+ 永久激活码（复制后在 App → 设置 → 激活 Ag47+ 中粘贴即可）：",
      copy: "复制激活码",
      copied: "已复制",
      selectFallback: "已选中，请长按复制",
      openActivate: "一键打开激活页",
      notFound: (email, subject, body, detail) =>
        `暂未自动匹配到该订单（若刚刚付款请等待 1 分钟后重试，或核对订单号/邮箱；${detail}）。也可直接 <a href="mailto:${email}?subject=${subject}&body=${body}">发邮件至 ${email}</a> 人工秒查补发。`,
      pending: (channel, email, subject) =>
        `${channel} 收银台正在连接中，如需提前购买早鸟授权请邮件联系 <a href="mailto:${email}?subject=${subject}">${email}</a>。`,
      policyLead: "购买即视为同意",
      terms: "服务条款",
      refund: "14 天退款政策",
    },
    en: {
      sectionLabel: "Android Direct Edition · Ag47+ Lifetime Buyout",
      sectionHint: "One-time purchase, zero subscriptions. Bind up to 2 Android devices with self-service transfer and a 14-day money-back guarantee.",
      btnCn: "CN Early Bird · $6.99 (~¥48)",
      btnGlobal: "Global Early Bird · $9.99",
      btnRedeem: "Already paid? Recover license key",
      redeemHint: "Enter your Creem order ID (e.g. ord_...) or checkout email to retrieve your 18-character Ed25519 activation key.",
      placeholder: "Order ID (ord_...) or checkout email",
      submit: "Recover Key",
      invalid: "Please enter a valid Creem order ID (ord_...) or checkout email.",
      loading: "Looking up your order and license key…",
      timeout: "License lookup timed out—please retry in a moment",
      found: "Recovered your Ag47+ lifetime license key (paste in Ag47 → Settings → Activate Ag47+):",
      copy: "Copy Key",
      copied: "Copied",
      selectFallback: "Selected—copy manually",
      openActivate: "Open Activation Link",
      notFound: (email, subject, body, detail) =>
        `No matching license returned yet (if you just paid, please wait 1 minute and retry; ${detail}). Or <a href="mailto:${email}?subject=${subject}&body=${body}">email ${email}</a> for instant manual recovery.`,
      pending: (channel, email, subject) =>
        `${channel} checkout is being finalized. Email <a href="mailto:${email}?subject=${subject}">${email}</a> for early-bird assistance.`,
      policyLead: "By purchasing you agree to our",
      terms: "Terms of Service",
      refund: "14-Day Refund Policy",
    },
    ja: {
      sectionLabel: "Android 直接購入版 · Ag47+ 買い切りライセンス",
      sectionHint: "一回買い切り・月額なし。Android 端末最大 2 台まで登録・セルフ解除対応、14 日間返金保証付き。",
      btnCn: "中国本土早期 · $6.99（約 ¥48）",
      btnGlobal: "グローバル早期 · $9.99",
      btnRedeem: "購入済み？注文番号／メールでコード取得",
      redeemHint: "Creem の注文番号（ord_...）または購入時のメールアドレスを入力すると 18 桁の永久コードを取得できます。",
      placeholder: "注文番号 ord_... またはメールアドレス",
      submit: "コード照会",
      invalid: "有効な Creem 注文番号またはメールアドレスを入力してください。",
      loading: "注文情報とライセンスコードを照会しています…",
      timeout: "照会がタイムアウトしました。しばらくしてから再試行してください",
      found: "Ag47+ 永久ライセンスコードを取得しました（アプリ内「設定 → Ag47+ 有効化」に貼り付けてください）：",
      copy: "コピー",
      copied: "コピー済",
      selectFallback: "選択済み（手動でコピー）",
      openActivate: "有効化ページを開く",
      notFound: (email, subject, body, detail) =>
        `該当する注文が見つかりませんでした（決済直後は 1 分ほど待ってから再試行してください。${detail}）。お急ぎの場合は <a href="mailto:${email}?subject=${subject}&body=${body}">${email}</a> までご連絡ください。`,
      pending: (channel, email, subject) =>
        `${channel} 決済ページを準備中です。お問い合わせは <a href="mailto:${email}?subject=${subject}">${email}</a> まで。`,
      policyLead: "ご購入前にご確認ください：",
      terms: "利用規約",
      refund: "14日間返金ポリシー",
    },
  };

  function getLang() {
    const raw = (document.documentElement.lang || "zh").toLowerCase();
    if (raw.startsWith("ja")) return "ja";
    if (raw.startsWith("en")) return "en";
    return "zh";
  }

  function escapeHtml(str) {
    return String(str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function applyPurchaseCopy() {
    const c = COPY[getLang()] || COPY.zh;
    const set = (id, text) => {
      const el = document.getElementById(id);
      if (el) el.textContent = text;
    };
    set("buySectionLabel", c.sectionLabel);
    set("buySectionHint", c.sectionHint);
    set("buyCnBtn", c.btnCn);
    set("buyGlobalBtn", c.btnGlobal);
    set("buyRedeemToggle", c.btnRedeem);
    set("redeemHint", c.redeemHint);
    set("redeemSubmitBtn", c.submit);
    set("buyPolicyLead", c.policyLead);
    set("buyTermsLink", c.terms);
    set("buyRefundLink", c.refund);
    const input = document.getElementById("redeemQueryInput");
    if (input) input.placeholder = c.placeholder;
  }

  function openCheckout(mode) {
    const url =
      mode === "cn"
        ? PURCHASE_CONFIG.creemCnUrl || PURCHASE_CONFIG.creemGlobalUrl
        : PURCHASE_CONFIG.creemGlobalUrl || PURCHASE_CONFIG.creemCnUrl;
    if (url && /^https:\/\//i.test(url)) {
      window.open(url, "_blank", "noopener");
      return;
    }
    const c = COPY[getLang()] || COPY.zh;
    const note = document.getElementById("buyInlineNote");
    if (!note) return;
    const subject = encodeURIComponent("[Ag47+] Android Lifetime License Request");
    const channel = mode === "cn" ? c.btnCn : c.btnGlobal;
    note.innerHTML = c.pending(escapeHtml(channel), PURCHASE_CONFIG.supportEmail, subject);
    note.hidden = false;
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
        } catch (_ ignored) {}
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
    applyPurchaseCopy();

    const cnBtn = document.getElementById("buyCnBtn");
    const globalBtn = document.getElementById("buyGlobalBtn");
    const toggleBtn = document.getElementById("buyRedeemToggle");
    const redeemPanel = document.getElementById("redeemPanel");
    const redeemForm = document.getElementById("redeemForm");
    const redeemInput = document.getElementById("redeemQueryInput");
    const redeemSubmit = document.getElementById("redeemSubmitBtn");
    const redeemResult = document.getElementById("redeemResult");
    const pledgeRedeemLink = document.getElementById("openRedeemBottom");

    if (cnBtn) cnBtn.addEventListener("click", () => openCheckout("cn"));
    if (globalBtn) globalBtn.addEventListener("click", () => openCheckout("global"));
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
        const c = COPY[getLang()] || COPY.zh;
        const query = redeemInput.value.trim();
        const looksEmail = query.includes("@");
        if (query.length < 5 || (looksEmail && !query.includes("."))) {
          redeemResult.textContent = c.invalid;
          redeemResult.hidden = false;
          return;
        }

        if (redeemSubmit) redeemSubmit.disabled = true;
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
          renderRecoveredCodeResult(redeemResult, c, String(rawCode), activateHttps);
        } catch (err) {
          const isTimeout = err && err.name === "AbortError";
          const rawReason = isTimeout
            ? c.timeout
            : (err && err.message ? err.message : "offline");
          const detail = escapeHtml(rawReason);
          const subject = encodeURIComponent("[Ag47+] License Key Recovery");
          const body = encodeURIComponent(
            `Order ID / Checkout Email: ${query}\nApp: Ag47 (Android Direct)\nDetail: ${rawReason}`
          );
          redeemResult.innerHTML = c.notFound(PURCHASE_CONFIG.supportEmail, subject, body, detail);
        } finally {
          if (timerId !== null) window.clearTimeout(timerId);
          if (redeemSubmit) redeemSubmit.disabled = false;
        }
      });
    }

    // Re-sync copy whenever the page language toggles
    document.querySelectorAll(".lang-btn").forEach((btn) => {
      btn.addEventListener("click", () => requestAnimationFrame(applyPurchaseCopy));
    });

    window.addEventListener("hashchange", handleLocationHash);
    handleLocationHash();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
