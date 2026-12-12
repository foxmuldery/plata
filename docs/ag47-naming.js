// Native multi-language speech synthesis (iOS/macOS/Chrome)

const CANDIDATES = [
  {
    id: 'ag47', name: 'Ag47', cn: '银盐黑白相机', category: 'intl',
    origin: '化学符号 · 银 Ag 序数 47', ipa: '/ˌeɪ.dʒiː ˈfɔːr.ti ˈsev.ən/（英语原声）',
    storeEn: 'Ag47 — Silver Halide Camera', storeCn: 'Ag47 — 银盐黑白相机与机械暗房',
    audios: [{ key: 'ag47_orig', label: '英语原声', text: 'A G forty seven', lang: 'en-GB' }],
    desc: '元素周期表里“银”的化学符号 Ag 加原子序数 47，像刻在金属相机顶盖上的出厂序列号，极简、冷峻、毫不啰嗦，在桌面图标和机身顶栏上极具工业设计辨识度。'
  },
  {
    id: 'silber', name: 'SILBER', cn: '银盐 / 希尔伯', category: 'intl',
    origin: '德语 · 白银', ipa: '/ˈzɪlbɐ/（德语原声）',
    storeEn: 'SILBER — Monochrome Darkroom', storeCn: 'SILBER 银盐 — 德系黑白相机',
    audios: [{ key: 'silber_orig', label: '德语原声', text: 'Silber', lang: 'de-DE' }],
    desc: '德语里的“白银”，和精密德系光学工业设计血统契合度最高。读音贴近英文 Silver，全球用户看一眼就会念，却避开了 Silver 的重名坑，自带德国光学镜头的严谨工艺背书。'
  },
  {
    id: 'argen', name: 'ARGEN', cn: '银匣 / 雅银', category: 'intl',
    origin: '法/拉丁语 · Argent 精简', ipa: '/aʁ.ʒɑ̃/（法语原声）',
    storeEn: 'ARGEN — Silver Film Camera', storeCn: 'ARGEN 银匣 — 黑白胶片与暗房',
    audios: [{ key: 'argen_orig', label: '法语原声', text: 'Argen', lang: 'fr-FR' }],
    desc: '取自法语/拉丁语“白银（Argent）”并精简为 5 个字母，发音清脆柔和，带有很强的欧洲独立画廊与高端光学品牌感，比 SILBER 更轻盈文艺。中文配「银匣」把相机机身与暗房相纸盒的器物意象合二为一。'
  },
  {
    id: 'baryta', name: 'BARYTA', cn: '银钡 / 钡纸', category: 'intl',
    origin: '暗房术语 · 硫酸钡纤维相纸', ipa: '/bəˈraɪ.tə/（英语原声）',
    storeEn: 'BARYTA — Analog B&W Darkroom', storeCn: 'BARYTA 银钡 — 收藏级黑白暗房',
    audios: [{ key: 'baryta_orig', label: '英语原声', text: 'Baryta', lang: 'en-GB' }],
    desc: '传统暗房最高级别的博物馆收藏相纸（硫酸钡纤维纸基），黑白摄影老玩家听到会立刻联想到深邃黑位和奶油般的高光层次，品牌格调极高。中文配「银钡」既保留暗房底色，又比直译顺口得多。'
  },
  {
    id: 'panchro', name: 'PANCHRO', cn: '全色 / 银卷', category: 'intl',
    origin: '胶片术语 · 全色黑白乳剂', ipa: '/ˈpæn.kroʊ/（英语原声）',
    storeEn: 'PANCHRO — 35mm B&W Camera', storeCn: 'PANCHRO 银卷 — 黑白胶卷相机',
    audios: [{ key: 'panchro_orig', label: '英语原声', text: 'Panchro', lang: 'en-GB' }],
    desc: '黑白胶片“全色乳剂（Panchromatic）”的经典缩写，也是电影黄金时代传奇黑白镜头的代名词，自带浓郁的 35mm 胶卷与银幕叙事感，非常吸引胶片和电影摄影人群。'
  },
  {
    id: 'zonal', name: 'ZONAL', cn: '影区 / 灰阶', category: 'intl',
    origin: '摄影理论 · 区域曝光法', ipa: '/ˈzoʊ.nəl/（英语原声）',
    storeEn: 'ZONAL — Precision B&W Camera', storeCn: 'ZONAL 灰阶 — 精密黑白暗房',
    audios: [{ key: 'zonal_orig', label: '英语原声', text: 'Zonal', lang: 'en-GB' }],
    desc: '致敬经典的“区域曝光法（Zone System）”，气质极其理性、克制、工具导向，像专业测光表上的型号名，强调精确控高光、低光、反差的硬核能力。'
  },
  {
    id: 'baimo', name: 'BAIMO', cn: '白墨', category: 'cn',
    origin: '中文英译化 · 白墨', ipa: '中文「白墨」 / 英文 /ˈbaɪ.moʊ/',
    storeEn: 'BAIMO — Monochrome Camera', storeCn: '白墨 BAIMO — 黑白相机与暗房',
    audios: [
      { key: 'baimo_orig', label: '中文原声', text: '白墨', lang: 'zh-CN' },
      { key: 'baimo_en',   label: '国际英读', text: 'Bye moh', lang: 'en-US' }
    ],
    desc: '直接从中文「白墨」英译化而来，双音节 bai-mo 无论老外还是国人都能零障碍读对。“白”是相纸留白与高光，“墨”是深黑银盐与暗部，不用解释就能传达纯黑白摄影的东方极简张力。'
  },
  {
    id: 'suyin', name: 'SUYIN', cn: '素影 / 素银', category: 'cn',
    origin: '中文英译化 · 素影 / 素银', ipa: '中文「素影」 / 英文 /ˈsuː.jɪn/',
    storeEn: 'SUYIN — Silver B&W Camera', storeCn: '素影 SUYIN — 银盐黑白相机',
    audios: [
      { key: 'suyin_orig', label: '中文原声', text: '素影', lang: 'zh-CN' },
      { key: 'suyin_en',   label: '国际英读', text: 'Soo yin', lang: 'en-US' }
    ],
    desc: '取自中文「素影」（亦可一语双关「素银」），soo-yin 的读音在国际语境里非常柔和体面，听起来像独立建筑或香氛设计师品牌。把“素净、光影、银盐”三个字揉进五个字母，中英气质高度统一。'
  },
  {
    id: 'suhei', name: 'SUHEI', cn: '素黑', category: 'cn',
    origin: '中文英译化 · 素黑', ipa: '中文「素黑」 / 英文 /ˈsuː.heɪ/',
    storeEn: 'SUHEI — Pure Black & White', storeCn: '素黑 SUHEI — 极简黑白相机',
    audios: [
      { key: 'suhei_orig', label: '中文原声', text: '素黑', lang: 'zh-CN' },
      { key: 'suhei_en',   label: '国际英读', text: 'Soo hay', lang: 'en-US' }
    ],
    desc: '取自中文「素黑」，短促干脆，气质比 SUYIN 更冷更锋利，直接呼应全黑哑光机身与高反差街头黑白的视觉冲击力。老外读 soo-hey 毫无障碍，中文叫「素黑」也很有独立潮流感。'
  }
];

