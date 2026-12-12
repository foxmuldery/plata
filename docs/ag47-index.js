(() => {
  // ---------------- DATA MODELS ----------------
  const FILTERS = [
    { id: 'OFF', name: 'OFF', color: '#8e939d', desc: '自然全色 · 无滤镜', weights: [0.299, 0.587, 0.114] },
    { id: 'Y2',  name: 'Y2',  color: '#f2d04e', desc: '黄镜 · 轻压蓝天更通透', weights: [0.42, 0.52, 0.06] },
    { id: 'O2',  name: 'O2',  color: '#eb8834', desc: '橙镜 · 建筑与云层强立体', weights: [0.64, 0.34, 0.02] },
    { id: 'R25', name: 'R25', color: '#d62828', desc: '红镜 · 蓝天压黑极强戏剧感', weights: [0.88, 0.11, 0.01] },
    { id: 'G11', name: 'G11', color: '#45a864', desc: '绿镜 · 肤色自然植物有层次', weights: [0.16, 0.76, 0.08] }
  ];

  const BUILTIN_STOCKS = [
    { id: 'pan50',     name: 'PAN 50',     sub: '极细银盐',   highlights:  0.4, shadows: -0.2, grade:  0.6, grain: -3.2, toning: 'silver' },
    { id: 'ortho100',  name: 'ORTHO 100',  sub: '正色人像',   highlights:  0.8, shadows:  0.4, grade:  0.3, grain: -2.0, toning: 'silver' },
    { id: 'street400', name: 'STREET 400', sub: '经典街拍',   highlights:  0.2, shadows: -0.5, grade:  1.1, grain:  0.5, toning: 'silver' },
    { id: 'cine250',   name: 'CINE 250',   sub: '电影黑白',   highlights: -0.6, shadows:  0.9, grade:  0.8, grain:  1.0, toning: 'selenium' },
    { id: 'noir1600',  name: 'NOIR 1600',  sub: '迫冲暗光',   highlights:  1.1, shadows: -1.8, grade:  2.4, grain:  2.8, toning: 'silver' },
    { id: 'grit3200',  name: 'GRIT 3200',  sub: '粗粒挑衅',   highlights:  1.4, shadows: -2.2, grade:  3.0, grain:  4.2, toning: 'warm' }
  ];

  const TONING_TINTS = {
    silver:   { s: [1.00, 1.00, 1.00], h: [1.00, 1.00, 1.00] },
    selenium: { s: [0.96, 0.94, 1.04], h: [1.01, 1.00, 0.99] },
    warm:     { s: [1.03, 0.99, 0.93], h: [1.04, 1.01, 0.95] }
  };

  const ASPECTS = ['4:3', '3:2', '1:1', '16:9'];
  const EV_STEPS = [-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 1.5];
  const PARAMS_META = [
    { key: 'highlights', en: 'HIGHLIGHTS', cn: '高光' },
    { key: 'shadows',    en: 'SHADOWS',    cn: '低光' },
    { key: 'grade',      en: 'GRADE',      cn: '反差' },
    { key: 'grain',      en: 'GRAIN',      cn: '颗粒' }
  ];

  // ---------------- STATE ----------------
  let customStocks = [];
  try {
    customStocks = JSON.parse(localStorage.getItem('plata_custom_recipes_v1') || '[]');
  } catch (_) {}

  const state = {
    mode: 'camera', // 'camera' | 'darkroom'
    stockId: 'street400',
    filterId: 'Y2',
    camAspectIdx: 0,
    evIdx: 3,
    webcamActive: false,
    drFormat: '4:3',
    drBorder: true,
    drSelectedParam: 'grade',
    drBypassRaw: false,
    drParams: { highlights: 0.2, shadows: -0.5, grade: 1.1, grain: 0.5, toning: 'silver' },
    negCount: 1,
    sourceCanvas: null // Holds high-contrast starter image or imported image
  };

  // ---------------- ELEMENTS ----------------
  const camScreen = document.getElementById('cameraScreen');
  const drScreen = document.getElementById('darkroomScreen');
  const camCanvas = document.getElementById('cameraCanvas');
  const camCtx = camCanvas.getContext('2d', { willReadFrequently: true });
  const drCanvas = document.getElementById('darkroomCanvas');
  const drCtx = drCanvas.getContext('2d', { willReadFrequently: true });
  const videoEl = document.getElementById('camVideo');
  const fileInput = document.getElementById('photoFileInput');
  const toastEl = document.getElementById('toast');

  // ---------------- WEB AUDIO MECHANICAL CLICK ----------------
  let audioCtx = null;
  function playMechanicalClick(heavy = false) {
    try {
      audioCtx = audioCtx || new (window.AudioContext || window.webkitAudioContext)();
      const now = audioCtx.currentTime;
      const osc = audioCtx.createOscillator();
      const gain = audioCtx.createGain();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(heavy ? 180 : 620, now);
      osc.frequency.exponentialRampToValueAtTime(heavy ? 48 : 140, now + (heavy ? 0.065 : 0.025));
      gain.gain.setValueAtTime(heavy ? 0.18 : 0.06, now);
      gain.gain.exponentialRampToValueAtTime(0.001, now + (heavy ? 0.07 : 0.03));
      osc.connect(gain).connect(audioCtx.destination);
      osc.start(now);
      osc.stop(now + (heavy ? 0.075 : 0.035));
    } catch (_) {}
  }

  let toastTimer = null;
  function showToast(msg) {
    toastEl.textContent = msg;
    toastEl.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toastEl.classList.remove('show'), 2100);
  }

  // ---------------- BUILT-IN HIGH-CONTRAST SUNLIT ARCHITECTURAL SAMPLE ----------------
  function createStarterSource() {
    const c = document.createElement('canvas');
    c.width = 960;
    c.height = 720;
    const g = c.getContext('2d');

    // Rich deep blue sky so R25 Red Filter turns sky dramatically dark!
    const sky = g.createLinearGradient(0, 0, 0, 440);
    sky.addColorStop(0, '#103b8c');
    sky.addColorStop(0.55, '#2b67c4');
    sky.addColorStop(1, '#79a8e6');
    g.fillStyle = sky;
    g.fillRect(0, 0, 960, 480);

    // Bright cumulus clouds
    g.fillStyle = 'rgba(252,250,245,0.92)';
    [[260,150,90],[330,138,76],[405,155,68],[660,120,70],[730,112,82],[800,132,62]].forEach(([x,y,r]) => {
      g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
    });

    // Sunlit warm sandstone facade on right (brightens under R25/O2)
    const wall = g.createLinearGradient(520, 80, 960, 520);
    wall.addColorStop(0, '#e8c49a');
    wall.addColorStop(1, '#b88b62');
    g.fillStyle = wall;
    g.fillRect(540, 75, 420, 460);

    // Architectural window grid on sunlit facade
    g.fillStyle = '#1b1d24';
    for (let row = 0; row < 4; row++) {
      for (let col = 0; col < 3; col++) {
        g.fillRect(585 + col * 115, 118 + row * 92, 62, 56);
      }
    }

    // Deep shadowed brutalist concrete monolith on left
    g.fillStyle = '#1d2026';
    g.fillRect(0, 0, 390, 560);
    g.fillStyle = '#2d313a';
    g.fillRect(365, 0, 25, 560);

    // Sunlit street plaza
    g.fillStyle = '#cfc3b4';
    g.fillRect(0, 470, 960, 250);

    // Dramatic diagonal shadow across street
    g.fillStyle = '#14161a';
    g.beginPath();
    g.moveTo(0, 470);
    g.lineTo(420, 470);
    g.lineTo(660, 720);
    g.lineTo(0, 720);
    g.closePath();
    g.fill();

    // Green foliage strip near building base (brightens under G11 Green Filter!)
    g.fillStyle = '#2d8247';
    [[545,465,34],[590,460,38],[640,468,32]].forEach(([x,y,r]) => {
      g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
    });

    // Lone pedestrian silhouette standing in shaft of light
    g.fillStyle = '#0e0f12';
    g.beginPath(); g.arc(478, 392, 16, 0, Math.PI * 2); g.fill();
    g.fillRect(466, 410, 24, 62);
    g.fillRect(468, 470, 8, 44);
    g.fillRect(480, 470, 8, 44);

    // Long cast shadow from pedestrian
    g.fillStyle = 'rgba(10,11,14,0.68)';
    g.beginPath();
    g.moveTo(468, 514);
    g.lineTo(488, 514);
    g.lineTo(340, 610);
    g.lineTo(310, 595);
    g.closePath();
    g.fill();

    return c;
  }

  // ---------------- LINEAR-LIGHT MONOCHROME SILVER-HALIDE PIPELINE ----------------
  function getAllStocks() { return [...BUILTIN_STOCKS, ...customStocks]; }
  function getActiveStock() { return getAllStocks().find(s => s.id === state.stockId) || BUILTIN_STOCKS[2]; }
  function getActiveFilter() { return FILTERS.find(f => f.id === state.filterId) || FILTERS[1]; }

  function aspectToRatio(fmt) {
    const [w, h] = fmt.split(':').map(Number);
    return w / h;
  }

  function renderMonochrome(targetCanvas, targetCtx, srcDrawable, params, filter, aspectStr, evBias, bypassRaw) {
    const ratio = aspectToRatio(aspectStr);
    const outW = 640;
    const outH = Math.round(outW / ratio);
    if (targetCanvas.width !== outW || targetCanvas.height !== outH) {
      targetCanvas.width = outW;
      targetCanvas.height = outH;
    }

    const srcW = srcDrawable.videoWidth || srcDrawable.width;
    const srcH = srcDrawable.videoHeight || srcDrawable.height;
    if (!srcW || !srcH) return;

    // Aspect-fill center crop
    const srcRatio = srcW / srcH;
    let sx = 0, sy = 0, sw = srcW, sh = srcH;
    if (srcRatio > ratio) {
      sw = srcH * ratio;
      sx = (srcW - sw) * 0.5;
    } else {
      sh = srcW / ratio;
      sy = (srcH - sh) * 0.5;
    }

    targetCtx.drawImage(srcDrawable, sx, sy, sw, sh, 0, 0, outW, outH);
    if (bypassRaw) return;

    const imgData = targetCtx.getImageData(0, 0, outW, outH);
    const d = imgData.data;
    const [wr, wg, wb] = filter.weights;
    const evMult = Math.pow(2, evBias || 0);
    const hiShift = params.highlights * 0.055;
    const shShift = params.shadows * 0.055;
    const contrast = 1.0 + params.grade * 0.14;
    const grainStrength = Math.max(0, (params.grain + 5.0) * 0.0155);
    const tint = TONING_TINTS[params.toning] || TONING_TINTS.silver;

    const invW = 1 / outW;
    const invH = 1 / outH;

    let seed = 1337;
    for (let y = 0; y < outH; y++) {
      const ny = (y * invH - 0.5) * 2.0;
      const ny2 = ny * ny;
      for (let x = 0; x < outW; x++) {
        const idx = (y * outW + x) * 4;
        // sRGB -> approx linear light
        const rLin = (d[idx] / 255) ** 2.2 * evMult;
        const gLin = (d[idx + 1] / 255) ** 2.2 * evMult;
        const bLin = (d[idx + 2] / 255) ** 2.2 * evMult;

        // Physical optical glass color filter channel mix in linear space
        let lum = Math.max(0, rLin * wr + gLin * wg + bLin * wb);
        // Back to perceptual gamma
        lum = Math.min(1, lum) ** (1 / 2.2);

        // Highlights & Shadows zone shaping
        const shMask = (1 - lum) * (1 - lum);
        const hiMask = lum * lum;
        lum = lum + shShift * shMask + hiShift * hiMask;

        // Multi-grade silver paper S-curve contrast
        lum = Math.max(0, Math.min(1, (lum - 0.5) * contrast + 0.5));

        // Luminance-weighted organic silver grain (peaks in midtones)
        if (grainStrength > 0.001) {
          seed = (seed * 1664525 + 1013904223) | 0;
          const n = ((seed >>> 16) / 65535 - 0.5) * 2.0;
          const midWeight = 4.0 * lum * (1.0 - lum);
          lum += n * grainStrength * (0.35 + 0.85 * midWeight);
        }

        // Subtle optical lens vignette
        const nx = (x * invW - 0.5) * 2.0;
        const dist2 = nx * nx + ny2;
        lum *= Math.max(0.72, 1.0 - dist2 * 0.12);
        lum = Math.max(0, Math.min(1, lum));

        // Split-tone paper tint (Pure Silver / Selenium / Warm)
        const tr = tint.s[0] * (1 - lum) + tint.h[0] * lum;
        const tg = tint.s[1] * (1 - lum) + tint.h[1] * lum;
        const tb = tint.s[2] * (1 - lum) + tint.h[2] * lum;

        d[idx]     = Math.min(255, Math.round(lum * tr * 255));
        d[idx + 1] = Math.min(255, Math.round(lum * tg * 255));
        d[idx + 2] = Math.min(255, Math.round(lum * tb * 255));
      }
    }
    targetCtx.putImageData(imgData, 0, 0);
  }

  function renderActiveScreen() {
    const src = (state.mode === 'camera' && state.webcamActive && videoEl.readyState >= 2)
      ? videoEl
      : state.sourceCanvas;

    if (state.mode === 'camera') {
      const stock = getActiveStock();
      const filter = getActiveFilter();
      const fmt = ASPECTS[state.camAspectIdx];
      renderMonochrome(camCanvas, camCtx, src, stock, filter, fmt, EV_STEPS[state.evIdx], false);
      document.getElementById('hudStock').textContent = stock.name;
      document.getElementById('hudFilter').textContent = `FILTER: ${filter.id}`;
      document.getElementById('filterDesc').textContent = filter.desc;
      document.getElementById('stockDesc').textContent = stock.sub;
    } else {
      const filter = getActiveFilter();
      renderMonochrome(drCanvas, drCtx, state.sourceCanvas, state.drParams, filter, state.drFormat, 0, state.drBypassRaw);
      document.getElementById('rawBadge').classList.toggle('visible', state.drBypassRaw);
    }
  }

  // Live webcam animation loop
  function tickWebcam() {
    if (state.webcamActive && state.mode === 'camera') {
      renderActiveScreen();
      requestAnimationFrame(tickWebcam);
    }
  }

  // ---------------- UI BUILDERS ----------------
  function buildFilterRack() {
    const rack = document.getElementById('filterRack');
    rack.innerHTML = '';
    FILTERS.forEach(f => {
      const btn = document.createElement('button');
      btn.className = 'filter-pill' + (f.id === state.filterId ? ' active' : '');
      btn.innerHTML = `<span class="glass-dot" style="background:${f.color}"></span><span>${f.name}</span>`;
      btn.onclick = () => {
        playMechanicalClick(false);
        state.filterId = f.id;
        buildFilterRack();
        renderActiveScreen();
      };
      rack.appendChild(btn);
    });
  }

  function buildFilmWheel() {
    const wheel = document.getElementById('filmWheel');
    wheel.innerHTML = '';
    getAllStocks().forEach(s => {
      const btn = document.createElement('button');
      btn.className = 'film-chip' + (s.id === state.stockId ? ' active' : '');
      btn.innerHTML = `<div class="stock-name">${s.name}</div><div class="stock-sub">${s.sub}</div>`;
      btn.onclick = () => {
        playMechanicalClick(false);
        state.stockId = s.id;
        buildFilmWheel();
        renderActiveScreen();
      };
      wheel.appendChild(btn);
    });
  }

  function buildDarkroomKeys() {
    const container = document.getElementById('selectorKeys');
    container.innerHTML = '';
    PARAMS_META.forEach(p => {
      const val = state.drParams[p.key];
      const btn = document.createElement('button');
      btn.className = 'mech-key' + (state.drSelectedParam === p.key ? ' active' : '');
      btn.innerHTML = `
        <div><span class="k-label">${p.en}</span><span class="k-cn">${p.cn}</span></div>
        <span class="k-val">${val >= 0 ? '+' : ''}${val.toFixed(1)}</span>
      `;
      btn.onclick = () => {
        playMechanicalClick(false);
        state.drSelectedParam = p.key;
        syncVernierToSelected();
        buildDarkroomKeys();
      };
      container.appendChild(btn);
    });
  }

  function syncVernierToSelected() {
    const slider = document.getElementById('vernierSlider');
    const val = state.drParams[state.drSelectedParam];
    slider.value = val;
    // Map -5..+5 subtly onto analog timer hand angle (-60deg..+60deg) when tuning
    const deg = val * 12;
    document.getElementById('timerHand').style.transform = `rotate(${deg}deg)`;
  }

  function syncToningButtons() {
    document.querySelectorAll('#toningSwitch .tone-btn').forEach(btn => {
      btn.classList.toggle('active', btn.dataset.tone === state.drParams.toning);
    });
  }

  function enterDarkroom() {
    playMechanicalClick(true);
    const stock = getActiveStock();
    state.drParams = {
      highlights: stock.highlights,
      shadows: stock.shadows,
      grade: stock.grade,
      grain: stock.grain,
      toning: stock.toning || 'silver'
    };
    state.drFormat = ASPECTS[state.camAspectIdx];
    state.mode = 'darkroom';
    camScreen.classList.remove('active');
    drScreen.classList.add('active');
    document.getElementById('drStockSub').textContent = `ENLARGER · ${stock.name}`;
    document.querySelectorAll('#easelFormats button').forEach(b => {
      b.classList.toggle('active', b.dataset.fmt === state.drFormat);
    });
    buildDarkroomKeys();
    syncVernierToSelected();
    syncToningButtons();
    renderActiveScreen();
  }

  function backToCamera() {
    playMechanicalClick(false);
    state.mode = 'camera';
    drScreen.classList.remove('active');
    camScreen.classList.add('active');
    buildFilmWheel();
    renderActiveScreen();
    if (state.webcamActive) requestAnimationFrame(tickWebcam);
  }

  // ---------------- EVENT WIRING ----------------
  document.getElementById('aspectBtn').onclick = () => {
    playMechanicalClick(false);
    state.camAspectIdx = (state.camAspectIdx + 1) % 3; // 4:3, 3:2, 1:1 on camera
    document.getElementById('aspectBtn').textContent = ASPECTS[state.camAspectIdx];
    renderActiveScreen();
  };

  document.getElementById('evBtn').onclick = () => {
    playMechanicalClick(false);
    state.evIdx = (state.evIdx + 1) % EV_STEPS.length;
    const ev = EV_STEPS[state.evIdx];
    document.getElementById('evBtn').textContent = `EV ${ev > 0 ? '+' : ''}${ev.toFixed(1)}`;
    renderActiveScreen();
  };

  document.getElementById('webcamBtn').onclick = async () => {
    const btn = document.getElementById('webcamBtn');
    if (state.webcamActive) {
      state.webcamActive = false;
      if (videoEl.srcObject) videoEl.srcObject.getTracks().forEach(t => t.stop());
      videoEl.srcObject = null;
      btn.classList.remove('active');
      renderActiveScreen();
      showToast('已切换回高反差街拍底片');
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' }, audio: false });
      videoEl.srcObject = stream;
      await videoEl.play();
      state.webcamActive = true;
      btn.classList.add('active');
      showToast('实时黑白取景器已启动');
      requestAnimationFrame(tickWebcam);
    } catch (e) {
      showToast('无法访问摄像头，已保留示例底片');
    }
  };

  const openImport = () => fileInput.click();
  document.getElementById('camImportBtn').onclick = openImport;
  document.getElementById('drImportBtn').onclick = openImport;

  fileInput.onchange = (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      const img = new Image();
      img.onload = () => {
        const c = document.createElement('canvas');
        const maxSide = 1200;
        const scale = Math.min(1, maxSide / Math.max(img.width, img.height));
        c.width = Math.round(img.width * scale);
        c.height = Math.round(img.height * scale);
        c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
        state.sourceCanvas = c;
        if (state.webcamActive) document.getElementById('webcamBtn').click();
        updateThumb();
        renderActiveScreen();
        showToast('已导入彩色底片');
      };
      img.src = reader.result;
    };
    reader.readAsDataURL(file);
    fileInput.value = '';
  };

  document.getElementById('shutterBtn').onclick = () => {
    playMechanicalClick(true);
    const flash = document.getElementById('shutterFlash');
    flash.classList.add('flash');
    setTimeout(() => flash.classList.remove('flash'), 60);

    // If webcam is live, capture current full-color frame into negative vault!
    if (state.webcamActive && videoEl.readyState >= 2) {
      const c = document.createElement('canvas');
      c.width = videoEl.videoWidth;
      c.height = videoEl.videoHeight;
      c.getContext('2d').drawImage(videoEl, 0, 0);
      state.sourceCanvas = c;
    }
    state.negCount += 1;
    document.getElementById('negCountLabel').textContent = `NEG #${String(state.negCount).padStart(2, '0')}`;
    updateThumb();
    showToast(`已快拍 · 彩色底片存入暗房库 (#${state.negCount})`);
  };

  document.getElementById('openDarkroomBtn').onclick = enterDarkroom;
  document.getElementById('negThumbBtn').onclick = enterDarkroom;
  document.getElementById('backToCamBtn').onclick = backToCamera;

  // Darkroom Vernier Slider
  const vernier = document.getElementById('vernierSlider');
  vernier.oninput = () => {
    state.drParams[state.drSelectedParam] = parseFloat(vernier.value);
    syncVernierToSelected();
    buildDarkroomKeys();
    renderActiveScreen();
  };
  vernier.ondblclick = () => {
    playMechanicalClick(false);
    state.drParams[state.drSelectedParam] = 0.0;
    syncVernierToSelected();
    buildDarkroomKeys();
    renderActiveScreen();
  };

  // Easel Formats & Border
  document.querySelectorAll('#easelFormats button').forEach(btn => {
    btn.onclick = () => {
      playMechanicalClick(false);
      state.drFormat = btn.dataset.fmt;
      document.querySelectorAll('#easelFormats button').forEach(b => b.classList.remove('active'));
      btn.classList.add('active');
      renderActiveScreen();
    };
  });

  document.getElementById('borderToggleBtn').onclick = (e) => {
    playMechanicalClick(false);
    state.drBorder = !state.drBorder;
    e.currentTarget.classList.toggle('active', state.drBorder);
    document.getElementById('easelPaper').classList.toggle('with-border', state.drBorder);
  };

  // Hold to compare original color negative
  const startRaw = () => { state.drBypassRaw = true; renderActiveScreen(); };
  const endRaw = () => { if (state.drBypassRaw) { state.drBypassRaw = false; renderActiveScreen(); } };
  drCanvas.addEventListener('pointerdown', startRaw);
  window.addEventListener('pointerup', endRaw);
  window.addEventListener('pointercancel', endRaw);

  // Toning 3-way switch
  document.querySelectorAll('#toningSwitch .tone-btn').forEach(btn => {
    btn.onclick = () => {
      playMechanicalClick(false);
      state.drParams.toning = btn.dataset.tone;
      syncToningButtons();
      renderActiveScreen();
    };
  });

  // Save Custom Recipe -> syncs back to A-Side Film Wheel
  document.getElementById('saveRecipeBtn').onclick = () => {
    playMechanicalClick(true);
    const num = customStocks.length + 1;
    const recipe = {
      id: `custom_${Date.now()}`,
      name: `MY LAB ${num}`,
      sub: '自定银盐配方',
      ...state.drParams
    };
    customStocks.push(recipe);
    try { localStorage.setItem('plata_custom_recipes_v1', JSON.stringify(customStocks)); } catch (_) {}
    state.stockId = recipe.id;
    showToast(`已保存配方「${recipe.name}」并同步至相机胶卷轮`);
  };

  // Expose Print (Sweeps Braun Timer Hand + Downloads High-Res Print JPG)
  document.getElementById('exposeBtn').onclick = () => {
    playMechanicalClick(true);
    const hand = document.getElementById('timerHand');
    hand.style.transition = 'transform 0.65s cubic-bezier(0.2, 0.85, 0.25, 1)';
    hand.style.transform = 'rotate(360deg)';

    setTimeout(() => {
      // Export canvas with optional museum paper border
      const pad = state.drBorder ? Math.round(Math.min(drCanvas.width, drCanvas.height) * 0.06) : 0;
      const exp = document.createElement('canvas');
      exp.width = drCanvas.width + pad * 2;
      exp.height = drCanvas.height + pad * 2;
      const exCtx = exp.getContext('2d');
      if (pad > 0) {
        exCtx.fillStyle = '#f3f1ec';
        exCtx.fillRect(0, 0, exp.width, exp.height);
      }
      exCtx.drawImage(drCanvas, pad, pad);
      if (pad > 0) {
        exCtx.strokeStyle = 'rgba(18,18,20,0.85)';
        exCtx.lineWidth = 2;
        exCtx.strokeRect(pad, pad, drCanvas.width, drCanvas.height);
      }
      const a = document.createElement('a');
      a.download = `Ag47_PRINT_${Date.now()}.jpg`;
      a.href = exp.toDataURL('image/jpeg', 0.94);
      a.click();

      hand.style.transition = 'none';
      hand.style.transform = 'rotate(0deg)';
      requestAnimationFrame(() => {
        hand.style.transition = 'transform 0.18s cubic-bezier(0.22, 1, 0.36, 1)';
        syncVernierToSelected();
      });
      showToast('银盐印相完成 · 已导出高清 JPG');
    }, 680);
  };

  function updateThumb() {
    document.getElementById('negThumbImg').src = camCanvas.toDataURL('image/jpeg', 0.6);
  }

  // ---------------- BOOT ----------------
  state.sourceCanvas = createStarterSource();
  buildFilterRack();
  buildFilmWheel();
  renderActiveScreen();
  updateThumb();
})();
