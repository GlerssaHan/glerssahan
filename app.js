const $ = id => document.getElementById(id);
const REL = /기계|기구|설계|CAD|캐드|설비|제품|SolidWorks|CATIA|3D|엔지니어|금형|도면/i;
const KIND_ORDER = { "공기업": 0, "대기업": 1, "중견기업": 2, "중소기업": 3, "미확인": 4 };
const status = JSON.parse(localStorage.getItem("jobStatus") || "{}"); // id -> fav|applied|hide

const today = new Date(); today.setHours(0, 0, 0, 0);

// "~ 01/08(금)", "~12.31 (목)" -> Date
function parseDeadline(s) {
  const m = /(\d{1,2})[\/.](\d{1,2})/.exec(s || "");
  if (!m) return null;
  let d = new Date(today.getFullYear(), +m[1] - 1, +m[2]);
  if (d < new Date(today.getTime() - 31 * 864e5)) d = new Date(today.getFullYear() + 1, +m[1] - 1, +m[2]);
  return d;
}
const payNum = s => +(String(s).replace(/[^\d]/g, "")) || 0;

JOBS.forEach(j => {
  j._dl = parseDeadline(j.deadline);
  j._dd = j._dl ? Math.round((j._dl - today) / 864e5) : null;
  j._pay = payNum(j.pay);
  j._rel = REL.test(j.title + " " + j.tags);
  j._city = (j.location || "").split(" ").slice(0, 2).join(" ");
  j._intern = /인턴/.test(j.career + j.title);
  j._sites = (j.alts || [{ site: j.site, url: j.url }]).map(a => a.site);
  j.kind = j.kind || "미확인";
});

[...new Set(JOBS.map(j => j._city))].sort().forEach(c => {
  const o = document.createElement("option"); o.value = c; o.textContent = c; $("region").appendChild(o);
});
["부산", "경남"].forEach(c => {
  const o = document.createElement("option"); o.value = "^" + c; o.textContent = c + " 전체"; $("region").insertBefore(o, $("region").options[1]);
});

$("meta").textContent = `출처: 사람인·잡코리아·인크루트 · 수집 ${UPDATED} · 총 ${JOBS.length}건 (부산·경남, 신입/인턴)`;

const esc = s => String(s ?? "").replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const cleanName = n => String(n).replace(/\(주\)|㈜|주식회사/g, "").trim();

function setStatus(id, v) {
  if (status[id] === v) delete status[id]; else status[id] = v;
  localStorage.setItem("jobStatus", JSON.stringify(status));
  render();
}

function render() {
  const q = $("q").value.trim().toLowerCase();
  const rg = $("region").value, cr = $("career").value, st = $("status").value;
  const kd = $("kind").value, site = $("site").value, rel = $("rel").checked;
  let list = JOBS.filter(j => {
    if (j._dd !== null && j._dd < 0) return false;
    if (rel && !j._rel) return false;
    if (q && !(j.title + j.company + j.tags).toLowerCase().includes(q)) return false;
    if (rg && (rg[0] === "^" ? !j.location.startsWith(rg.slice(1)) : j._city !== rg)) return false;
    if (kd && j.kind !== kd) return false;
    if (site && !j._sites.includes(site)) return false;
    if (cr === "신입" && j._intern) return false;
    if (cr === "인턴" && !j._intern) return false;
    const s = status[j.id];
    if (st === "none" ? s : st ? s !== st : s === "hide") return false;
    return true;
  });
  const sort = $("sort").value;
  list.sort((a, b) =>
    sort === "pay" ? b._pay - a._pay :
    sort === "company" ? a.company.localeCompare(b.company, "ko") :
    sort === "kind" ? (KIND_ORDER[a.kind] - KIND_ORDER[b.kind]) || ((a._dd ?? 9999) - (b._dd ?? 9999)) :
    (a._dd ?? 9999) - (b._dd ?? 9999));

  $("count").textContent = `${list.length}건 표시`;
  $("list").innerHTML = list.length ? list.map(j => {
    const s = status[j.id] || "";
    const soon = j._dd !== null && j._dd <= 3;
    const dd = j._dd === null ? esc(j.deadline || "상시·채용시") : j._dd === 0 ? "D-Day" : `D-${j._dd}`;
    const alts = j.alts || [{ site: j.site, url: j.url }];
    const siteBtns = alts.map(a => `<a class="go" href="${esc(a.url)}" target="_blank" rel="noopener">${esc(a.site)} 공고 ↗</a>`).join("");
    const corpUrl = "https://www.saramin.co.kr/zf_user/search/recruit?searchword=" + encodeURIComponent(cleanName(j.company));
    return `<div class="card ${s} ${soon ? "soon" : ""}">
      <div>
        <div class="company"><span class="kind k-${esc(j.kind)}">${esc(j.kind)}</span> ${esc(j.company)}${j.group ? ` <span class="grp">${esc(j.group)}</span>` : ""}</div>
        <a class="title" href="${esc(alts[0].url)}" target="_blank" rel="noopener">${esc(j.title)}</a>
        <div class="info">
          <span class="tag">${esc(j.location)}</span>
          <span class="tag ${/신입|인턴/.test(j.career) ? "new" : ""}">${esc(j.career)}</span>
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
    </div>`;
  }).join("") : `<div class="empty">조건에 맞는 공고가 없습니다.</div>`;
}

["q", "region", "career", "status", "sort", "rel", "kind", "site"].forEach(id => $(id).addEventListener("input", render));
render();