let selectedId = 'ag47';
let activeFilter = 'all';
let favs = new Set(JSON.parse(localStorage.getItem('plata_name_favs_v1') || '[]'));
let currentAudio = null;

function showToast(msg) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => el.classList.remove('show'), 2200);
}

let cachedVoices = [];
function loadVoices() {
  if (!('speechSynthesis' in window)) return [];
  cachedVoices = window.speechSynthesis.getVoices() || [];
  return cachedVoices;
}
if ('speechSynthesis' in window) {
  loadVoices();
  window.speechSynthesis.onvoiceschanged = loadVoices;
}

function findAudioSpec(key) {
  for (const c of CANDIDATES) {
    for (const a of c.audios) {
      if (a.key === key) return a;
    }
  }
  return null;
}

function pickBestVoice(lang) {
  const voices = cachedVoices.length ? cachedVoices : loadVoices();
  const prefix = lang.split('-')[0].toLowerCase();
  return (
    voices.find(v => v.lang && v.lang.toLowerCase() === lang.toLowerCase() && /enhanced|premium|siri|mónica|anna|thomas|daniel|tingting|samantha/i.test(v.name)) ||
    voices.find(v => v.lang && v.lang.toLowerCase() === lang.toLowerCase()) ||
    voices.find(v => v.lang && v.lang.toLowerCase().startsWith(prefix)) ||
    null
  );
}

function playAudio(key, btnEl) {
  return new Promise(resolve => {
    document.querySelectorAll('.mech-btn.playing').forEach(b => b.classList.remove('playing'));
    const spec = findAudioSpec(key);
    if (!spec || !('speechSynthesis' in window)) {
      showToast('当前浏览器不支持语音合成，请用 Safari 或 Chrome 打开');
      resolve();
      return;
    }
    try {
      window.speechSynthesis.cancel();
      const u = new SpeechSynthesisUtterance(spec.text);
      u.lang = spec.lang;
      u.rate = 0.88;
      u.pitch = 1.0;
      u.volume = 1.0;
      const v = pickBestVoice(spec.lang);
      if (v) u.voice = v;
      if (btnEl) btnEl.classList.add('playing');
      u.onend = () => { if (btnEl) btnEl.classList.remove('playing'); resolve(); };
      u.onerror = () => { if (btnEl) btnEl.classList.remove('playing'); resolve(); };
      window.speechSynthesis.speak(u);
    } catch (_) {
      if (btnEl) btnEl.classList.remove('playing');
      resolve();
    }
  });
}

