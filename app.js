(() => {
  "use strict";

  const DATA_URL = "./items.json";
  const DEFAULT_TAGS = ["전체", "책상장비", "추천템", "IT기기", "생활꿀템", "시즌픽"];
  const PLACEHOLDER_TOKENS = ["#replace-with-", "@REPLACE_HANDLE"];

  const PLATFORM_CONFIG = {
    coupang: {
      label: "쿠팡",
      cta: "쿠팡에서 보기",
      notice: "쿠팡 파트너스 활동의 일환으로, 이에 따른 일정액의 수수료를 제공받습니다.",
      badgeClass: "item-badge--platform-coupang",
    },
    toss: {
      label: "토스쇼핑",
      cta: "토스쇼핑에서 보기",
      notice: "토스쇼핑 쉐어링크 활동의 일환으로, 이에 따른 일정액의 수수료를 제공받습니다.",
      badgeClass: "item-badge--platform-toss",
    },
    naver: {
      label: "네이버",
      cta: "네이버에서 보기",
      notice: "네이버 쇼핑 커넥트 활동의 일환으로, 판매 발생 시 수수료를 제공받습니다.",
      badgeClass: "item-badge--platform-naver",
    },
  };
  const PLATFORM_ORDER = ["coupang", "toss", "naver"];

  const state = {
    data: null,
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
    updateBar: document.getElementById("update-bar"),
    updateBarText: document.getElementById("update-bar-text"),
    updateBarCount: document.getElementById("update-bar-count"),
    coreBar: document.getElementById("core-assets-nav"),
    searchInput: document.getElementById("search-input"),
    searchClearBtn: document.getElementById("search-clear-btn"),
    tagChips: document.getElementById("tag-chips"),
    resultCount: document.getElementById("result-count"),
    sortToggleBtn: document.getElementById("sort-toggle-btn"),
    sortToggleLabel: document.getElementById("sort-toggle-label"),
    itemsList: document.getElementById("items-list"),
    emptyState: document.getElementById("empty-state"),
    resetFiltersBtn: document.getElementById("reset-filters-btn"),
    errorState: document.getElementById("error-state"),
    errorStateDesc: document.getElementById("error-state-desc"),
    retryLoadBtn: document.getElementById("retry-load-btn"),
    footerCopy: document.getElementById("footer-copy"),
    toast: document.getElementById("toast"),
  };

  function syncBannerHeight() {
    if (!dom.banner) return;
    const h = Math.ceil(dom.banner.getBoundingClientRect().height);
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

  /**
   * 대표 자산 3버튼 바 전용 UTM 부착 (기존 쿼리 파라미터 보존)
   */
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

  /**
   * 숫자 검색 정규화: "1", "01", "#1", "1번" -> 1
   */
  function parseQueryNumber(query) {
    const match = query.trim().match(/^#?(\d+)번?$/);
    return match ? Number.parseInt(match[1], 10) : null;
  }

  function parseItemIdNumber(id) {
    const num = Number.parseInt(String(id || "").trim(), 10);
    return Number.isNaN(num) ? null : num;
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

  function normalizePlatform(rawPlatform) {
    if (!rawPlatform || typeof rawPlatform !== "string") return null;
    const key = rawPlatform.trim().toLowerCase();
    return PLATFORM_CONFIG[key] ? key : null;
  }

  function renderAffiliateBanner(site, visibleItems) {
    const activePlatforms = new Set();
    visibleItems.forEach((item) => {
      const p = normalizePlatform(item.platform);
      if (p) activePlatforms.add(p);
    });

    const notices = PLATFORM_ORDER.filter((p) => activePlatforms.has(p)).map(
      (p) => PLATFORM_CONFIG[p].notice
    );

    if (notices.length > 0) {
      dom.banner.hidden = false;
      dom.bannerText.textContent = notices.join(" · ");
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
    document.title = `${brandName} | 통합 링크 허브`;

    if (site.affiliateNotice) {
      dom.bannerText.textContent = site.affiliateNotice;
    }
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

  function getAvailableTags(items) {
    const tagSet = new Set(DEFAULT_TAGS);
    items.forEach((item) => {
      if (Array.isArray(item.tags)) {
        item.tags.forEach((tag) => {
          if (tag && typeof tag === "string") tagSet.add(tag.trim());
        });
      }
    });
    return Array.from(tagSet);
  }

  function renderUpdateBar(site, visibleItems) {
    if (!dom.updateBar) return;
    const lastUpdated = (site.lastUpdated || "").trim();
    const updateSummary = (site.updateSummary || "가격·배송 직접 체크").trim();

    if (!lastUpdated && visibleItems.length === 0) {
      dom.updateBar.hidden = true;
      return;
    }

    dom.updateBar.hidden = false;
    dom.updateBarText.textContent = lastUpdated
      ? `${lastUpdated} · ${updateSummary}`
      : updateSummary;
    dom.updateBarCount.textContent = `등록 상품 ${visibleItems.length}개`;
  }

  function renderTagChips(tags, visibleItems) {
    dom.tagChips.textContent = "";
    const tagCounts = new Map();
    tagCounts.set("전체", visibleItems.length);
    visibleItems.forEach((item) => {
      if (Array.isArray(item.tags)) {
        item.tags.forEach((t) => {
          const clean = String(t || "").trim();
          if (clean) tagCounts.set(clean, (tagCounts.get(clean) || 0) + 1);
        });
      }
    });

    tags.forEach((tag) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "tag-chip";
      btn.setAttribute("role", "tab");
      btn.dataset.tag = tag;

      const labelSpan = document.createElement("span");
      labelSpan.textContent = tag === "전체" ? "전체" : `#${tag}`;
      btn.appendChild(labelSpan);

      const countSpan = document.createElement("span");
      countSpan.className = "tag-chip__count";
      countSpan.textContent = String(tagCounts.get(tag) || 0);
      btn.appendChild(countSpan);

      const isActive = state.activeTag === tag;
      btn.classList.toggle("is-active", isActive);
      btn.setAttribute("aria-selected", String(isActive));

      btn.addEventListener("click", () => {
        state.activeTag = tag;
        updateTagChipStates();
        renderItems();
      });

      dom.tagChips.appendChild(btn);
    });
  }

  function updateTagChipStates(scrollIntoView = false) {
    const buttons = dom.tagChips.querySelectorAll(".tag-chip");
    buttons.forEach((btn) => {
      const active = btn.dataset.tag === state.activeTag;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-selected", String(active));
      if (active && scrollIntoView && typeof btn.scrollIntoView === "function") {
        btn.scrollIntoView({ behavior: "smooth", block: "nearest", inline: "center" });
      }
    });
  }

  function sortItems(items) {
    return [...items].sort((a, b) => {
      const pinDiff = Number(Boolean(b.pinned)) - Number(Boolean(a.pinned));
      if (pinDiff !== 0) return pinDiff;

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
    svg.setAttribute("width", "14");
    svg.setAttribute("height", "14");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "2.2");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("aria-hidden", "true");

    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute("d", "M7 17 17 7M9 7h8v8");
    svg.appendChild(path);
    return svg;
  }

  function createCopyIcon() {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("width", "15");
    svg.setAttribute("height", "15");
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

  async function copyItemDeepLink(itemId) {
    const cleanId = String(itemId || "").trim();
    const base = `${window.location.origin}${window.location.pathname}`;
    const deepLink = `${base}?q=${encodeURIComponent(cleanId)}`;

    try {
      if (navigator.clipboard && typeof navigator.clipboard.writeText === "function") {
        await navigator.clipboard.writeText(deepLink);
      } else {
        throw new Error("Clipboard API unavailable");
      }
      showToast(`${cleanId}번 링크 복사됨`);
    } catch {
      const temp = document.createElement("textarea");
      temp.value = deepLink;
      temp.setAttribute("readonly", "");
      temp.style.position = "fixed";
      temp.style.opacity = "0";
      document.body.appendChild(temp);
      temp.select();
      try {
        document.execCommand("copy");
        showToast(`${cleanId}번 링크 복사됨`);
      } catch {
        showToast("링크 복사에 실패했습니다. 주소창에서 직접 복사해 주세요.");
      } finally {
        document.body.removeChild(temp);
      }
    }
  }

  function getDeadlineBadge(deadlineStr) {
    if (!deadlineStr || typeof deadlineStr !== "string") return null;
    const match = deadlineStr.trim().match(/^(\d{4})-(\d{2})-(\d{2})$/);
    if (!match) return null;

    const target = new Date(
      Number.parseInt(match[1], 10),
      Number.parseInt(match[2], 10) - 1,
      Number.parseInt(match[3], 10)
    );
    const now = new Date();
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const diffDays = Math.round((target.getTime() - today.getTime()) / 86400000);

    if (diffDays > 0) {
      return { text: `D-${diffDays}`, ended: false };
    }
    if (diffDays === 0) {
      return { text: "오늘 마감", ended: false };
    }
    return { text: "마감 확인", ended: true };
  }

  function createItemCard(item, exactIdMatch, isHeroPick = false) {
    const card = document.createElement("article");
    card.className = "item-card";
    if (item.pinned) card.classList.add("item-card--pinned");
    if (isHeroPick) card.classList.add("item-card--hero");
    if (exactIdMatch) card.classList.add("is-exact-match");
    card.setAttribute("role", "listitem");

    // 제휴 링크(쿠팡/토스쇼핑/네이버)는 임의 UTM·리다이렉트 없이 원본 URL 그대로 사용
    const platformKey = normalizePlatform(item.platform);
    const platformMeta = platformKey ? PLATFORM_CONFIG[platformKey] : null;
    const rawUrl = typeof item.url === "string" ? item.url : "#";
    const placeholder = isPlaceholderUrl(rawUrl);

    // 1줄: 번호 + 플랫폼 배지 + 히어로/고정 + 확인 날짜 + 마감 칩 + 링크 복사 버튼
    const top = document.createElement("div");
    top.className = "item-card__top";

    const badges = document.createElement("div");
    badges.className = "item-card__badges";

    const idBadge = document.createElement("span");
    idBadge.className = "item-id";
    idBadge.textContent = String(item.id || "--");
    badges.appendChild(idBadge);

    if (platformMeta) {
      const platformBadge = document.createElement("span");
      platformBadge.className = `item-badge ${platformMeta.badgeClass}`;
      platformBadge.textContent = platformMeta.label;
      badges.appendChild(platformBadge);
    }

    if (isHeroPick) {
      const heroBadge = document.createElement("span");
      heroBadge.className = "item-badge item-badge--hero";
      heroBadge.textContent = "⭐ 오늘의 1픽";
      badges.appendChild(heroBadge);
    } else if (item.pinned) {
      const pinBadge = document.createElement("span");
      pinBadge.className = "item-badge item-badge--pin";
      pinBadge.textContent = "고정";
      badges.appendChild(pinBadge);
    }

    if (item.checkedAt) {
      const checkedBadge = document.createElement("span");
      checkedBadge.className = "item-badge item-badge--checked";
      checkedBadge.textContent = `${item.checkedAt} 확인`;
      badges.appendChild(checkedBadge);
    }

    const deadlineInfo = getDeadlineBadge(item.deadline);
    if (deadlineInfo) {
      const dlBadge = document.createElement("span");
      dlBadge.className = deadlineInfo.ended
        ? "item-badge item-badge--deadline-ended"
        : "item-badge item-badge--deadline";
      dlBadge.textContent = deadlineInfo.text;
      badges.appendChild(dlBadge);
    }

    if (item.isAffiliate && !platformMeta) {
      const affBadge = document.createElement("span");
      affBadge.className = "item-badge item-badge--affiliate";
      affBadge.textContent = "제휴 링크";
      badges.appendChild(affBadge);
    }

    top.appendChild(badges);

    const topRight = document.createElement("div");
    topRight.className = "item-card__top-right";

    const copyBtn = document.createElement("button");
    copyBtn.type = "button";
    copyBtn.className = "item-copy-btn";
    copyBtn.setAttribute("aria-label", `${item.id}번 딥링크 복사`);
    copyBtn.title = `${item.id}번 링크 복사`;
    copyBtn.appendChild(createCopyIcon());
    copyBtn.addEventListener("click", () => {
      copyItemDeepLink(item.id);
    });
    topRight.appendChild(copyBtn);

    top.appendChild(topRight);

    // 클릭 이동 영역 (2~4줄: 선택 썸네일 + 상품명 + 가격/혜택 칩 + 솔직 체크 한 줄 + 태그/CTA)
    const bodyLink = document.createElement("a");
    bodyLink.className = "item-card__body-link";
    bodyLink.href = !placeholder && isSafeHref(rawUrl) ? rawUrl : rawUrl || "#";

    if (!placeholder) {
      bodyLink.target = "_blank";
      bodyLink.rel = item.isAffiliate || platformMeta ? "noopener noreferrer sponsored" : "noopener noreferrer";
    } else {
      bodyLink.addEventListener("click", (event) => {
        event.preventDefault();
        const targetName = platformMeta ? `${platformMeta.label} 제휴` : "제휴";
        showToast(`샘플 항목입니다. items.json에 실제 ${targetName} 링크를 넣어주세요.`);
      });
    }

    const mainRow = document.createElement("div");
    mainRow.className = "item-card__main-row";

    if (item.image && typeof item.image === "string") {
      const thumbWrap = document.createElement("div");
      thumbWrap.className = "item-card__thumb";
      const thumbImg = document.createElement("img");
      thumbImg.src = item.image;
      thumbImg.alt = item.title || "상품 이미지";
      thumbImg.loading = "lazy";
      thumbImg.addEventListener("error", () => {
        thumbWrap.hidden = true;
      }, { once: true });
      thumbWrap.appendChild(thumbImg);
      mainRow.appendChild(thumbWrap);
    }

    const contentCol = document.createElement("div");
    contentCol.className = "item-card__content";

    // 2줄: 상품명 (최대 2줄)
    const title = document.createElement("h2");
    title.className = "item-card__title";
    title.textContent = item.title || "";
    contentCol.appendChild(title);

    // 3줄-A: 혜택/가격 칩 1줄
    const hasDealRow = Boolean(item.benefitBadge || item.priceInfo || item.badge);
    if (hasDealRow) {
      const dealRow = document.createElement("div");
      dealRow.className = "item-card__deal-row";

      if (item.benefitBadge) {
        const benefitEl = document.createElement("span");
        benefitEl.className = "item-benefit-chip";
        benefitEl.textContent = item.benefitBadge;
        dealRow.appendChild(benefitEl);
      } else if (item.badge) {
        const badgeEl = document.createElement("span");
        badgeEl.className = "item-benefit-chip";
        badgeEl.textContent = item.badge;
        dealRow.appendChild(badgeEl);
      }

      if (item.priceInfo) {
        const priceEl = document.createElement("span");
        priceEl.className = "item-price-text";
        priceEl.textContent = item.priceInfo;
        dealRow.appendChild(priceEl);

        const noteEl = document.createElement("span");
        noteEl.className = "item-price-note";
        noteEl.textContent = "변동 가능";
        dealRow.appendChild(noteEl);
      }

      contentCol.appendChild(dealRow);
    }

    // 3줄-B: 솔직 체크 한 줄 (checkNote 우선, 없으면 summary)
    const checkText = (item.checkNote || item.summary || "").trim();
    if (checkText) {
      const checkEl = document.createElement("p");
      checkEl.className = "item-card__check";
      checkEl.textContent = checkText;
      contentCol.appendChild(checkEl);
    }

    mainRow.appendChild(contentCol);

    // 4줄: 태그 + 메인 CTA
    const bottom = document.createElement("div");
    bottom.className = "item-card__bottom";

    const tagsWrap = document.createElement("div");
    tagsWrap.className = "item-card__tags";
    if (Array.isArray(item.tags)) {
      item.tags.forEach((tag) => {
        const tagEl = document.createElement("span");
        tagEl.className = "item-tag";
        tagEl.textContent = `#${tag}`;
        tagsWrap.appendChild(tagEl);
      });
    }

    const cta = document.createElement("span");
    cta.className = "item-card__cta";
    cta.textContent = item.ctaLabel || (platformMeta ? platformMeta.cta : "상품 확인");
    cta.appendChild(createArrowIcon());

    bottom.appendChild(tagsWrap);
    bottom.appendChild(cta);

    bodyLink.appendChild(mainRow);
    bodyLink.appendChild(bottom);

    card.appendChild(top);
    card.appendChild(bodyLink);

    return card;
  }

  function getVisibleItems() {
    if (!state.data || !Array.isArray(state.data.items)) return [];
    return state.data.items.filter((item) => item && !item.hidden);
  }

  function createSectionHeading(label, subText, isAllSection = false) {
    const heading = document.createElement("div");
    heading.className = isAllSection ? "section-heading section-heading--all" : "section-heading";

    const titleSpan = document.createElement("span");
    titleSpan.textContent = label;
    heading.appendChild(titleSpan);

    if (subText) {
      const subSpan = document.createElement("span");
      subSpan.className = "section-heading__sub";
      subSpan.textContent = subText;
      heading.appendChild(subSpan);
    }

    return heading;
  }

  function renderItems() {
    if (!state.data) return;
    const allItems = getVisibleItems();
    const sorted = sortItems(allItems);
    const filtered = filterItems(sorted);

    dom.itemsList.textContent = "";
    dom.errorState.hidden = true;

    const isFiltered = Boolean(state.query.trim()) || state.activeTag !== "전체";
    dom.resultCount.textContent = isFiltered
      ? `검색 결과 ${filtered.length}개 / 전체 ${allItems.length}개`
      : `전체 ${allItems.length}개 링크`;

    dom.searchClearBtn.hidden = !state.query.length;

    if (filtered.length === 0) {
      dom.emptyState.hidden = false;
      return;
    }

    dom.emptyState.hidden = true;
    const frag = document.createDocumentFragment();

    const pinnedEntries = !isFiltered ? filtered.filter(({ item }) => Boolean(item.pinned)) : [];
    const normalEntries = !isFiltered ? filtered.filter(({ item }) => !item.pinned) : filtered;

    if (pinnedEntries.length > 0) {
      frag.appendChild(createSectionHeading("🔥 지금 많이 찾는 픽", `${pinnedEntries.length}개 고정`));
      pinnedEntries.forEach(({ item, exactIdMatch }, idx) => {
        frag.appendChild(createItemCard(item, exactIdMatch, idx === 0));
      });

      if (normalEntries.length > 0) {
        frag.appendChild(createSectionHeading("전체 상품", `${normalEntries.length}개`, true));
      }
    }

    normalEntries.forEach(({ item, exactIdMatch }) => {
      frag.appendChild(createItemCard(item, exactIdMatch, false));
    });

    dom.itemsList.appendChild(frag);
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
        // 잘못된 인코딩 문자열은 원본 유지
      }
      if (availableTags.includes(decodedTag)) {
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
    renderItems();
    dom.searchInput.focus();
  }

  function bindEvents() {
    dom.searchInput.addEventListener("input", (event) => {
      state.query = event.target.value;
      renderItems();
    });

    dom.searchClearBtn.addEventListener("click", () => {
      state.query = "";
      dom.searchInput.value = "";
      renderItems();
      dom.searchInput.focus();
    });

    dom.resetFiltersBtn.addEventListener("click", resetAllFilters);

    dom.sortToggleBtn.addEventListener("click", () => {
      state.sortMode = state.sortMode === "latest" ? "id" : "latest";
      dom.sortToggleLabel.textContent = state.sortMode === "latest" ? "최신순" : "번호순";
      renderItems();
    });

    dom.retryLoadBtn.addEventListener("click", () => {
      loadData();
    });

    window.addEventListener("hashchange", () => {
      if (!state.data) return;
      const tags = getAvailableTags(getVisibleItems());
      applyDeepLinksFromUrl(tags);
      updateTagChipStates(true);
      renderItems();
    });

    window.addEventListener("resize", syncBannerHeight);
  }

  async function loadData() {
    dom.errorState.hidden = true;
    dom.emptyState.hidden = true;
    dom.resultCount.textContent = "불러오는 중...";

    try {
      const response = await fetch(DATA_URL, { cache: "no-store" });
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`);
      }
      const data = await response.json();
      if (!data || !Array.isArray(data.items)) {
        throw new Error("items.json 형식이 올바르지 않습니다.");
      }

      state.data = data;
      const visibleItems = getVisibleItems();
      renderSiteMeta(data.site || {});
      renderAffiliateBanner(data.site || {}, visibleItems);
      renderUpdateBar(data.site || {}, visibleItems);
      renderCoreAssets(data.coreAssets || []);

      const tags = getAvailableTags(visibleItems);
      applyDeepLinksFromUrl(tags);
      renderTagChips(tags, visibleItems);
      updateTagChipStates(true);
      renderItems();
    } catch (error) {
      dom.itemsList.textContent = "";
      dom.resultCount.textContent = "불러오기 실패";
      dom.errorState.hidden = false;
      dom.errorStateDesc.textContent =
        window.location.protocol === "file:"
          ? "로컬 파일 직접 열기에서는 브라우저 보안 정책으로 JSON 로드가 제한될 수 있습니다. 로컬 서버 또는 GitHub Pages에서 열어 주세요."
          : `데이터를 불러오지 못했습니다 (${error.message}). 잠시 후 다시 시도해 주세요.`;
    }
  }

  syncBannerHeight();
  bindEvents();
  loadData();
})();
