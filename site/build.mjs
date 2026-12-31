// 產生 sproutday.app 的靜態檔到 site/dist（LS-728）。只輸出這裡列出的頁面，docs/ 其他內部文件不會公開。
// 隱私權政策與使用條款直接讀 docs/legal/（App 內顯示的同一份）。
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import MarkdownIt from "markdown-it";

const site = dirname(fileURLToPath(import.meta.url));
const dist = join(site, "dist");
const read = (path) => readFileSync(join(site, path), "utf8");
const write = (path, text) => {
  mkdirSync(dirname(join(dist, path)), { recursive: true });
  writeFileSync(join(dist, path), text);
};
const escape = (text) =>
  text.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

// 填錯網址寧可建置失敗，也不要讓家人點到別的地方。
const links = JSON.parse(read("app-links.json"));
const checked = (url, prefix) => {
  if (url && !url.startsWith(prefix)) throw new Error(`app-links.json：${url} 必須以 ${prefix} 開頭`);
  return url;
};
const appStore = checked(links.appStoreUrl, "https://apps.apple.com/");
const testFlight = checked(links.testFlightUrl, "https://testflight.apple.com/join/");

const button = (url, label) => `<a class="btn" id="get" href="${escape(url)}">${label}</a>`;
const download = appStore
  ? `<div class="stack" id="ios-text">${button(appStore, "到 App Store 下載")}</div>`
  : testFlight
    ? `<div class="stack" id="ios-text">${button(testFlight, "用 TestFlight 安裝試用版")}
        <p class="quiet">TestFlight 是 Apple 的試用工具。先安裝 TestFlight，再回到這裡按一次，就能安裝 Sprout Day。</p></div>`
    : `<p id="ios-text">Sprout Day 還沒公開上架，目前只開放給受邀試用的家人。請先跟邀請你的家人說一聲，請他幫你加入試用。</p>`;
const fill = (text, slot, value) => {
  if (!text.includes(slot)) throw new Error(`找不到 ${slot}`);
  return text.replace(slot, () => value);
};

// 裸網址與信箱包成 <…> 才會變成連結。只認英數與網址符號，免得把後面的中文也吃進去；
// 前面是 ( 或 [ 的是既有的 Markdown 連結，不動。
const autolink = (text) =>
  text.replace(/(?<![<(\[\w/])(https:\/\/[A-Za-z0-9\-._~:/?#@!$&'+,;=%]+|support@sproutday\.app)/g, "<$1>");
const md = new MarkdownIt({ html: false });
md.renderer.rules.table_open = () => '<div class="table" tabindex="0"><table>\n';
md.renderer.rules.table_close = () => "</table></div>\n";

const brand = read("pages/brand.css");
const css = brand + read("pages/style.css");
const header = `<header class="top">
  <a href="/" class="wmark"><img src="/assets/wordmark.png" width="380" height="181" alt="萌芽日記 Sprout Day 首頁"></a>
</header>
`;
const footer = `<footer>
  <div class="in">
    <a href="/legal/privacy-policy">隱私權政策</a>
    <a href="/legal/terms-of-service">使用條款</a>
    <a href="mailto:support@sproutday.app">support@sproutday.app</a>
    <p>Sprout Day 萌芽日記。網站上的照片和人物都是示意。</p>
  </div>
</footer>`;

// 首頁的下載狀態，和邀請頁一樣只看 app-links.json。
const store = appStore ? button(appStore, "到 App Store 下載") : testFlight ? button(testFlight, "用 TestFlight 安裝試用版") : "";
const heroAction = store ? store.replace(' id="get"', "") : '<a class="btn" href="#grow">看看裡面有什麼</a>';
const getAction = store
  ? `<h2>裝好就能開始記</h2>\n      ${store.replace(' id="get"', "")}`
  : "<h2>正在準備上架</h2>\n      <p>目前先開放給受邀試用的家人，支援 iPhone 和 iPad。</p>";
const foods = ["sweet_potato", "avocado", "orange", "whole_egg", "strawberry", "steamed_bun", "banana", "pumpkin", "broccoli", "papaya", "rice_porridge", "salmon"];
const plate = foods.map((id) => `<img src="/assets/food/${id}.png" width="384" height="384" loading="lazy" alt="">`).join("");

// 標題字只收錄用到的字（見 title-font.mjs）。漏字會混到系統字，所以缺字就讓建置失敗。
const titleChars = new Set(read("title-font.txt"));
const checkTitles = (html) => {
  for (const [, text] of html.matchAll(/<(?:h1|h2)[^>]*>([\s\S]*?)<\/(?:h1|h2)>/g)) {
    const missing = [...text.replace(/<[^>]+>|\s/g, "")].filter((c) => !titleChars.has(c));
    if (missing.length) throw new Error(`標題字型缺「${missing.join("")}」：把字加進 title-font.txt，再跑 npm run title-font`);
  }
  return html;
};

const page = (text) => {
  const title = text.match(/^# (.+)$/m)[1];
  return `<!DOCTYPE html>
<html lang="zh-Hant">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escape(title)}</title>
<link rel="icon" href="/assets/icon.png">
<style>
${css}</style>
</head>
<body>
${header}<main>
${md.render(autolink(text))}</main>
${footer}
</body>
</html>
`;
};

rmSync(dist, { recursive: true, force: true });
cpSync(join(site, "public"), dist, { recursive: true });
// 圖片直接用 App 的那一份，不另存。
const appAsset = (from, to) =>
  cpSync(join(site, "../LittleSprout/Assets.xcassets", from), join(dist, "assets", to));
appAsset("HeroGrandma.imageset/hero-grandma.jpg", "family.jpg");
appAsset("Wordmark.imageset/wordmark@2x.png", "wordmark.png");
appAsset("AppIconPhotoStackPreview.imageset/app-icon-photo-stack-preview.png", "icon.png");
const home = [
  ["/*BRAND*/", brand],
  ["<!--HERO-->", heroAction],
  ["<!--FOOD-->", plate],
  ["<!--GET-->", getAction],
  ["<!--FOOTER-->", footer],
].reduce((html, [slot, value]) => fill(html, slot, value), read("pages/index.html"));
write("index.html", checkTitles(home));
cpSync(join(site, "../design/wordmark-large.png"), join(dist, "assets/wordmark-large.png"));
for (const id of foods) {
  cpSync(join(site, `../design/food-stickers/stickers/${id}.png`), join(dist, `assets/food/${id}.png`));
}
write("404.html", page(read("pages/404.md")));
write("invite/index.html", fill(read("pages/invite.html"), "<!--DOWNLOAD-->", download));
write("legal/index.html", page(read("pages/legal.md")));
for (const name of ["privacy-policy", "terms-of-service"]) {
  write(`legal/${name}.html`, page(read(`../docs/legal/${name}.md`)));
}
