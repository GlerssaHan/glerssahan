const $ = id => document.getElementById(id);
const REL = /기계|기구|설계|CAD|캐드|설비|제품|SolidWorks|CATIA|3D|엔지니어|금형|도면/i;
const KIND_ORDER = { "공기업": 0, "대기업": 1, "중견기업": 2, "중소기업": 3, "미확인": 4 };
const status = JSON.parse(localStorage.getItem("jobStatus") || "{}"); // id -> fav|applied|hide
const open = new Set(); // 상세를 펼친 공고 id
let favOnly = localStorage.getItem("favOnly") === "1";

const today = new Date(); today.setHours(0, 0, 0, 0);

function parseDeadline(s) {
  const m = /(\d{1,2})[\/.](\d{1,2})/.exec(s || "");
  if (!m) return null;
  let d = new Date(today.getFullYear(), +m[1] - 1, +m[2]);
  if (d < new Date(today.getTime() - 31 * 864e5)) d = new Date(today.getFullYear() + 1, +m[1] - 1, +m[2]);
  return d;
}
const payNum = s => +(String(s).replace(/[^\d]/g, "")) || 0;
const arr = v => Array.isArray(v) ? v : (v ? [v] : []);

for (let i = JOBS.length - 1; i >= 0; i--) if (/해외|미국|아시아|중동|유럽|일본|중국/.test(JOBS[i].location || "") || /전기|전력|(^|[^A-Za-z])SW([^A-Za-z]|$)|S\/W|소프트웨어|펌웨어|프로그래머|백엔드|프론트/i.test(JOBS[i].title || "")) JOBS.splice(i, 1); // 해외·전기·SW 관련 공고 제외
JOBS.forEach(j => {
  j.duty = arr(j.duty); j.req = arr(j.req); j.pref = arr(j.pref); j.cond = arr(j.cond);
  j._dl = parseDeadline(j.deadline);
  j._dd = j._dl ? Math.round((j._dl - today) / 864e5) : null;
  j._pay = payNum(j.pay);
  const _t = (j.location || "").split(" ");
  j._sido = (_t[0] || "").replace(/전체$/, "");
  j._city = (_t[1] && _t[1] !== "외") ? j._sido + " " + _t[1] : j._sido;
  j._intern = /인턴/.test(j.career + j.title);
  j._career = j._intern ? "인턴" : (/무관/.test(j.career) && !/신입/.test(j.career)) ? "경력무관" : "신입";
  j._sites = (j.alts || [{ site: j.site }]).map(a => a.site);
  j.kind = j.kind || "미확인";
  j._full = [j.title, j.company, j.tags, ...j.duty, ...j.req, ...j.pref].join(" ");
  j._rel = REL.test(j.title + " " + j.tags);
  j._hasDetail = j.duty.length + j.req.length + j.pref.length > 0;
});

