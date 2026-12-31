// 重新產生標題字型：從 Google Fonts 取 title-font.txt 裡的字，存成一個小檔。
// 字型是 jf open 粉圓（Huninn，SIL Open Font License 1.1）。改標題用到新字時才需要跑。
import { readFileSync, writeFileSync } from "node:fs";

const at = (path) => new URL(path, import.meta.url);
const text = readFileSync(at("title-font.txt"), "utf8").trim();
const get = async (url) => {
  const res = await fetch(url, { headers: { "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36" } });
  if (!res.ok) throw new Error(`${url} 回應 ${res.status}`);
  return res;
};
const css = await (await get(`https://fonts.googleapis.com/css2?family=Huninn&text=${encodeURIComponent(text)}`)).text();
const url = css.match(/url\((https:\/\/fonts\.gstatic\.com\/[^)]+)\) format\('woff2'\)/)[1];
const font = Buffer.from(await (await get(url)).arrayBuffer());
writeFileSync(at("public/assets/title.woff2"), font);
console.log(`title.woff2：${[...text].length} 字，${font.length} bytes`);
