// ─── Site settings ────────────────────────────────────────────────────────────
// Paste the App Store link here once the app is live (e.g. https://apps.apple.com/app/id1234567890).
// Until then, every "Download" button shows "Coming soon to the App Store".
const APP_STORE_URL = "https://apps.apple.com/app/id6841235289";

// ─── Download buttons ────────────────────────────────────────────────────────
document.querySelectorAll("[data-appstore]").forEach((a) => {
  if (APP_STORE_URL) {
    a.href = APP_STORE_URL;
    a.target = "_blank";
    a.rel = "noopener";
  } else {
    a.removeAttribute("href");
    a.setAttribute("aria-disabled", "true");
    a.style.cursor = "default";
    const small = a.querySelector("small");
    if (small) small.textContent = "Coming soon to the";
  }
});

// ─── Mobile menu ─────────────────────────────────────────────────────────────
const toggle = document.querySelector(".nav-toggle");
const links = document.querySelector(".nav-links");
if (toggle && links) {
  toggle.addEventListener("click", () => {
    const open = links.classList.toggle("open");
    toggle.setAttribute("aria-expanded", String(open));
  });
  links.querySelectorAll("a").forEach((a) => a.addEventListener("click", () => links.classList.remove("open")));
}

// ─── Reveal on scroll ────────────────────────────────────────────────────────
const io = new IntersectionObserver(
  (entries) => entries.forEach((e) => { if (e.isIntersecting) { e.target.classList.add("in"); io.unobserve(e.target); } }),
  { threshold: 0.12 }
);
document.querySelectorAll(".reveal").forEach((el) => io.observe(el));

// ─── Year in footer ──────────────────────────────────────────────────────────
document.querySelectorAll("[data-year]").forEach((el) => (el.textContent = new Date().getFullYear()));