// ---------- 복수 선택 필터 정의 ----------
const uniq = f => [...new Set(JOBS.map(f).filter(Boolean))];
const KEYWORDS = {
  "기계설계": /기계\s*설계/, "기구설계": /기구\s*설계/, "CAD/CATIA": /CAD|캐드|CATIA|카티아|SolidWorks|솔리드웍스|Inventor|NX/i,
  "설비/장비": /설비|장비|자동화/, "제품/금형": /제품\s*설계|금형|사출/, "3D": /3D|3\s*차원/i,
  "자격증 우대": /자격증|기사|산업기사/, "조선·자동차": /조선|선박|자동차|차량/,
};
function regionOpts() {
  const cnt = {}; JOBS.forEach(j => { cnt[j._sido] = (cnt[j._sido] || 0) + 1; });
  const top = ["부산", "경남"];
  const sidos = Object.keys(cnt).filter(Boolean).sort((a, b) => (top.includes(b) - top.includes(a)) || cnt[b] - cnt[a]);
  return sidos.filter(s => !/해외|미국|아시아|중동|유럽|일본|중국/.test(s)).map(s => s + " 전체");
}
const FILTERS = [
  { key: "kind", label: "기업 종류", opts: ["대기업", "중견기업", "중소기업", "공기업", "미확인"], test: (j, s) => s.has(j.kind) },
  { key: "career", label: "경력", opts: ["신입", "인턴", "경력무관"], test: (j, s) => s.has(j._career) },
  { key: "site", label: "사이트", opts: ["사람인", "잡코리아", "인크루트", "잡알리오"], test: (j, s) => j._sites.some(x => s.has(x)) },
  { key: "city", label: "지역", opts: regionOpts(), test: (j, s) => s.has(j._sido + " 전체") },
  { key: "edu", label: "학력", opts: uniq(j => j.edu), test: (j, s) => s.has(j.edu) },
  { key: "kw", label: "직무 키워드", opts: Object.keys(KEYWORDS), test: (j, s) => [...s].some(k => KEYWORDS[k].test(j._full)) },
  { key: "status", label: "상태", opts: ["미분류", "관심", "지원함", "제외됨"], test: (j, s) => s.has(statusLabel(j.id)) },
];
const statusLabel = id => ({ fav: "관심", applied: "지원함", hide: "제외됨" }[status[id]] || "미분류");
const optValue = (f, j) => ({ kind: j.kind, career: j._career, city: j._city, edu: j.edu, status: statusLabel(j.id) }[f.key]);

const saved = JSON.parse(localStorage.getItem("filters") || "{}");
const sel = {};
FILTERS.forEach(f => sel[f.key] = new Set((saved[f.key] || []).filter(v => f.opts.includes(v))));
if (!("city" in saved)) ["부산 전체", "경남 전체"].forEach(v => { if (FILTERS.find(f => f.key === "city").opts.includes(v)) sel.city.add(v); });
const saveSel = () => localStorage.setItem("filters", JSON.stringify(Object.fromEntries(FILTERS.map(f => [f.key, [...sel[f.key]]]))));

const esc = s => String(s ?? "").replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

function countFor(f, v) {
  if (f.key === "city") return JOBS.filter(j => v.endsWith(" 전체") ? (j._sido + " 전체") === v : j._city === v).length;
  if (f.key === "kw") return JOBS.filter(j => KEYWORDS[v].test(j._full)).length;
  if (f.key === "site") return JOBS.filter(j => j._sites.includes(v)).length;
  return JOBS.filter(j => optValue(f, j) === v).length;
}

function buildFilters() {
  const box = $("filters");
  box.innerHTML = "";
  FILTERS.forEach(f => {
    const d = document.createElement("details");
    d.className = "dd";
    const s = document.createElement("summary");
    d.appendChild(s);
    const panel = document.createElement("div");
    panel.className = "panel" + (f.key === "city" ? " grid" : "");
    f.opts.forEach(v => {
      const lab = document.createElement("label");
      const cb = document.createElement("input");
      cb.type = "checkbox"; cb.checked = sel[f.key].has(v);
      cb.onchange = () => { cb.checked ? sel[f.key].add(v) : sel[f.key].delete(v); saveSel(); updateSummary(f, s); render(); };
      lab.append(cb, ` ${f.key === "city" ? v.replace(/ 전체$/, "") : v} `);
      const n = document.createElement("span"); n.className = "n"; n.textContent = f.key === "status" ? "" : countFor(f, v);
      lab.appendChild(n);
      panel.appendChild(lab);
    });
    d.appendChild(panel);
    updateSummary(f, s);
    box.appendChild(d);
  });
}
function updateSummary(f, s) {
  const n = sel[f.key].size;
  s.textContent = n ? `${f.label} (${n})` : f.label;
  s.parentElement.classList.toggle("active", n > 0);
}
document.addEventListener("click", e => {
  document.querySelectorAll("details.dd[open]").forEach(d => { if (!d.contains(e.target)) d.open = false; });
});
$("filters").addEventListener("toggle", e => {
  if (e.target.open) document.querySelectorAll("details.dd[open]").forEach(d => { if (d !== e.target) d.open = false; });
}, true);
$("favOnly").onclick = () => { favOnly = !favOnly; localStorage.setItem("favOnly", favOnly ? "1" : "0"); render(); };
$("reset").onclick = () => { FILTERS.forEach(f => sel[f.key].clear()); $("q").value = ""; favOnly = false; localStorage.setItem("favOnly", "0"); saveSel(); buildFilters(); render(); };

