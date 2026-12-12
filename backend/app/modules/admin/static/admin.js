(() => {
  "use strict";
  const PAGE = 20;
  const st = {
    tab: "mgr",
    q: "", status: "all", offset: 0, total: 0, qT: null,
    fq: "", fStatus: "all", fMgr: "", fSortBy: "name", fSortDir: "asc", fOffset: 0, fTotal: 0, fqT: null,
    mgrOpts: [], tT: null, cfm: null,
  };
  const $ = (id) => document.getElementById(id);
  const el = (t, c, txt) => {
    const n = document.createElement(t);
    if (c) n.className = c;
    if (txt !== undefined) n.textContent = txt;
    return n;
  };
  const on = (id, ev, fn) => $(id).addEventListener(ev, fn);

  function toast(msg, ok = true) {
    const t = $("toast");
    t.textContent = msg;
    t.className = `toast ${ok ? "toast-ok" : "toast-err"}`;
    clearTimeout(st.tT);
    st.tT = setTimeout(() => t.classList.add("hidden"), 3200);
  }

  function resetPwdToggles(root = document) {
    root.querySelectorAll("[data-toggle-pwd]").forEach((b) => {
      const inp = $(b.dataset.togglePwd);
      if (inp) inp.type = "password";
      b.classList.remove("is-shown");
      b.setAttribute("aria-pressed", "false");
      b.setAttribute("aria-label", "Tampilkan sandi");
    });
  }

  function setOut() {
    document.querySelectorAll("dialog[open]").forEach((d) => d.close());
    $("appView").classList.add("hidden");
    $("loginView").classList.remove("hidden");
    $("loginPwd").value = "";
    resetPwdToggles();
  }

  function setIn(a) {
    $("loginView").classList.add("hidden");
    $("appView").classList.remove("hidden");
    $("adminIdText").textContent = `${a.name} (${[a.email, a.phone].filter(Boolean).join(" • ") || "Admin"})`;
  }

  async function api(path, opts = {}) {
    const headers = { "X-Admin-CSRF": "1", ...(opts.body ? { "Content-Type": "application/json" } : {}), ...(opts.headers || {}) };
    const res = await fetch(`/api/v1/admin${path}`, { credentials: "same-origin", ...opts, headers });
    const body = await res.json().catch(() => null);
    if (!res.ok) {
      if (res.status === 401 && path !== "/auth/login" && path !== "/auth/me") setOut();
      throw new Error(body?.error?.message || `Permintaan gagal (${res.status})`);
    }
    return body?.data;
  }

  const genPin = (len = 6) => Array.from(crypto.getRandomValues(new Uint32Array(len)), (n) => String(n % 10)).join("");
  const fmtDate = (iso) => {
    if (!iso) return "-";
    const d = new Date(iso);
    return Number.isNaN(d.getTime()) ? "-" : d.toLocaleDateString("id-ID", { day: "2-digit", month: "short", year: "numeric" });
  };

  function onSubmit(formId, btnId, fn, onErr) {
    on(formId, "submit", async (e) => {
      e.preventDefault();
      $(btnId).disabled = true;
      try { await fn(); } catch (ex) { if (onErr) onErr(ex); else toast(ex.message, false); } finally { $(btnId).disabled = false; }
    });
  }

  function actBtn(lbl, cls, fn) {
    const b = el("button", `btn btn-sm ${cls}`, lbl);
    b.type = "button";
    b.addEventListener("click", fn);
    return b;
  }

  function switchTab(tab) {
    st.tab = tab;
    const isMgr = tab === "mgr";
    $("mgrSection").classList.toggle("hidden", !isMgr);
    $("frmSection").classList.toggle("hidden", isMgr);
    $("tabMgr").classList.toggle("is-active", isMgr);
    $("tabFrm").classList.toggle("is-active", !isMgr);
    $("tabMgr").setAttribute("aria-selected", String(isMgr));
    $("tabFrm").setAttribute("aria-selected", String(!isMgr));
  }

  async function loadStats() {
    const s = await api("/stats");
    $("stActive").textContent = String(s.managers_active ?? 0);
    $("stInactive").textContent = String(s.managers_inactive ?? 0);
    $("stKumbung").textContent = String(s.kumbungs_active ?? 0);
    $("stFarmer").textContent = String(s.farmers_total ?? 0);
  }

  async function loadManagerOptions() {
    const opts = await api("/managers/options");
    st.mgrOpts = Array.isArray(opts) ? opts : [];
    const sel = $("fMgrSel");
    const prev = sel.value;
    sel.replaceChildren(el("option", "", "Semua Pengelola"));
    sel.firstChild.value = "";
    for (const m of st.mgrOpts) {
      const o = el("option", "", `${m.name}${m.is_active ? "" : " (Nonaktif)"}`);
      o.value = m.id;
      sel.appendChild(o);
    }
    if (st.mgrOpts.some((m) => m.id === prev)) sel.value = prev;
    else if (st.fMgr) { st.fMgr = ""; sel.value = ""; }
  }

  function renderMgrChecks(selectedIds = []) {
    const box = $("fmMgrList");
    box.replaceChildren();
    if (!st.mgrOpts.length) return void box.appendChild(el("div", "muted text-xs", "Belum ada pengelola terdaftar."));
    const sel = new Set(selectedIds);
    for (const m of st.mgrOpts) {
      const lbl = el("label", "check-item");
      lbl.dataset.search = `${m.name || ""} ${m.phone || ""}`.toLowerCase();
      const cb = document.createElement("input");
      cb.type = "checkbox";
      cb.value = m.id;
      cb.checked = sel.has(m.id);
      lbl.append(cb, el("span", "", `${m.name}${m.phone ? ` (${m.phone})` : ""}${m.is_active ? "" : " • Nonaktif"}`));
      box.appendChild(lbl);
    }
    const empty = el("div", "muted text-xs hidden", "Pengelola tidak ditemukan.");
    empty.id = "fmMgrEmpty";
    box.appendChild(empty);
  }

  function filterMgrChecks() {
    const q = $("fmMgrSearch").value.trim().toLowerCase();
    let vis = 0;
    $("fmMgrList").querySelectorAll(".check-item").forEach((lbl) => {
      const show = !q || lbl.dataset.search.includes(q);
      lbl.classList.toggle("hidden", !show);
      if (show) vis++;
    });
    const emp = $("fmMgrEmpty");
    if (emp) emp.classList.toggle("hidden", vis > 0);
  }

  function renderPagedTable({ tbodyId, cols, emptyMsg, items, total, offset, infoId, prevId, nextId, noun, mapRow }) {
    const tb = $(tbodyId);
    tb.replaceChildren();
    if (!items.length) {
      const td = el("td", "empty-cell", emptyMsg);
      td.colSpan = cols;
      const tr = el("tr");
      tr.appendChild(td);
      tb.appendChild(tr);
    } else {
      for (const item of items) tb.appendChild(mapRow(item));
    }
    const from = total ? offset + 1 : 0;
    const to = Math.min(offset + items.length, total);
    $(infoId).textContent = `Menampilkan ${from}–${to} dari ${total} ${noun}`;
    $(prevId).disabled = offset <= 0;
    $(nextId).disabled = offset + PAGE >= total;
  }

  function buildActions(item, onDetail, onEdit, type) {
    const td = el("td");
    const w = el("div", "actions-cell");
    w.append(
      actBtn("Detail", "btn-outline", () => onDetail(item.id)),
      actBtn("Edit", "btn-outline", () => onEdit(item)),
      actBtn("Reset PIN", "btn-outline", () => openPin(type, item)),
      actBtn(item.is_active ? "Nonaktifkan" : "Aktifkan", item.is_active ? "btn-warn" : "btn-outline", () => askToggle(type, item)),
      actBtn("Hapus", "btn-danger", () => askDelete(type, item))
    );
    td.appendChild(w);
    return td;
  }

  async function loadManagers() {
    const qs = new URLSearchParams({ status: st.status, limit: String(PAGE), offset: String(st.offset) });
    if (st.q) qs.set("q", st.q);
    const d = await api(`/managers?${qs}`);
    st.total = d.total || 0;
    renderPagedTable({
      tbodyId: "mgrBody", cols: 8, emptyMsg: "Belum ada akun pengelola yang sesuai filter.",
      items: d.items || [], total: st.total, offset: st.offset, infoId: "pageInfo", prevId: "btnPrev", nextId: "btnNext", noun: "pengelola",
      mapRow: (m) => {
        const tr = el("tr");
        const tdN = el("td"); tdN.appendChild(el("strong", "", m.name || "-"));
        const tdS = el("td"); tdS.appendChild(el("span", `badge ${m.is_active ? "badge-active" : "badge-inactive"}`, m.is_active ? "Aktif" : "Nonaktif"));
        tr.append(tdN, el("td", "", m.phone || "-"), el("td", "", m.email || "-"), el("td", "", String(m.kumbung_count ?? 0)), el("td", "", String(m.farmer_count ?? 0)), tdS, el("td", "", fmtDate(m.created_at)), buildActions(m, openDetail, openEdit, "manager"));
        return tr;
      },
    });
  }

  function updateSortUI() {
    document.querySelectorAll("[data-ind]").forEach((sp) => {
      sp.textContent = sp.dataset.ind === st.fSortBy ? (st.fSortDir === "asc" ? " ▲" : " ▼") : "";
    });
  }

  async function loadFarmers() {
    const qs = new URLSearchParams({ status: st.fStatus, sort_by: st.fSortBy, sort_dir: st.fSortDir, limit: String(PAGE), offset: String(st.fOffset) });
    if (st.fq) qs.set("q", st.fq);
    if (st.fMgr) qs.set("manager_id", st.fMgr);
    const d = await api(`/farmers?${qs}`);
    st.fTotal = d.total || 0;
    renderPagedTable({
      tbodyId: "frmBody", cols: 5, emptyMsg: "Belum ada akun petani yang sesuai pencarian/filter.",
      items: d.items || [], total: st.fTotal, offset: st.fOffset, infoId: "fPageInfo", prevId: "fBtnPrev", nextId: "fBtnNext", noun: "petani",
      mapRow: (f) => {
        const tr = el("tr");
        const tdN = el("td"); tdN.appendChild(el("strong", "", f.name || "-"));
        const mgrTxt = Array.isArray(f.manager_names) && f.manager_names.length ? f.manager_names.join(", ") : "-";
        const tdS = el("td"); tdS.appendChild(el("span", `badge ${f.is_active ? "badge-active" : "badge-inactive"}`, f.is_active ? "Aktif" : "Nonaktif"));
        tr.append(tdN, el("td", "", mgrTxt), el("td", "", f.phone || "-"), tdS, buildActions(f, openFarmerDetail, openFarmerForm, "farmer"));
        return tr;
      },
    });
  }

  const refresh = () => Promise.all([loadStats(), loadManagerOptions(), loadManagers(), loadFarmers()]);

  function showCred(title, lines) {
    $("credTitle").textContent = title;
    $("credText").textContent = lines.join("\n");
    $("credDlg").showModal();
  }

  function ask(title, msg, okText, okCls, fn) {
    $("cfmTitle").textContent = title;
    $("cfmMsg").textContent = msg;
    const b = $("cfmOk");
    b.textContent = okText;
    b.className = `btn ${okCls}`;
    st.cfm = fn;
    $("cfmDlg").showModal();
  }

  function fillList(target, rows, emptyMsg, mapRow) {
    target.replaceChildren();
    if (!rows.length) return void target.appendChild(el("li", "", emptyMsg));
    for (const r of rows) {
      const [l, rt] = mapRow(r);
      const li = el("li");
      li.append(el("span", "", l), el("span", "", rt));
      target.appendChild(li);
    }
  }

  async function openDetail(id) {
    try {
      const d = await api(`/managers/${encodeURIComponent(id)}`);
      $("dTitle").textContent = "Detail Pengelola";
      $("dSec1Title").textContent = "Kumbung Dikelola";
      $("dSec2Title").textContent = "Petani Binaan (Read-only)";
      $("dProf").replaceChildren(
        el("div", "", `Nama: ${d.name || "-"}`),
        el("div", "", `No. WhatsApp: ${d.phone || "-"}`),
        el("div", "", `Email: ${d.email || "-"}`),
        el("div", "", `Status: ${d.is_active ? "Aktif" : "Nonaktif"} • Dibuat: ${fmtDate(d.created_at)}`)
      );
      fillList($("dKumbungs"), d.kumbungs || [], "Belum memiliki kumbung.", (k) => [`${k.code} — ${k.name}${k.address ? ` (${k.address})` : ""}`, k.is_active ? "Aktif" : "Nonaktif"]);
      fillList($("dFarmers"), d.farmers || [], "Belum memiliki petani binaan.", (f) => [`${f.name} (${f.phone || f.farmer_id || "-"})`, f.is_active ? "Aktif" : "Nonaktif"]);
      $("detailDlg").showModal();
    } catch (e) { toast(e.message, false); }
  }

  async function openFarmerDetail(id) {
    try {
      const d = await api(`/farmers/${encodeURIComponent(id)}`);
      $("dTitle").textContent = "Detail Petani";
      $("dSec1Title").textContent = "Pengelola Pembina";
      $("dSec2Title").textContent = "Kumbung Terdaftar";
      $("dProf").replaceChildren(
        el("div", "", `Nama Petani: ${d.name || "-"}`),
        el("div", "", `No. HP: ${d.phone || "-"}`),
        el("div", "", `Status: ${d.is_active ? "Aktif" : "Nonaktif"} • Dibuat: ${fmtDate(d.created_at)}`)
      );
      fillList($("dKumbungs"), d.managers || [], "Belum terhubung dengan pengelola.", (m) => [`${m.name}${m.phone ? ` (${m.phone})` : ""}`, m.status === "active" ? "Aktif" : "Nonaktif"]);
      fillList($("dFarmers"), d.kumbungs || [], "Belum terdaftar di kumbung.", (k) => [`${k.code} — ${k.name}${k.address ? ` (${k.address})` : ""}`, k.is_active ? "Aktif" : "Nonaktif"]);
      $("detailDlg").showModal();
    } catch (e) { toast(e.message, false); }
  }

  function openEdit(m) {
    $("eId").value = m.id;
    $("eName").value = m.name || "";
    $("ePhone").value = m.phone || "";
    $("eEmail").value = m.email || "";
    $("editDlg").showModal();
  }

  function openFarmerForm(f = null) {
    const isEdit = Boolean(f);
    $("frmForm").reset();
    $("fmId").value = isEdit ? f.id : "";
    $("fmTitle").textContent = isEdit ? "Edit Akun Petani" : "Tambah Akun Petani";
    $("fmPinLbl").textContent = isEdit ? "PIN Baru (Opsional, 4–8 digit)" : "PIN Awal (4–8 digit angka) *";
    $("fmMgrLbl").textContent = "Pengelola Pembina *";
    $("fmPin").required = !isEdit;
    $("fmPin").placeholder = isEdit ? "Kosongkan jika tidak diubah" : "6 digit angka";
    $("fmMgrSearch").value = "";
    if (isEdit) {
      $("fmName").value = f.name || "";
      $("fmPhone").value = f.phone || "";
      renderMgrChecks((f.managers || []).map((m) => m.id));
    } else {
      $("fmPin").value = genPin();
      renderMgrChecks(st.fMgr ? [st.fMgr] : []);
    }
    $("frmDlg").showModal();
  }

  function openPin(type, item) {
    const isF = type === "farmer";
    $("rType").value = type;
    $("rId").value = item.id;
    $("rTitle").textContent = `Reset PIN ${isF ? "Petani" : "Pengelola"}`;
    $("rTarget").textContent = `${isF ? "Petani" : "Pengelola"}: ${item.name} (${item.phone || item.farmer_id || "-"})`;
    $("rWarn").textContent = `Reset PIN otomatis menghentikan sesi login aktif ${isF ? "Petani" : "Pengelola"} ini.`;
    $("rPin").value = "";
    $("pinDlg").showModal();
  }

  function askToggle(type, item) {
    const isF = type === "farmer";
    const lbl = isF ? "Petani" : "Pengelola";
    const base = isF ? "/farmers" : "/managers";
    const nxt = !item.is_active;
    ask(
      `${nxt ? "Aktifkan" : "Nonaktifkan"} ${lbl}`,
      nxt ? `Aktifkan kembali akun ${lbl.toLowerCase()} ${item.name}?` : `Nonaktifkan akun ${lbl.toLowerCase()} ${item.name}? Sesi aktif akan dihentikan.`,
      nxt ? "Aktifkan" : "Nonaktifkan",
      nxt ? "btn-primary" : "btn-warn",
      async () => {
        await api(`${base}/${encodeURIComponent(item.id)}/status`, { method: "PATCH", body: JSON.stringify({ is_active: nxt }) });
        toast(`Akun ${lbl.toLowerCase()} ${nxt ? "diaktifkan" : "dinonaktifkan"}`);
        await refresh();
      }
    );
  }

  function askDelete(type, item) {
    const isF = type === "farmer";
    const lbl = isF ? "Petani" : "Pengelola";
    const base = isF ? "/farmers" : "/managers";
    const offKey = isF ? "fOffset" : "offset";
    const totKey = isF ? "fTotal" : "total";
    ask(
      `Hapus Permanen ${lbl}`,
      `Hapus akun ${lbl.toLowerCase()} ${item.name} secara permanen? Hanya diizinkan bila belum ada riwayat operasional.`,
      "Hapus Permanen",
      "btn-danger",
      async () => {
        await api(`${base}/${encodeURIComponent(item.id)}`, { method: "DELETE" });
        toast(`Akun ${lbl.toLowerCase()} dihapus`);
        if (st[offKey] > 0 && st[offKey] >= st[totKey] - 1) st[offKey] = Math.max(0, st[offKey] - PAGE);
        await refresh();
      }
    );
  }

  document.querySelectorAll("[data-close]").forEach((b) => b.addEventListener("click", () => $(b.dataset.close).close()));
  on("cfmDlg", "close", () => { st.cfm = null; });
  on("tabMgr", "click", () => switchTab("mgr"));
  on("tabFrm", "click", () => switchTab("frm"));

  onSubmit("loginForm", "loginBtn", async () => {
    $("loginError").classList.add("hidden");
    const d = await api("/auth/login", { method: "POST", body: JSON.stringify({ identifier: $("loginId").value.trim(), password: $("loginPwd").value }) });
    setIn(d.admin);
    await refresh();
    toast("Login administrator berhasil");
  }, (ex) => {
    $("loginError").textContent = ex.message;
    $("loginError").classList.remove("hidden");
  });

  on("btnLogout", "click", async () => {
    try { await api("/auth/logout", { method: "POST" }); } catch {}
    setOut();
    toast("Anda telah keluar");
  });

  on("qInput", "input", () => {
    clearTimeout(st.qT);
    st.qT = setTimeout(() => { st.q = $("qInput").value.trim(); st.offset = 0; loadManagers().catch((e) => toast(e.message, false)); }, 300);
  });
  on("statusSel", "change", () => { st.status = $("statusSel").value; st.offset = 0; loadManagers().catch((e) => toast(e.message, false)); });
  on("btnPrev", "click", () => { st.offset = Math.max(0, st.offset - PAGE); loadManagers().catch((e) => toast(e.message, false)); });
  on("btnNext", "click", () => { st.offset += PAGE; loadManagers().catch((e) => toast(e.message, false)); });

  on("fQInput", "input", () => {
    clearTimeout(st.fqT);
    st.fqT = setTimeout(() => { st.fq = $("fQInput").value.trim(); st.fOffset = 0; loadFarmers().catch((e) => toast(e.message, false)); }, 300);
  });
  on("fMgrSel", "change", () => { st.fMgr = $("fMgrSel").value; st.fOffset = 0; loadFarmers().catch((e) => toast(e.message, false)); });
  on("fStatusSel", "change", () => { st.fStatus = $("fStatusSel").value; st.fOffset = 0; loadFarmers().catch((e) => toast(e.message, false)); });
  on("fBtnPrev", "click", () => { st.fOffset = Math.max(0, st.fOffset - PAGE); loadFarmers().catch((e) => toast(e.message, false)); });
  on("fBtnNext", "click", () => { st.fOffset += PAGE; loadFarmers().catch((e) => toast(e.message, false)); });
  document.querySelectorAll("[data-fsort]").forEach((b) => {
    b.addEventListener("click", () => {
      const col = b.dataset.fsort;
      if (st.fSortBy === col) st.fSortDir = st.fSortDir === "asc" ? "desc" : "asc";
      else { st.fSortBy = col; st.fSortDir = "asc"; }
      st.fOffset = 0;
      updateSortUI();
      loadFarmers().catch((e) => toast(e.message, false));
    });
  });

  on("btnAdd", "click", () => {
    $("createForm").reset();
    $("cKFields").classList.add("hidden");
    $("cKCode").required = false;
    $("cKName").required = false;
    $("cPin").value = genPin();
    $("createDlg").showModal();
  });
  on("cWithK", "change", () => {
    const k = $("cWithK").checked;
    $("cKFields").classList.toggle("hidden", !k);
    $("cKCode").required = k;
    $("cKName").required = k;
  });
  on("btnGenCreatePin", "click", () => { $("cPin").value = genPin(); });
  on("btnGenResetPin", "click", () => { $("rPin").value = genPin(); });
  on("btnGenFmPin", "click", () => { $("fmPin").value = genPin(); });
  on("btnAddFrm", "click", () => openFarmerForm(null));
  on("fmMgrSearch", "input", filterMgrChecks);

  onSubmit("createForm", "cSub", async () => {
    const pin = $("cPin").value.trim();
    const withK = $("cWithK").checked;
    const payload = {
      name: $("cName").value.trim(), phone: $("cPhone").value.trim(), pin, email: $("cEmail").value.trim() || null,
      initial_kumbung: withK ? { code: $("cKCode").value.trim(), name: $("cKName").value.trim(), address: $("cKAddr").value.trim() || null } : null,
    };
    const created = await api("/managers", { method: "POST", body: JSON.stringify(payload) });
    $("createDlg").close();
    toast("Akun pengelola berhasil dibuat");
    await refresh();
    const lines = [`Nama: ${created.name}`, `No. WhatsApp: ${created.phone}`, `PIN Masuk: ${pin}`, "Role Aplikasi: Pengelola"];
    if (withK) lines.push(`Kumbung Awal: ${payload.initial_kumbung.code.toUpperCase()} — ${payload.initial_kumbung.name}`);
    showCred("Akun Pengelola Siap Digunakan", lines);
  });

  onSubmit("frmForm", "fmSub", async () => {
    const id = $("fmId").value;
    const pin = $("fmPin").value.trim();
    const mgrIds = Array.from($("fmMgrList").querySelectorAll('input[type="checkbox"]:checked')).map((c) => c.value);
    if (!mgrIds.length) throw new Error("Pilih minimal 1 pengelola pembina");
    const payload = {
      name: $("fmName").value.trim(),
      phone: $("fmPhone").value.trim(),
      manager_ids: mgrIds,
      ...(id ? { pin: pin || null } : { pin }),
    };
    if (id) {
      await api(`/farmers/${encodeURIComponent(id)}`, { method: "PATCH", body: JSON.stringify(payload) });
      $("frmDlg").close();
      toast("Data petani diperbarui");
      await refresh();
    } else {
      const created = await api("/farmers", { method: "POST", body: JSON.stringify(payload) });
      $("frmDlg").close();
      toast("Akun petani berhasil dibuat");
      await refresh();
      showCred("Akun Petani Siap Digunakan", [
        `Nama: ${created.name}`,
        `No. HP: ${created.phone}`,
        `PIN Masuk: ${pin}`,
        `Pengelola: ${(created.manager_names || []).join(", ") || "-"}`,
        "Role Aplikasi: Petani",
      ]);
    }
  });

  onSubmit("editForm", "eSub", async () => {
    await api(`/managers/${encodeURIComponent($("eId").value)}`, {
      method: "PATCH",
      body: JSON.stringify({ name: $("eName").value.trim(), phone: $("ePhone").value.trim(), email: $("eEmail").value.trim() || null }),
    });
    $("editDlg").close();
    toast("Profil pengelola diperbarui");
    await refresh();
  });

  onSubmit("pinForm", "rSub", async () => {
    const pin = $("rPin").value.trim();
    const isF = $("rType").value === "farmer";
    await api(`${isF ? "/farmers" : "/managers"}/${encodeURIComponent($("rId").value)}/reset-pin`, { method: "POST", body: JSON.stringify({ new_pin: pin }) });
    $("pinDlg").close();
    toast(`PIN ${isF ? "petani" : "pengelola"} berhasil direset`);
    if (isF) await loadFarmers();
    showCred(`PIN Baru ${isF ? "Petani" : "Pengelola"}`, [$("rTarget").textContent, `PIN Baru: ${pin}`]);
  });

  on("btnPwd", "click", () => { $("pwdForm").reset(); resetPwdToggles($("pwdDlg")); $("pwdDlg").showModal(); });
  onSubmit("pwdForm", "pSub", async () => {
    const pNew = $("pNew").value;
    if (pNew !== $("pConf").value) throw new Error("Konfirmasi sandi baru tidak cocok");
    await api("/auth/password", { method: "PATCH", body: JSON.stringify({ current_password: $("pCur").value, new_password: pNew }) });
    $("pwdDlg").close();
    toast("Sandi administrator berhasil diubah");
  });

  on("btnCopy", "click", async () => {
    try { await navigator.clipboard.writeText($("credText").textContent); toast("Kredensial disalin ke clipboard"); }
    catch { toast("Gagal menyalin otomatis, silakan salin manual", false); }
  });

  on("cfmOk", "click", async () => {
    if (!st.cfm) return;
    $("cfmOk").disabled = true;
    try { await st.cfm(); $("cfmDlg").close(); } catch (ex) { toast(ex.message, false); } finally { $("cfmOk").disabled = false; }
  });

  document.querySelectorAll("[data-toggle-pwd]").forEach((b) => {
    b.addEventListener("click", () => {
      const inp = $(b.dataset.togglePwd);
      if (!inp) return;
      const show = inp.type === "password";
      inp.type = show ? "text" : "password";
      b.classList.toggle("is-shown", show);
      b.setAttribute("aria-pressed", String(show));
      b.setAttribute("aria-label", show ? "Sembunyikan sandi" : "Tampilkan sandi");
    });
  });

  updateSortUI();
  api("/auth/me").then((a) => { setIn(a); return refresh(); }).catch(setOut);
})();
