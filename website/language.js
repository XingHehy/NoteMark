const site = document.querySelector("#site");
const versions = {
  zh: site.innerHTML,
  en: document.querySelector("#english").innerHTML,
};
const titles = {
  zh: "NoteMark · 为 Apple 备忘录而生",
  en: "NoteMark · Made for Apple Notes",
};
let current = "zh";
const systemTheme = window.matchMedia("(prefers-color-scheme: dark)");
let themePreference;

try { themePreference = localStorage.getItem("notemark-theme"); } catch {}

function applyTheme() {
  const dark = themePreference ? themePreference === "dark" : systemTheme.matches;
  document.documentElement.dataset.theme = dark ? "dark" : "light";
  site.querySelector("[data-theme-toggle]").setAttribute("aria-pressed", String(dark));
}

systemTheme.addEventListener("change", applyTheme);
applyTheme();

function setLanguage(language) {
  if (!Object.hasOwn(versions, language) || language === current) return;

  const anchor = [...site.querySelectorAll("main section")].reverse()
    .find(section => section.getBoundingClientRect().top <= 70);
  const offset = anchor?.getBoundingClientRect().top;
  const restoreFocus = document.activeElement?.matches("[data-language]");

  const galleryPosition = site.querySelector(".gallery").scrollLeft;
  site.classList.remove("entering");
  site.innerHTML = versions[language];
  site.querySelector(".gallery").scrollLeft = galleryPosition;
  applyTheme();
  current = language;
  document.documentElement.lang = language === "en" ? "en" : "zh-Hans";
  document.title = titles[language];
  document.querySelector('meta[name="description"]').content = site.querySelector(".hero p").textContent;
  if (anchor?.id) {
    const next = document.getElementById(anchor.id);
    window.scrollBy(0, next.getBoundingClientRect().top - offset);
  }
  if (restoreFocus) site.querySelector("[data-language]").focus({ preventScroll: true });
}

site.addEventListener("click", event => {
  if (event.target.closest("[data-theme-toggle]")) {
    themePreference = document.documentElement.dataset.theme === "dark" ? "light" : "dark";
    applyTheme();
    try { localStorage.setItem("notemark-theme", themePreference); } catch {}
    return;
  }
  const button = event.target.closest("[data-language]");
  if (!button) return;
  setLanguage(button.dataset.language);
  try { localStorage.setItem("notemark-language", current); } catch {}
});

try { setLanguage(localStorage.getItem("notemark-language")); } catch {}

if (!window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
  site.classList.add("entering");
  site.querySelector(".showcase").addEventListener("animationend", () => {
    site.classList.remove("entering");
  }, { once: true });
}

site.addEventListener("wheel", event => {
  const gallery = event.target.closest(".gallery");
  if (!gallery || !event.cancelable || event.ctrlKey || event.shiftKey ||
      Math.abs(event.deltaX) >= Math.abs(event.deltaY)) return;

  const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? gallery.clientWidth : 1;
  const limit = gallery.scrollWidth - gallery.clientWidth;
  const position = gallery.scrollLeft;
  if (limit <= 1 || (event.deltaY > 0 ? position >= limit - 1 : position <= 1)) return;

  event.preventDefault();
  gallery.scrollLeft += event.deltaY * unit;
}, { passive: false });

const latestReleaseApi = "https://api.github.com/repos/XingHehy/NoteMark/releases/latest";
const releaseDownloads = "https://github.com/XingHehy/NoteMark/releases/download";
let resolvingDownload = false;

site.addEventListener("click", async event => {
  const link = event.target.closest("[data-download]");
  if (!link || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  if (resolvingDownload) return;

  resolvingDownload = true;
  let url = link.href;
  try {
    const response = await fetch(latestReleaseApi, { signal: AbortSignal.timeout(2500) });
    if (response.ok) {
      const release = await response.json();
      const tag = release.tag_name;
      if (/^v\d+\.\d+\.\d+$/.test(tag)) {
        const expected = `${releaseDownloads}/${tag}/NoteMark-${tag}-macOS.zip`;
        if (release.assets?.some(asset => asset.browser_download_url === expected)) url = expected;
      }
    }
  } catch {
    // The link already points to the default ZIP.
  } finally {
    resolvingDownload = false;
  }
  window.location.assign(url);
});