$("meta").textContent = `출처: 사람인·잡코리아·인크루트·잡알리오 · 수집 ${UPDATED} · 총 ${JOBS.length}건 (전국, 신입/인턴)`;

const cleanName = n => String(n).replace(/\(주\)|㈜|주식회사/g, "").trim();
function setStatus(id, v) {
  if (status[id] === v) delete status[id]; else status[id] = v;
  localStorage.setItem("jobStatus", JSON.stringify(status));
  render();
}
const PAGE_SIZE = 20; let page = 1, lastSig = "";
function goPage(n) { page = n; render(); window.scrollTo({ top: 0, behavior: "smooth" }); }
function renderPager(pages) {
  const el = $("pager");
  if (pages <= 1) { el.innerHTML = ""; return; }
  const from = Math.max(1, Math.min(page - 2, pages - 4)), to = Math.min(pages, from + 4);
  const b = (label, n, dis, on) => `<button class="${on ? "on" : ""}" ${dis ? "disabled" : ""} onclick="goPage(${n})">${label}</button>`;
  let h = b("«", 1, page === 1) + b("‹ 이전", page - 1, page === 1);
  for (let i = from; i <= to; i++) h += b(i, i, false, i === page);
  h += b("다음 ›", page + 1, page === pages) + b("»", pages, page === pages);
  el.innerHTML = h;
}
function toggleOpen(id) { open.has(id) ? open.delete(id) : open.add(id); render(); }

const block = (title, items, cls) => `<div class="dcol ${cls}"><h4>${title}</h4>${items.length ? `<ul>${items.map(x => `<li>${esc(x)}</li>`).join("")}</ul>` : `<p class="none">기재 없음</p>`}</div>`;

function detailHtml(j) {
  if (!j._hasDetail) return `<div class="detail nodet">직무·자격 상세는 아래 <b>공고 원문</b> 링크에서 확인하세요.</div>`;
  const isOpen = open.has(j.id);
  const place = j.cond.filter(x => /근무지|근무일|근무시간|근무요일|급여/.test(x));
  return `<div class="detail ${isOpen ? "open" : ""}">
    <div class="dgrid">
      ${block("주요업무", j.duty, "duty")}${block("자격요건", j.req, "req")}${block("우대사항", j.pref, "pref")}
    </div>
    ${isOpen && place.length ? `<div class="cond"><b>근무조건</b> ${place.map(esc).join(" · ")}</div>` : ""}
    <button class="more" onclick="toggleOpen('${j.id}')">${isOpen ? "접기 ▲" : "전체 보기 ▼"}</button>
  </div>`;
}

