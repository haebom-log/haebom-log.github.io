(() => {
  "use strict";

  const DATA_URL = "./items.json";
  const DEFAULT_TAGS = ["전체", "책상장비", "추천템", "IT기기", "생활꿀템", "시즌픽"];
  const PLACEHOLDER_TOKENS = ["#replace-with-", "@REPLACE_HANDLE"];

  const PLATFORM_CONFIG = {
    coupang: {
      label: "쿠팡",
      programName: "쿠팡 파트너스",
      cta: "쿠팡에서 보기",
      badgeClass: "pill--platform-coupang",
    },
    toss: {
      label: "토스쇼핑",
      programName: "토스쇼핑 쉐어링크",
      cta: "토스쇼핑에서 보기",
      badgeClass: "pill--platform-toss",
    },
    naver: {
      label: "네이버",
      programName: "네이버 쇼핑 커넥트",
      cta: "네이버에서 보기",
      badgeClass: "pill--platform-naver",
    },
  };
  const PLATFORM_ORDER = ["coupang", "toss", "naver"];

  const state = {
    data: null,
    pool: [],
    meta: {
      hiddenEnded: 0,
      hiddenSample: 0,
      isSamplePreview: false,
      keepEndedFallback: false,
    },
    query: "",
    activeTag: "전체",
    sortMode: "latest", // "latest" | "id"
    toastTimer: null,
  };

  const dom = {
    banner: document.getElementById("affiliate-banner"),
    bannerText: document.getElementById("affiliate-notice-text"),
    logoImg: document.getElementById("profile-logo-img"),
    logoFallback: document.getElementById("profile-logo-fallback"),
    brandName: document.getElementById("brand-name"),
    brandHandle: document.getElementById("brand-handle"),
    brandBio: document.getElementById("brand-bio"),
    socialLinksNav: document.getElementById("social-links-nav"),
    socialThreads: document.getElementById("social-threads"),
    socialInstagram: document.getElementById("social-instagram"),
    socialFacebook: document.getElementById("social-facebook"),
    shareLinkBtn: document.getElementById("share-link-btn"),
    updateBar: document.getElementById("update-bar"),
    updateBarText: document.getElementById("update-bar-text"),
    updateBarCount: document.getElementById("update-bar-count"),
    freeToolSection: document.getElementById("free-tool-section"),
    alwaysDealSection: document.getElementById("always-deal-section"),
    coreBar: document.getElementById("core-assets-nav"),
    searchInput: document.getElementById("search-input"),
    searchClearBtn: document.getElementById("search-clear-btn"),
    tagChips: document.getElementById("tag-chips"),
    resultCount: document.getElementById("result-count"),
    samplePreviewPill: document.getElementById("sample-preview-pill"),
    sortToggleBtn: document.getElementById("sort-toggle-btn"),
    sortToggleLabel: document.getElementById("sort-toggle-label"),
    hiddenSummary: document.getElementById("hidden-summary"),
    skeleton: document.getElementById("skeleton"),
    heroSlot: document.getElementById("hero-slot"),
    gridHeading: document.getElementById("grid-heading"),
    gridHeadingTitle: document.getElementById("grid-heading-title"),
    gridHeadingCount: document.getElementById("grid-heading-count"),
    itemsList: document.getElementById("items-list"),
    widgetSection: document.getElementById("widget-section"),
    widgetList: document.getElementById("widget-list"),
    emptyState: document.getElementById("empty-state"),
    resetFiltersBtn: document.getElementById("reset-filters-btn"),
    poolEmptyState: document.getElementById("pool-empty-state"),
    poolEmptyDesc: document.getElementById("pool-empty-desc"),
    errorState: document.getElementById("error-state"),
    errorStateDesc: document.getElementById("error-state-desc"),
    retryLoadBtn: document.getElementById("retry-load-btn"),
    footerCopy: document.getElementById("footer-copy"),
    toast: document.getElementById("toast"),
  };

  function todayKST() {
    try {
      return new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Seoul" }).format(new Date());
    } catch {
      const now = new Date();
      const y = now.getFullYear();
      const m = String(now.getMonth() + 1).padStart(2, "0");
      const d = String(now.getDate()).padStart(2, "0");
      return `${y}-${m}-${d}`;
    }
  }

  function syncBannerHeight() {
    if (!dom.banner) return;
    const h = dom.banner.hidden ? 0 : Math.ceil(dom.banner.getBoundingClientRect().height);
    document.documentElement.style.setProperty("--banner-height", `${h}px`);
  }

  function showToast(message) {
    if (!dom.toast) return;
    dom.toast.textContent = message;
    dom.toast.hidden = false;
    window.clearTimeout(state.toastTimer);
    state.toastTimer = window.setTimeout(() => {
      dom.toast.hidden = true;
    }, 2800);
  }

  async function copyTextWithFallback(text, successMsg) {
    try {
      if (navigator.clipboard && typeof navigator.clipboard.writeText === "function") {
        await navigator.clipboard.writeText(text);
      } else {
        throw new Error("Clipboard API unavailable");
      }
      showToast(successMsg);
    } catch {
      const temp = document.createElement("textarea");
      temp.value = text;
      temp.setAttribute("readonly", "");
      temp.style.position = "fixed";
      temp.style.opacity = "0";
      document.body.appendChild(temp);
      temp.select();
      try {
        document.execCommand("copy");
        showToast(successMsg);
      } catch {
        showToast("복사에 실패했습니다. 주소창에서 직접 복사해 주세요.");
      } finally {
        document.body.removeChild(temp);
      }
    }
  }

  function copyItemDeepLink(itemId) {
    const cleanId = String(itemId || "").trim();
    const base = `${window.location.origin}${window.location.pathname}`;
    const deepLink = `${base}?q=${encodeURIComponent(cleanId)}`;
    copyTextWithFallback(deepLink, `${cleanId}번 링크 복사됨`);
  }

  function isPlaceholderUrl(url) {
    if (!url || typeof url !== "string") return true;
    return PLACEHOLDER_TOKENS.some((token) => url.includes(token));
  }

  function isSafeHref(url) {
    if (!url || typeof url !== "string") return false;
    if (url.startsWith("#")) return true;
    try {
      const parsed = new URL(url, window.location.href);
      return parsed.protocol === "https:" || parsed.protocol === "http:";
    } catch {
      return false;
    }
  }

  function buildCoreAssetUrl(rawUrl, slug) {
    if (!isSafeHref(rawUrl) || rawUrl.startsWith("#")) return "#";
    try {
      const url = new URL(rawUrl);
      url.searchParams.set("utm_source", "linkhub");
      url.searchParams.set("utm_medium", "core_bar");
      url.searchParams.set("utm_campaign", slug || "core");
      return url.toString();
    } catch {
      return rawUrl;
    }
  }

  function parseQueryNumber(query) {
    const match = query.trim().match(/^#?(\d+)번?$/);
    return match ? Number.parseInt(match[1], 10) : null;
  }

  function parseItemIdNumber(id) {
    const num = Number.parseInt(String(id || "").trim(), 10);
    return Number.isNaN(num) ? null : num;
  }

  function normalizePlatform(rawPlatform) {
    if (!rawPlatform || typeof rawPlatform !== "string") return null;
    const key = rawPlatform.trim().toLowerCase();
    return PLATFORM_CONFIG[key] ? key : null;
  }

  function isSample(item) {
    if (!item) return false;
    if (item.sample === true) return true;
    const title = String(item.title || "").trim();
    if (title.startsWith("[샘플]")) return true;
    return isPlaceholderUrl(item.url);
  }

  function isValidIsoDate(str) {
    return typeof str === "string" && /^\d{4}-\d{2}-\d{2}$/.test(str.trim());
  }

  function isEnded(item, todayStr) {
    if (!item || !isValidIsoDate(item.deadline)) return false;
    return item.deadline.trim() < todayStr;
  }

  function getDeadlineInfo(deadlineStr, todayStr) {
    if (!isValidIsoDate(deadlineStr)) return null;
    const [ty, tm, td] = todayStr.split("-").map(Number);
    const [dy, dm, dd] = deadlineStr.trim().split("-").map(Number);
    const todayUtc = Date.UTC(ty, tm - 1, td);
    const targetUtc = Date.UTC(dy, dm - 1, dd);
    const diffDays = Math.round((targetUtc - todayUtc) / 86400000);

    if (diffDays > 0) {
      return {
        text: `D-${diffDays}`,
        urgent: diffDays <= 3,
        ended: false,
      };
    }
    if (diffDays === 0) {
      return {
        text: "오늘 마감",
        urgent: true,
        ended: false,
      };
    }
    return {
      text: "마감 확인",
      urgent: false,
      ended: true,
    };
  }

  /**
   * 3.1 숨김 규칙 (hidden, sample, deadline)
   */
  function computePool(rawItems, site) {
    const todayStr = todayKST();
    const visible = (Array.isArray(rawItems) ? rawItems : []).filter((item) => item && !item.hidden);

    // 2. 샘플 처리
    const realItems = visible.filter((item) => !isSample(item));
    const hideSamplesOpt = site.hideSamples !== false;
    let afterSample = visible;
    let hiddenSample = 0;
    let isSamplePreview = false;

    if (realItems.length > 0 && hideSamplesOpt) {
      hiddenSample = visible.length - realItems.length;
      afterSample = realItems;
    } else if (visible.length > 0 && realItems.length === 0) {
      isSamplePreview = true;
    }

    // 3. 마감 처리
    const hideEndedOpt = site.hideEnded !== false;
    const activeItems = afterSample.filter((item) => !isEnded(item, todayStr));
    let finalPool = afterSample;
    let hiddenEnded = 0;
    let keepEndedFallback = false;

    if (hideEndedOpt && activeItems.length > 0) {
      hiddenEnded = afterSample.length - activeItems.length;
      finalPool = activeItems;
    } else if (hideEndedOpt && afterSample.length > 0 && activeItems.length === 0) {
      keepEndedFallback = true;
      finalPool = afterSample;
    }

    return {
      pool: finalPool,
      meta: {
        hiddenEnded,
        hiddenSample,
        isSamplePreview,
        keepEndedFallback,
      },
    };
  }

  function formatKoreanMonthDay(isoDate) {
    if (!isValidIsoDate(isoDate)) return "";
    const [, m, d] = isoDate.trim().split("-").map(Number);
    return `${m}월 ${d}일 확인`;
  }

  function setupLogoFallback(logoPath, brandName) {
    const showSvgFallback = () => {
      dom.logoImg.setAttribute("hidden", "");
      dom.logoFallback.removeAttribute("hidden");
    };
    const showImage = () => {
      dom.logoImg.removeAttribute("hidden");
      dom.logoFallback.setAttribute("hidden", "");
    };

    dom.logoImg.alt = `${brandName} 프로필 로고`;
    dom.logoImg.addEventListener("error", showSvgFallback, { once: true });
    dom.logoImg.addEventListener("load", showImage, { once: true });

    if (!logoPath) {
      showSvgFallback();
      return;
    }

    if (dom.logoImg.getAttribute("src") !== logoPath) {
      dom.logoImg.src = logoPath;
    }

    if (dom.logoImg.complete) {
      if (dom.logoImg.naturalWidth === 0) {
        showSvgFallback();
      } else {
        showImage();
      }
    }
  }

  function bindPlaceholderGuard(anchor, label) {
    anchor.addEventListener("click", (event) => {
      const href = anchor.getAttribute("href") || "";
      if (isPlaceholderUrl(href) || href === "#") {
        event.preventDefault();
        showToast(`${label} 링크는 items.json에 실제 주소를 넣으면 바로 열립니다.`);
      }
    });
  }

  function renderAffiliateBanner(site, pool) {
    const activePlatforms = new Set();
    pool.forEach((item) => {
      const p = normalizePlatform(item.platform);
      if (p) activePlatforms.add(p);
    });

    const programNames = PLATFORM_ORDER.filter((p) => activePlatforms.has(p)).map(
      (p) => PLATFORM_CONFIG[p].programName
    );

    if (programNames.length > 0) {
      dom.banner.hidden = false;
      dom.bannerText.textContent = `${programNames.join(" · ")} 활동의 일환으로, 이에 따른 일정액의 수수료를 제공받습니다.`;
    } else if (site.affiliateNotice) {
      dom.banner.hidden = false;
      dom.bannerText.textContent = site.affiliateNotice;
    } else {
      dom.banner.hidden = true;
    }

    syncBannerHeight();
  }

  function renderSiteMeta(site) {
    const brandName = site.brandName || "해봄로그";
    document.title = `${brandName} | 실사용 큐레이션 링크 허브`;

    dom.brandName.textContent = brandName;
    const handleText = (site.handle || "").trim();
    dom.brandHandle.textContent = handleText;
    dom.brandHandle.hidden = !handleText;
    dom.brandBio.textContent = site.bio || "";
    dom.footerCopy.textContent = `© ${new Date().getFullYear()} ${brandName}`;

    setupLogoFallback(site.logoPath, brandName);

    const socials = site.socials || {};
    const socialEntries = [
      { el: dom.socialThreads, url: socials.threads, label: "스레드" },
      { el: dom.socialInstagram, url: socials.instagram, label: "인스타그램" },
      { el: dom.socialFacebook, url: socials.facebook, label: "페이스북" },
    ];

    let visibleSocialCount = 0;
    socialEntries.forEach(({ el, url, label }) => {
      if (!el) return;
      const cleanUrl = typeof url === "string" ? url.trim() : "";
      if (!cleanUrl) {
        el.hidden = true;
        return;
      }
      el.hidden = false;
      el.href = isSafeHref(cleanUrl) ? cleanUrl : "#";
      bindPlaceholderGuard(el, label);
      visibleSocialCount += 1;
    });

    if (dom.socialLinksNav) {
      dom.socialLinksNav.hidden = visibleSocialCount === 0;
    }

    syncBannerHeight();
  }

  function isTopBannerItem(item) {
    return Boolean(item && item.placement === "top-banner");
  }

  function formatAlwaysDealLabel(item) {
    if (item && item.shortLabel && String(item.shortLabel).trim()) {
      return String(item.shortLabel).trim();
    }
    return String((item && item.title) || "")
      .replace(/^토스쇼핑\s+/, "")
      .replace(/\s*특가\s*모음$/, "")
      .replace(/보상관$/, "보상")
      .trim();
  }

  function renderAlwaysDealSection(bannerItems, isFiltered) {
    if (!dom.alwaysDealSection) return;
    dom.alwaysDealSection.textContent = "";

    if (isFiltered || !Array.isArray(bannerItems) || bannerItems.length === 0) {
      dom.alwaysDealSection.hidden = true;
      return;
    }

    const ordered = bannerItems.slice().sort((a, b) => {
      const na = parseItemIdNumber(a.id);
      const nb = parseItemIdNumber(b.id);
      if (na !== null && nb !== null && na !== nb) return na - nb;
      return String(a.id || "").localeCompare(String(b.id || ""));
    });

    const card = document.createElement("div");
    card.className = "always-deal-card";

    const head = document.createElement("div");
    head.className = "always-deal-card__head";

    const badge = document.createElement("span");
    badge.className = "always-deal-badge";
    badge.textContent = "상시 특가 · 제휴";
    head.appendChild(badge);

    const title = document.createElement("span");
    title.className = "always-deal-card__title";
    title.textContent = "토스쇼핑 바로가기 모음";
    head.appendChild(title);

    card.appendChild(head);

    const chips = document.createElement("div");
    chips.className = "always-deal-chips";

    ordered.forEach((item) => {
      const chip = document.createElement("a");
      chip.className = "always-deal-chip";
      const rawUrl = typeof item.url === "string" ? item.url.trim() : "#";
      chip.href = isSafeHref(rawUrl) ? rawUrl : "#";
      chip.target = "_blank";
      chip.rel = "noopener sponsored";
      chip.textContent = `${formatAlwaysDealLabel(item)} →`;
      if (item.summary) {
        chip.title = item.summary;
      }
      chips.appendChild(chip);
    });

    card.appendChild(chips);
    dom.alwaysDealSection.appendChild(card);
    dom.alwaysDealSection.hidden = false;
  }

  function renderUpdateBar(site, pool) {
    if (!dom.updateBar) return;
    const bannerCount = pool.filter(isTopBannerItem).length;
    const pickCount = pool.length - bannerCount;
    let lastUpdated = (site.lastUpdated || "").trim();

    if (!lastUpdated && pool.length > 0) {
      const latestIso = pool
        .map((it) => (isValidIsoDate(it.updatedAt) ? it.updatedAt.trim() : ""))
        .filter(Boolean)
        .sort()
        .pop();
      if (latestIso) {
        lastUpdated = formatKoreanMonthDay(latestIso);
      }
    }

    const updateSummary = (site.updateSummary || "가격·배송 직접 체크").trim();
    if (!lastUpdated && pool.length === 0) {
      dom.updateBar.hidden = true;
      return;
    }

    dom.updateBar.hidden = false;
    dom.updateBarText.textContent = lastUpdated
      ? `${lastUpdated} · ${updateSummary}`
      : updateSummary;
    dom.updateBarCount.textContent =
      bannerCount > 0
        ? `등록 픽 ${pickCount}개 · 상시 특가 ${bannerCount}개`
        : `등록 픽 ${pickCount}개`;
  }

  function renderCoreAssets(coreAssets) {
    dom.coreBar.textContent = "";
    const list = Array.isArray(coreAssets) ? coreAssets.filter((a) => a && a.url) : [];
    if (list.length === 0) {
      dom.coreBar.hidden = true;
      return;
    }
    dom.coreBar.hidden = false;
    list.forEach((asset) => {
      const link = document.createElement("a");
      link.className = "core-bar__btn";
      link.href = buildCoreAssetUrl(asset.url, asset.slug);
      link.target = "_blank";
      link.rel = "noopener noreferrer";
      link.textContent = asset.label || asset.slug || "바로가기";
      dom.coreBar.appendChild(link);
    });
  }

  function getAvailableTags(pool) {
    const counts = new Map();
    counts.set("전체", pool.length);

    pool.forEach((item) => {
      if (Array.isArray(item.tags)) {
        item.tags.forEach((t) => {
          const clean = String(t || "").trim();
          if (clean) counts.set(clean, (counts.get(clean) || 0) + 1);
        });
      }
    });

    const ordered = [];
    DEFAULT_TAGS.forEach((t) => {
      if (t === "전체" || (counts.get(t) || 0) > 0) {
        ordered.push({ tag: t, count: counts.get(t) || 0 });
      }
    });

    counts.forEach((count, tag) => {
      if (count > 0 && !DEFAULT_TAGS.includes(tag)) {
        ordered.push({ tag, count });
      }
    });

    return ordered;
  }

  function renderTagChips(tagEntries) {
    dom.tagChips.textContent = "";
    if (tagEntries.length <= 1 && state.pool.length === 0) {
      dom.tagChips.hidden = true;
      return;
    }
    dom.tagChips.hidden = false;

    tagEntries.forEach(({ tag, count }) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "tag-chip";
      btn.dataset.tag = tag;

      const labelSpan = document.createElement("span");
      labelSpan.textContent = tag === "전체" ? "전체" : `#${tag}`;
      btn.appendChild(labelSpan);

      const countSpan = document.createElement("span");
      countSpan.className = "tag-chip__count";
      countSpan.textContent = String(count);
      btn.appendChild(countSpan);

      const isActive = state.activeTag === tag;
      btn.setAttribute("aria-pressed", String(isActive));

      btn.addEventListener("click", () => {
        state.activeTag = tag;
        updateTagChipStates();
        renderAll();
      });

      dom.tagChips.appendChild(btn);
    });
  }

  function updateTagChipStates(scrollIntoView = false) {
    const buttons = dom.tagChips.querySelectorAll(".tag-chip");
    buttons.forEach((btn) => {
      const active = btn.dataset.tag === state.activeTag;
      btn.setAttribute("aria-pressed", String(active));
      if (active && scrollIntoView && typeof btn.scrollIntoView === "function") {
        btn.scrollIntoView({ behavior: "smooth", block: "nearest", inline: "center" });
      }
    });
  }

  function sortItems(items) {
    return [...items].sort((a, b) => {
      if (state.sortMode === "id") {
        const numA = parseItemIdNumber(a.id) ?? Number.MAX_SAFE_INTEGER;
        const numB = parseItemIdNumber(b.id) ?? Number.MAX_SAFE_INTEGER;
        return numA - numB;
      }

      const dateCompare = String(b.updatedAt || "").localeCompare(String(a.updatedAt || ""));
      if (dateCompare !== 0) return dateCompare;

      const numA = parseItemIdNumber(a.id) ?? Number.MAX_SAFE_INTEGER;
      const numB = parseItemIdNumber(b.id) ?? Number.MAX_SAFE_INTEGER;
      return numA - numB;
    });
  }

  function filterItems(items) {
    const q = state.query.trim();
    const qLower = q.toLowerCase();
    const qNum = parseQueryNumber(q);

    return items
      .filter((item) => {
        if (state.activeTag !== "전체") {
          const itemTags = Array.isArray(item.tags) ? item.tags : [];
          if (!itemTags.includes(state.activeTag)) return false;
        }

        if (!q) return true;

        const itemNum = parseItemIdNumber(item.id);
        if (qNum !== null && itemNum !== null && qNum === itemNum) {
          return true;
        }

        const platformKey = normalizePlatform(item.platform);
        const platformLabel = platformKey ? PLATFORM_CONFIG[platformKey].label : "";

        const searchable = [
          item.id,
          item.title,
          item.summary,
          item.checkNote,
          item.why,
          item.benefitBadge,
          item.priceInfo,
          item.badge,
          platformKey,
          platformLabel,
          ...(Array.isArray(item.tags) ? item.tags : []),
        ]
          .filter(Boolean)
          .join(" ")
          .toLowerCase();

        return searchable.includes(qLower);
      })
      .map((item) => {
        const itemNum = parseItemIdNumber(item.id);
        const exactIdMatch = qNum !== null && itemNum !== null && qNum === itemNum;
        return { item, exactIdMatch };
      });
  }

  function createArrowIcon() {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("width", "15");
    svg.setAttribute("height", "15");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "2.2");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("aria-hidden", "true");
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute("d", "M5 12h14m-6-6 6 6-6 6");
    svg.appendChild(path);
    return svg;
  }

  function createCopyIcon() {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("width", "16");
    svg.setAttribute("height", "16");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "2");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("aria-hidden", "true");
    const path1 = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path1.setAttribute("d", "M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71");
    const path2 = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path2.setAttribute("d", "M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71");
    svg.appendChild(path1);
    svg.appendChild(path2);
    return svg;
  }

  function createMediaFallback(item) {
    const box = document.createElement("div");
    box.className = "media--empty";
    const mark = document.createElement("span");
    mark.className = "media--empty__mark";
    mark.textContent = item.id ? `#${item.id}` : "W";
    box.appendChild(mark);
    const sub = document.createElement("span");
    sub.className = "media--empty__sub";
    sub.textContent = "해봄로그 픽";
    box.appendChild(sub);
    return box;
  }

  function buildMediaContent(container, item) {
    const imgUrl = typeof item.image === "string" ? item.image.trim() : "";
    if (!imgUrl) {
      container.appendChild(createMediaFallback(item));
      return;
    }

    const img = document.createElement("img");
    img.src = imgUrl;
    img.alt = item.imageAlt || item.title || "상품 이미지";
    img.loading = "lazy";
    img.decoding = "async";
    img.addEventListener(
      "error",
      () => {
        img.remove();
        container.appendChild(createMediaFallback(item));
      },
      { once: true }
    );
    container.appendChild(img);
  }

  function attachOutboundLink(anchor, item, platformMeta) {
    const rawUrl = typeof item.url === "string" ? item.url : "#";
    const placeholder = isPlaceholderUrl(rawUrl);
    anchor.href = !placeholder && isSafeHref(rawUrl) ? rawUrl : rawUrl || "#";

    if (!placeholder) {
      anchor.target = "_blank";
      anchor.rel = item.isAffiliate || platformMeta ? "noopener sponsored" : "noopener noreferrer";
    } else {
      anchor.addEventListener("click", (event) => {
        event.preventDefault();
        const targetName = platformMeta ? `${platformMeta.label} 제휴` : "제휴";
        showToast(`샘플 항목입니다. items.json에 실제 ${targetName} 링크를 넣어주세요.`);
      });
    }
  }

  function createHeroCard(item, exactIdMatch) {
    const todayStr = todayKST();
    const platformKey = normalizePlatform(item.platform);
    const platformMeta = platformKey ? PLATFORM_CONFIG[platformKey] : null;
    const deadlineInfo = getDeadlineInfo(item.deadline, todayStr);

    const card = document.createElement("article");
    card.className = "hero-card is-hero";
    if (exactIdMatch) card.classList.add("is-exact-match");
    if (deadlineInfo && deadlineInfo.ended) card.classList.add("is-ended");

    // 미디어 링크 (16:9)
    const mediaLink = document.createElement("a");
    mediaLink.className = "hero-card__media";
    attachOutboundLink(mediaLink, item, platformMeta);
    buildMediaContent(mediaLink, item);

    const tl = document.createElement("div");
    tl.className = "media-badges-tl";
    const idPill = document.createElement("span");
    idPill.className = "pill pill--id";
    idPill.textContent = String(item.id || "--");
    tl.appendChild(idPill);

    const heroPill = document.createElement("span");
    heroPill.className = "pill pill--hero";
    heroPill.textContent = "오늘의 1픽";
    tl.appendChild(heroPill);
    mediaLink.appendChild(tl);

    const tr = document.createElement("div");
    tr.className = "media-badges-tr";
    if (platformMeta) {
      const pPill = document.createElement("span");
      pPill.className = `pill ${platformMeta.badgeClass}`;
      pPill.textContent = platformMeta.label;
      tr.appendChild(pPill);
    }
    if (deadlineInfo) {
      const dPill = document.createElement("span");
      dPill.className = deadlineInfo.ended
        ? "pill pill--ended"
        : deadlineInfo.urgent
          ? "pill pill--dday"
          : "pill pill--dday-normal";
      dPill.textContent = deadlineInfo.text;
      tr.appendChild(dPill);
    }
    mediaLink.appendChild(tr);

    // 본문 영역
    const body = document.createElement("div");
    body.className = "hero-card__body";

    const infoLink = document.createElement("a");
    infoLink.className = "hero-card__info-link";
    attachOutboundLink(infoLink, item, platformMeta);

    const title = document.createElement("h2");
    title.className = "hero-card__title";
    title.textContent = item.title || "";
    infoLink.appendChild(title);

    const checkText = (item.checkNote || item.why || item.summary || "").trim();
    if (checkText) {
      const checkEl = document.createElement("p");
      checkEl.className = "hero-card__check";
      const icon = document.createElement("span");
      icon.className = "check-icon";
      icon.setAttribute("aria-hidden", "true");
      icon.textContent = "✓";
      const txt = document.createElement("span");
      txt.textContent = checkText;
      checkEl.appendChild(icon);
      checkEl.appendChild(txt);
      infoLink.appendChild(checkEl);
    }

    if (item.benefitBadge || item.priceInfo || item.checkedAt) {
      const metaRow = document.createElement("div");
      metaRow.className = "deal-meta-row";
      if (item.benefitBadge) {
        const bEl = document.createElement("span");
        bEl.className = "benefit-chip";
        bEl.textContent = item.benefitBadge;
        metaRow.appendChild(bEl);
      }
      if (item.priceInfo) {
        const pEl = document.createElement("span");
        pEl.className = "price-text";
        pEl.textContent = item.priceInfo;
        metaRow.appendChild(pEl);

        const note = document.createElement("span");
        note.className = "meta-note";
        note.textContent = "변동 가능";
        metaRow.appendChild(note);
      }
      if (item.checkedAt) {
        const cEl = document.createElement("span");
        cEl.className = "meta-note";
        cEl.textContent = `${item.checkedAt} 확인`;
        metaRow.appendChild(cEl);
      }
      infoLink.appendChild(metaRow);
    }

    if (Array.isArray(item.tags) && item.tags.length > 0) {
      const tagRow = document.createElement("div");
      tagRow.className = "tag-row";
      item.tags.slice(0, 3).forEach((t) => {
        const span = document.createElement("span");
        span.className = "mini-tag";
        span.textContent = `#${t}`;
        tagRow.appendChild(span);
      });
      infoLink.appendChild(tagRow);
    }

    body.appendChild(infoLink);

    // 하단 액션 행: 주 CTA + 48x48 복사 버튼 나란히 배치 (<a> 외부 분리)
    const actions = document.createElement("div");
    actions.className = "hero-card__actions";

    const cta = document.createElement("a");
    cta.className = "hero-cta";
    attachOutboundLink(cta, item, platformMeta);
    cta.textContent = item.ctaLabel || (platformMeta ? platformMeta.cta : "상품 보기");
    const arrowWrap = document.createElement("span");
    arrowWrap.className = "cta-arrow";
    arrowWrap.appendChild(createArrowIcon());
    cta.appendChild(arrowWrap);
    actions.appendChild(cta);

    const copyBtn = document.createElement("button");
    copyBtn.type = "button";
    copyBtn.className = "card-copy-btn hero-copy-btn";
    copyBtn.setAttribute("aria-label", `${item.id}번 딥링크 복사`);
    copyBtn.title = `${item.id}번 링크 복사`;
    copyBtn.appendChild(createCopyIcon());
    copyBtn.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      copyItemDeepLink(item.id);
    });
    actions.appendChild(copyBtn);

    body.appendChild(actions);

    card.appendChild(mediaLink);
    card.appendChild(body);

    const heroWidgetIframe =
      platformKey === "coupang" ? parseCoupangWidgetIframe(item.widgetHtml) : null;
    if (heroWidgetIframe) {
      card.classList.add("has-widget");
      const widgetWrap = document.createElement("div");
      widgetWrap.className = "hero-card__widget";
      widgetWrap.appendChild(heroWidgetIframe);
      card.appendChild(widgetWrap);
    }

    return card;
  }

  function createGridCard(item, exactIdMatch) {
    const todayStr = todayKST();
    const platformKey = normalizePlatform(item.platform);
    const platformMeta = platformKey ? PLATFORM_CONFIG[platformKey] : null;
    const deadlineInfo = getDeadlineInfo(item.deadline, todayStr);
    const widgetIframe =
      platformKey === "coupang" ? parseCoupangWidgetIframe(item.widgetHtml) : null;

    const card = document.createElement("article");
    card.className = "grid-card";
    if (widgetIframe) card.classList.add("has-widget");
    if (exactIdMatch) card.classList.add("is-exact-match");
    if (deadlineInfo && deadlineInfo.ended) card.classList.add("is-ended");
    card.setAttribute("role", "listitem");

    // 왼쪽 미디어 영역: 쿠팡 공식 위젯(120x240) 또는 기존 스펙 카드 PNG
    if (widgetIframe) {
      const widgetWrap = document.createElement("div");
      widgetWrap.className = "grid-card__widget-wrap";
      widgetWrap.appendChild(widgetIframe);
      card.appendChild(widgetWrap);
    } else {
      const mediaWrap = document.createElement("div");
      mediaWrap.className = "grid-card__media-wrap";

      const mediaLink = document.createElement("a");
      mediaLink.className = "grid-card__media";
      attachOutboundLink(mediaLink, item, platformMeta);
      buildMediaContent(mediaLink, item);

      if (platformMeta) {
        const tl = document.createElement("div");
        tl.className = "media-badges-tl";
        const pPill = document.createElement("span");
        pPill.className = `pill ${platformMeta.badgeClass}`;
        pPill.textContent = platformMeta.label;
        tl.appendChild(pPill);
        mediaLink.appendChild(tl);
      }

      if (deadlineInfo) {
        const tr = document.createElement("div");
        tr.className = "media-badges-tr";
        const dPill = document.createElement("span");
        dPill.className = deadlineInfo.ended
          ? "pill pill--ended"
          : deadlineInfo.urgent
            ? "pill pill--dday"
            : "pill pill--dday-normal";
        dPill.textContent = deadlineInfo.text;
        tr.appendChild(dPill);
        mediaLink.appendChild(tr);
      }

      mediaWrap.appendChild(mediaLink);
      card.appendChild(mediaWrap);
    }

    // 오른쪽 본문 영역 (min-width: 0, CTA + 복사 버튼 하단 배치)
    const body = document.createElement("div");
    body.className = "grid-card__body";

    const infoLink = document.createElement("a");
    infoLink.className = "grid-card__info-link";
    attachOutboundLink(infoLink, item, platformMeta);

    const idRow = document.createElement("div");
    idRow.className = "grid-card__id-row";

    const idGroup = document.createElement("div");
    idGroup.className = "grid-card__id-group";

    const numEl = document.createElement("span");
    numEl.className = "grid-card__num";
    numEl.textContent = `번호 ${String(item.id || "--")}`;
    idGroup.appendChild(numEl);

    if (widgetIframe && platformMeta) {
      const pPill = document.createElement("span");
      pPill.className = `pill ${platformMeta.badgeClass}`;
      pPill.textContent = platformMeta.label;
      idGroup.appendChild(pPill);
    }

    if (widgetIframe && deadlineInfo) {
      const dPill = document.createElement("span");
      dPill.className = deadlineInfo.ended
        ? "pill pill--ended"
        : deadlineInfo.urgent
          ? "pill pill--dday"
          : "pill pill--dday-normal";
      dPill.textContent = deadlineInfo.text;
      idGroup.appendChild(dPill);
    }

    idRow.appendChild(idGroup);

    if (item.checkedAt) {
      const dateEl = document.createElement("span");
      dateEl.className = "grid-card__date";
      dateEl.textContent = `${item.checkedAt} 확인`;
      idRow.appendChild(dateEl);
    }
    infoLink.appendChild(idRow);

    const title = document.createElement("h3");
    title.className = "grid-card__title";
    title.textContent = item.title || "";
    infoLink.appendChild(title);

    const checkText = (item.summary || item.checkNote || item.why || "").trim();
    if (checkText) {
      const checkEl = document.createElement("p");
      checkEl.className = "grid-card__check";
      checkEl.textContent = checkText;
      infoLink.appendChild(checkEl);
    }

    if (item.benefitBadge || item.priceInfo) {
      const dealRow = document.createElement("div");
      dealRow.className = "deal-meta-row";
      if (item.benefitBadge) {
        const bEl = document.createElement("span");
        bEl.className = "benefit-chip";
        bEl.textContent = item.benefitBadge;
        dealRow.appendChild(bEl);
      }
      if (item.priceInfo) {
        const pEl = document.createElement("span");
        pEl.className = "price-text";
        pEl.textContent = item.priceInfo;
        dealRow.appendChild(pEl);

        const note = document.createElement("span");
        note.className = "meta-note";
        note.textContent = "변동 가능";
        dealRow.appendChild(note);
      }
      infoLink.appendChild(dealRow);
    }

    if (Array.isArray(item.tags) && item.tags.length > 0) {
      const tagRow = document.createElement("div");
      tagRow.className = "tag-row";
      item.tags.slice(0, 3).forEach((t) => {
        const span = document.createElement("span");
        span.className = "mini-tag";
        span.textContent = `#${t}`;
        tagRow.appendChild(span);
      });
      infoLink.appendChild(tagRow);
    }

    body.appendChild(infoLink);

    // 하단 액션 행: '상품 보기 →' CTA (rel="noopener sponsored") + 복사 버튼 (광고차단기 대비)
    const actions = document.createElement("div");
    actions.className = "grid-card__actions";

    const cta = document.createElement("a");
    cta.className = "ghost-cta grid-card__cta";
    attachOutboundLink(cta, item, platformMeta);
    cta.textContent = item.ctaLabel || (platformMeta ? platformMeta.cta : "상품 보기");
    const arrowWrap = document.createElement("span");
    arrowWrap.className = "cta-arrow";
    arrowWrap.appendChild(createArrowIcon());
    cta.appendChild(arrowWrap);
    actions.appendChild(cta);

    const copyBtn = document.createElement("button");
    copyBtn.type = "button";
    copyBtn.className = "card-copy-btn grid-copy-btn";
    copyBtn.setAttribute("aria-label", `${item.id}번 딥링크 복사`);
    copyBtn.title = `${item.id}번 링크 복사`;
    copyBtn.appendChild(createCopyIcon());
    copyBtn.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      copyItemDeepLink(item.id);
    });
    actions.appendChild(copyBtn);

    body.appendChild(actions);
    card.appendChild(body);

    return card;
  }

  function renderHiddenSummary() {
    const parts = [];
    if (state.meta.hiddenEnded > 0) {
      parts.push(`마감된 픽 ${state.meta.hiddenEnded}개는 숨겼어요`);
    }
    if (state.meta.hiddenSample > 0) {
      parts.push(`샘플 ${state.meta.hiddenSample}개 제외`);
    }

    if (parts.length > 0) {
      dom.hiddenSummary.textContent = parts.join(" · ");
      dom.hiddenSummary.hidden = false;
    } else {
      dom.hiddenSummary.hidden = true;
    }
  }

  function parseCoupangWidgetIframe(rawHtml) {
    if (typeof rawHtml !== "string") return null;
    const trimmed = rawHtml.trim();
    if (!trimmed) return null;
    const tpl = document.createElement("template");
    tpl.innerHTML = trimmed;
    const iframe = tpl.content.querySelector("iframe");
    if (!iframe) return null;
    const src = (iframe.getAttribute("src") || "").trim();
    if (!/^https:\/\/(coupa\.ng|ads-partners\.coupang\.com)\//i.test(src)) return null;
    return iframe;
  }

  function formatWidgetLabel(item) {
    const idStr = String(item.id || "").trim();
    const rawTitle = String(item.shortTitle || item.title || "").trim();
    const shortName = rawTitle.replace(/\s*\([^)]*\)\s*/g, " ").trim();
    return idStr ? `${idStr} · ${shortName}` : shortName;
  }

  function renderWidgetSection() {
    // 위젯은 각 상품 카드 내부에 직접 렌더링되므로 하단 별도 섹션은 중복 방지를 위해 항상 숨김
    if (!dom.widgetSection || !dom.widgetList) return;
    dom.widgetList.textContent = "";
    dom.widgetSection.hidden = true;
  }

  function selectHeroItem(sortedPool) {
    const todayStr = todayKST();
    const pinnedActive = sortedPool.find((it) => it.pinned && !isEnded(it, todayStr));
    if (pinnedActive) return pinnedActive;
    const pinnedAny = sortedPool.find((it) => it.pinned);
    if (pinnedAny) return pinnedAny;
    return sortedPool[0] || null;
  }

  function renderAll() {
    if (!state.data) return;
    const allPool = state.pool;
    const bannerItems = allPool.filter(isTopBannerItem);
    const pool = allPool.filter((it) => !isTopBannerItem(it));
    const isFiltered = Boolean(state.query.trim()) || state.activeTag !== "전체";

    if (dom.freeToolSection) {
      dom.freeToolSection.hidden = isFiltered;
    }
    renderAlwaysDealSection(bannerItems, isFiltered);

    dom.skeleton.hidden = true;
    dom.errorState.hidden = true;
    dom.emptyState.hidden = true;
    dom.poolEmptyState.hidden = true;
    dom.heroSlot.textContent = "";
    dom.heroSlot.hidden = true;
    dom.itemsList.textContent = "";
    dom.gridHeading.hidden = true;
    if (dom.widgetSection && dom.widgetList) {
      dom.widgetList.textContent = "";
      dom.widgetSection.hidden = true;
    }

    dom.samplePreviewPill.hidden = !state.meta.isSamplePreview;
    dom.searchClearBtn.hidden = !state.query.length;
    renderHiddenSummary();

    // 풀 자체가 0건
    if (pool.length === 0) {
      dom.resultCount.textContent = "전체 0개 링크";
      dom.poolEmptyState.hidden = false;
      dom.poolEmptyDesc.textContent =
        state.meta.hiddenEnded > 0
          ? `마감된 픽 ${state.meta.hiddenEnded}개는 숨겼어요. 새 픽이 올라오면 바로 보여드릴게요.`
          : "새로운 실사용 템을 정리해 곧 업데이트할게요.";
      return;
    }

    const sorted = sortItems(pool);
    const filtered = filterItems(sorted);

    dom.resultCount.textContent = isFiltered
      ? `검색 결과 ${filtered.length}개 / 전체 ${pool.length}개`
      : `전체 ${pool.length}개 링크`;

    if (filtered.length === 0) {
      dom.emptyState.hidden = false;
      return;
    }

    // 필터 없을 때만 오늘의 1픽 히어로 분리
    let gridEntries = filtered;
    if (!isFiltered) {
      const heroItem = selectHeroItem(sorted);
      if (heroItem) {
        dom.heroSlot.appendChild(createHeroCard(heroItem, false));
        dom.heroSlot.hidden = false;
        gridEntries = filtered.filter(({ item }) => item !== heroItem);
      }
    }

    if (gridEntries.length > 0) {
      dom.gridHeading.hidden = false;
      dom.gridHeadingTitle.textContent = isFiltered ? "검색 결과" : "전체 픽";
      dom.gridHeadingCount.textContent = `${gridEntries.length}개`;

      const frag = document.createDocumentFragment();
      gridEntries.forEach(({ item, exactIdMatch }) => {
        frag.appendChild(createGridCard(item, exactIdMatch));
      });
      dom.itemsList.appendChild(frag);
    }

    renderWidgetSection(filtered);
  }

  function applyDeepLinksFromUrl(availableTags) {
    const params = new URLSearchParams(window.location.search);
    const qParam = params.get("q");
    if (qParam !== null) {
      state.query = qParam.trim();
      dom.searchInput.value = state.query;
    }

    const rawHash = window.location.hash.replace(/^#/, "");
    if (rawHash.startsWith("tag=")) {
      let decodedTag = rawHash.slice(4);
      try {
        decodedTag = decodeURIComponent(decodedTag);
      } catch {
        // 잘못된 인코딩은 원본 유지
      }
      if (availableTags.some((e) => e.tag === decodedTag)) {
        state.activeTag = decodedTag;
      }
    }
  }

  function resetAllFilters() {
    state.query = "";
    state.activeTag = "전체";
    dom.searchInput.value = "";
    updateTagChipStates();
    if (window.location.search || window.location.hash) {
      window.history.replaceState(null, "", window.location.pathname);
    }
    renderAll();
    dom.searchInput.focus();
  }

  function bindEvents() {
    dom.searchInput.addEventListener("input", (event) => {
      state.query = event.target.value;
      renderAll();
    });

    dom.searchClearBtn.addEventListener("click", () => {
      state.query = "";
      dom.searchInput.value = "";
      renderAll();
      dom.searchInput.focus();
    });

    dom.resetFiltersBtn.addEventListener("click", resetAllFilters);

    dom.sortToggleBtn.addEventListener("click", () => {
      state.sortMode = state.sortMode === "latest" ? "id" : "latest";
      dom.sortToggleLabel.textContent = state.sortMode === "latest" ? "최신순" : "번호순";
      renderAll();
    });

    dom.retryLoadBtn.addEventListener("click", () => {
      loadData();
    });

    if (dom.shareLinkBtn) {
      dom.shareLinkBtn.addEventListener("click", () => {
        copyTextWithFallback(window.location.href, "링크 복사됨");
      });
    }

    window.addEventListener("hashchange", () => {
      if (!state.data) return;
      const tagEntries = getAvailableTags(state.pool.filter((it) => !isTopBannerItem(it)));
      applyDeepLinksFromUrl(tagEntries);
      updateTagChipStates(true);
      renderAll();
    });

    window.addEventListener("resize", syncBannerHeight);
  }

  async function loadData() {
    dom.errorState.hidden = true;
    dom.emptyState.hidden = true;
    dom.poolEmptyState.hidden = true;
    dom.heroSlot.hidden = true;
    dom.gridHeading.hidden = true;
    dom.itemsList.textContent = "";
    dom.skeleton.hidden = false;
    dom.resultCount.textContent = "불러오는 중";

    try {
      const response = await fetch(DATA_URL, { cache: "no-store" });
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`);
      }
      const data = await response.json();
      if (!data || !Array.isArray(data.items)) {
        throw new Error("items.json 형식이 올바르지 않습니다.");
      }

      const site = data.site || {};
      const { pool, meta } = computePool(data.items, site);

      state.data = data;
      state.pool = pool;
      state.meta = meta;

      renderSiteMeta(site);
      renderAffiliateBanner(site, pool);
      renderUpdateBar(site, pool);
      renderCoreAssets(data.coreAssets || []);

      const tagEntries = getAvailableTags(pool.filter((it) => !isTopBannerItem(it)));
      applyDeepLinksFromUrl(tagEntries);
      renderTagChips(tagEntries);
      updateTagChipStates(true);
      renderAll();
    } catch (error) {
      dom.skeleton.hidden = true;
      dom.itemsList.textContent = "";
      dom.resultCount.textContent = "불러오기 실패";
      dom.errorState.hidden = false;
      dom.errorStateDesc.textContent =
        window.location.protocol === "file:"
          ? "로컬 파일 직접 열기에서는 JSON 로드가 제한될 수 있습니다. 로컬 서버 또는 GitHub Pages에서 열어 주세요."
          : `데이터를 불러오지 못했습니다 (${error.message}). 잠시 후 다시 시도해 주세요.`;
    }
  }

  syncBannerHeight();
  bindEvents();
  loadData();
})();
