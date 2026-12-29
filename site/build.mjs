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
const downloadText = appStore
  ? `[到 App Store 下載](${appStore})`
  : testFlight
    ? `[用 TestFlight 安裝試用版](${testFlight})`
    : "還沒公開上架，目前只開放給受邀試用的家人。";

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

const css = read("pages/style.css");
const page = (text, home = true) => {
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
<main>
${home ? '<nav><a href="/">Sprout Day 首頁</a></nav>\n' : ""}${md.render(autolink(text))}</main>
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
write("index.html", page(fill(read("pages/index.md"), "<!--DOWNLOAD-TEXT-->", downloadText), false));
write("404.html", page(read("pages/404.md"), false));
write("invite/index.html", fill(read("pages/invite.html"), "<!--DOWNLOAD-->", download));
write("legal/index.html", page(read("pages/legal.md")));
for (const name of ["privacy-policy", "terms-of-service"]) {
  write(`legal/${name}.html`, page(read(`../docs/legal/${name}.md`)));
}