function render() {
  const q = $("q").value.trim().toLowerCase(), rel = $("rel").checked;
  const active = FILTERS.filter(f => sel[f.key].size);
  const showHidden = sel.status.has("제외됨");
  let list = JOBS.filter(j => {
    if (j._dd !== null && j._dd < 0) return false;
    if (rel && !j._rel) return false;
    if (q && !j._full.toLowerCase().includes(q)) return false;
    if (favOnly && status[j.id] !== "fav") return false;
    if (status[j.id] === "hide" && !showHidden) return false;
    return active.every(f => f.test(j, sel[f.key]));
  });
  const sort = $("sort").value;
  list.sort((a, b) =>
    sort === "pay" ? b._pay - a._pay :
    sort === "company" ? a.company.localeCompare(b.company, "ko") :
    sort === "kind" ? (KIND_ORDER[a.kind] - KIND_ORDER[b.kind]) || ((a._dd ?? 9999) - (b._dd ?? 9999)) :
    (a._dd ?? 9999) - (b._dd ?? 9999));

  const favCount = JOBS.filter(j => status[j.id] === "fav" && !(j._dd !== null && j._dd < 0)).length;
  $("favOnly").textContent = `★ 관심 공고만 (${favCount})`;
  $("favOnly").classList.toggle("on", favOnly);
  const sig = JSON.stringify([FILTERS.map(f => [...sel[f.key]]), q, sort, rel, favOnly]);
  if (sig !== lastSig) { page = 1; lastSig = sig; }
  const pages = Math.max(1, Math.ceil(list.length / PAGE_SIZE));
  if (page > pages) page = pages;
  const startIdx = (page - 1) * PAGE_SIZE;
  const view = list.slice(startIdx, startIdx + PAGE_SIZE);
  $("count").textContent = list.length ? `총 ${list.length}건 중 ${startIdx + 1}–${startIdx + view.length}번 (${page}/${pages} 페이지)${favOnly ? " · 관심 공고만" : ""}` : "0건";
  $("list").innerHTML = view.length ? view.map(j => {
    const s = status[j.id] || "";
    const soon = j._dd !== null && j._dd <= 3;
    const dd = j._dd === null ? esc(j.deadline || "상시·채용시") : j._dd === 0 ? "D-Day" : `D-${j._dd}`;
    const alts = j.alts || [{ site: j.site, url: j.url }];
    const siteBtns = alts.map(a => `<a class="go" href="${esc(a.url)}" target="_blank" rel="noopener">${esc(a.site)} 공고 원문 ↗</a>`).join("");
    const corpUrl = "https://www.saramin.co.kr/zf_user/search/recruit?searchword=" + encodeURIComponent(cleanName(j.company));
    return `<div class="card ${s} ${soon ? "soon" : ""}">
      <div>
        <div class="company"><span class="kind k-${esc(j.kind)}">${esc(j.kind)}</span> ${esc(j.company)}${j.group ? ` <span class="grp">${esc(j.group)}</span>` : ""}</div>
        <a class="title" href="${esc(alts[0].url)}" target="_blank" rel="noopener">${esc(j.title)}</a>
        <div class="info">
          <span class="tag">${esc(j.location)}</span>
          <span class="tag ${j._career !== "경력무관" ? "new" : ""}">${esc(j._career === "경력무관" ? j.career : j._career)}</span>
          ${j.edu ? `<span class="tag">${esc(j.edu)}</span>` : ""}
          ${j.type ? `<span class="tag">${esc(j.type)}</span>` : ""}
          ${j.pay ? `<span class="tag pay">${esc(j.pay)}</span>` : ""}
        </div>
      </div>
      <div class="skills">${esc(j.tags)}</div>
      <div class="links">${siteBtns}<a class="go corp" href="${esc(corpUrl)}" target="_blank" rel="noopener">이 회사 다른 공고 ↗</a></div>
      <div class="side">
        <div><div class="dday ${soon ? "soon" : ""}">${dd}</div><div class="date">${esc(j.deadline)}</div></div>
        <div class="btns">
          <button class="${s === "fav" ? "on" : ""}" onclick="setStatus('${j.id}','fav')">★ 관심</button>
          <button class="${s === "applied" ? "on" : ""}" onclick="setStatus('${j.id}','applied')">지원함</button>
          <button class="${s === "hide" ? "on" : ""}" onclick="setStatus('${j.id}','hide')">제외</button>
        </div>
      </div>
      ${detailHtml(j)}
    </div>`;
  }).join("") : `<div class="empty">조건에 맞는 공고가 없습니다.</div>`;
  renderPager(pages);
}

["q", "sort", "rel"].forEach(id => $(id).addEventListener("input", render));
buildFilters();
render();