function renderStage() {
  const item = CANDIDATES.find(c => c.id === selectedId) || CANDIDATES[0];
  document.getElementById('stageEn').textContent = item.name;
  document.getElementById('stageCn').textContent = `${item.cn} · MONOCHROME DARKROOM`;
  document.getElementById('stageOriginTag').textContent = item.origin;
  document.getElementById('storeEn').textContent = item.storeEn;
  document.getElementById('storeCn').textContent = item.storeCn;
  document.getElementById('storeIpa').textContent = `读音参考：${item.ipa}`;
  document.getElementById('decName').textContent = item.name;
  document.getElementById('decCn').textContent = item.cn;

  const row = document.getElementById('stageAudioRow');
  row.innerHTML = '';
  item.audios.forEach(a => {
    const btn = document.createElement('button');
    btn.className = 'mech-btn';
    btn.textContent = `▶ 试听${a.label}`;
    btn.onclick = () => playAudio(a.key, btn);
    row.appendChild(btn);
  });
}

function renderCards() {
  const grid = document.getElementById('cardsGrid');
  grid.innerHTML = '';
  document.getElementById('favCount').textContent = favs.size;

  const list = CANDIDATES.filter(c => {
    if (activeFilter === 'intl') return c.category === 'intl';
    if (activeFilter === 'cn')   return c.category === 'cn';
    if (activeFilter === 'fav')  return favs.has(c.id);
    return true;
  });

  if (!list.length) {
    grid.innerHTML = '<div style="grid-column:1/-1;text-align:center;color:var(--ink-muted);padding:36px;">还没有收藏候选名，点卡片右下角 ☆ 可加入决赛圈。</div>';
    return;
  }

  list.forEach(item => {
    const card = document.createElement('article');
    card.className = 'name-card' + (item.id === selectedId ? ' selected' : '');
    const isFav = favs.has(item.id);
    card.innerHTML = `
      <div class="card-top">
        <div>
          <div class="card-name">
            <span>${item.name}</span>
            <span class="badge ${item.category === 'cn' ? 'cn-origin' : ''}">${item.category === 'cn' ? '中文英译' : '国际银盐'}</span>
          </div>
          <div class="card-cn-line">中文名建议：${item.cn}</div>
        </div>
        <div class="card-origin">${item.origin}</div>
      </div>
      <p class="card-desc">${item.desc}</p>
      <div class="card-actions">
        <div class="audio-btns"></div>
        <button class="star-btn ${isFav ? 'starred' : ''}" data-star="${item.id}">${isFav ? '★ 已入决赛圈' : '☆ 收藏对比'}</button>
      </div>
    `;

    card.onclick = (e) => {
      if (e.target.closest('button')) return;
      selectedId = item.id;
      renderStage();
      renderCards();
      playAudio(item.audios[0].key);
    };

    const audioBox = card.querySelector('.audio-btns');
    item.audios.forEach(a => {
      const btn = document.createElement('button');
      btn.className = 'mech-btn';
      btn.textContent = `▶ ${a.label}`;
      btn.onclick = (e) => {
        e.stopPropagation();
        selectedId = item.id;
        renderStage();
        renderCards();
        playAudio(a.key, btn);
      };
      audioBox.appendChild(btn);
    });

    card.querySelector('.star-btn').onclick = (e) => {
      e.stopPropagation();
      if (favs.has(item.id)) favs.delete(item.id); else favs.add(item.id);
      localStorage.setItem('plata_name_favs_v1', JSON.stringify([...favs]));
      renderCards();
    };

    grid.appendChild(card);
  });
}

document.querySelectorAll('#tabGroup .tab-btn').forEach(btn => {
  btn.onclick = () => {
    activeFilter = btn.dataset.filter;
    document.querySelectorAll('#tabGroup .tab-btn').forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
    renderCards();
  };
});

document.getElementById('playAllBtn').onclick = async () => {
  showToast('正在按顺序播放 10 个名称原声发音...');
  for (const item of CANDIDATES) {
    selectedId = item.id;
    renderStage();
    renderCards();
    await playAudio(item.audios[0].key);
    await new Promise(r => setTimeout(r, 380));
  }
};

document.getElementById('lockBtn').onclick = async () => {
  const item = CANDIDATES.find(c => c.id === selectedId);
  const text = `最终品牌名锁定为：${item.name}（中文名：${item.cn}），请同步更新 App 顶板铭文、App Store 名称与工程配置。`;
  try {
    await navigator.clipboard.writeText(text);
    showToast(`已复制确认指令：${item.name}（可直接粘贴回复）`);
  } catch (_) {
    showToast(`已选中：${item.name}（${item.cn}）`);
  }
};

renderStage();
renderCards();
