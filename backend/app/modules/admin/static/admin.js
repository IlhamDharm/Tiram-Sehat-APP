(() => {
  "use strict";
  const PAGE = 20;
  const st = { q: "", status: "all", offset: 0, total: 0, qT: null, tT: null, cfm: null };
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

  const genPin = (len = 6) => {
    const a = new Uint32Array(len);
    crypto.getRandomValues(a);
    return Array.from(a, (n) => String(n % 10)).join("");
  };

  const fmtDate = (iso) => {
    if (!iso) return "-";
    const d = new Date(iso);
    return Number.isNaN(d.getTime()) ? "-" : d.toLocaleDateString("id-ID", { day: "2-digit", month: "short", year: "numeric" });
  };

  function onSubmit(formId, btnId, fn, onErr) {
    on(formId, "submit", async (e) => {
      e.preventDefault();
      $(btnId).disabled = true;
      try {
        await fn();
      } catch (ex) {
        if (onErr) onErr(ex);
        else toast(ex.message, false);
      } finally {
        $(btnId).disabled = false;
      }
    });
  }

  async function loadStats() {
    const s = await api("/stats");
    $("stActive").textContent = String(s.managers_active ?? 0);
    $("stInactive").textContent = String(s.managers_inactive ?? 0);
    $("stKumbung").textContent = String(s.kumbungs_active ?? 0);
    $("stFarmer").textContent = String(s.farmers_total ?? 0);
  }

  function actBtn(lbl, cls, fn) {
    const b = el("button", `btn btn-sm ${cls}`, lbl);
    b.type = "button";
    b.addEventListener("click", fn);
    return b;
  }

  function renderRows(items, total) {
    const tb = $("mgrBody");
    tb.replaceChildren();
    st.total = total;
    if (!items.length) {
      const td = el("td", "empty-cell", "Belum ada akun pengelola yang sesuai filter.");
      td.colSpan = 8;
      const tr = el("tr");
      tr.appendChild(td);
      tb.appendChild(tr);
    } else {
      for (const m of items) {
        const tr = el("tr");
        const tdN = el("td");
        tdN.appendChild(el("strong", "", m.name || "-"));
        const tdS = el("td");
        tdS.appendChild(el("span", `badge ${m.is_active ? "badge-active" : "badge-inactive"}`, m.is_active ? "Aktif" : "Nonaktif"));
        const tdA = el("td");
        const w = el("div", "actions-cell");
        w.append(
          actBtn("Detail", "btn-outline", () => openDetail(m.id)),
          actBtn("Edit", "btn-outline", () => openEdit(m)),
          actBtn("Reset PIN", "btn-outline", () => openPin(m)),
          actBtn(m.is_active ? "Nonaktifkan" : "Aktifkan", m.is_active ? "btn-warn" : "btn-outline", () => askToggle(m)),
          actBtn("Hapus", "btn-danger", () => askDelete(m))
        );
        tdA.appendChild(w);
        tr.append(tdN, el("td", "", m.phone || "-"), el("td", "", m.email || "-"), el("td", "", String(m.kumbung_count ?? 0)), el("td", "", String(m.farmer_count ?? 0)), tdS, el("td", "", fmtDate(m.created_at)), tdA);
        tb.appendChild(tr);
      }
    }
    const from = total ? st.offset + 1 : 0;
    const to = Math.min(st.offset + items.length, total);
    $("pageInfo").textContent = `Menampilkan ${from}–${to} dari ${total} pengelola`;
    $("btnPrev").disabled = st.offset <= 0;
    $("btnNext").disabled = st.offset + PAGE >= total;
  }

  async function loadManagers() {
    const qs = new URLSearchParams({ status: st.status, limit: String(PAGE), offset: String(st.offset) });
    if (st.q) qs.set("q", st.q);
    const d = await api(`/managers?${qs}`);
    renderRows(d.items || [], d.total || 0);
  }

  const refresh = () => Promise.all([loadStats(), loadManagers()]);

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
      $("dProf").replaceChildren(
        el("div", "", `Nama: ${d.name || "-"}`),
        el("div", "", `No. WhatsApp: ${d.phone || "-"}`),
        el("div", "", `Email: ${d.email || "-"}`),
        el("div", "", `Status: ${d.is_active ? "Aktif" : "Nonaktif"} • Dibuat: ${fmtDate(d.created_at)}`)
      );
      fillList($("dKumbungs"), d.kumbungs || [], "Belum memiliki kumbung.", (k) => [`${k.code} — ${k.name}${k.address ? ` (${k.address})` : ""}`, k.is_active ? "Aktif" : "Nonaktif"]);
      fillList($("dFarmers"), d.farmers || [], "Belum memiliki petani binaan.", (f) => [`${f.name} (${f.phone || f.farmer_id || "-"})`, f.is_active ? "Aktif" : "Nonaktif"]);
      $("detailDlg").showModal();
    } catch (e) {
      toast(e.message, false);
    }
  }

  function openEdit(m) {
    $("eId").value = m.id;
    $("eName").value = m.name || "";
    $("ePhone").value = m.phone || "";
    $("eEmail").value = m.email || "";
    $("editDlg").showModal();
  }

  function openPin(m) {
    $("rId").value = m.id;
    $("rTarget").textContent = `Pengelola: ${m.name} (${m.phone || "-"})`;
    $("rPin").value = "";
    $("pinDlg").showModal();
  }

  function askToggle(m) {
    const nxt = !m.is_active;
    ask(
      nxt ? "Aktifkan Pengelola" : "Nonaktifkan Pengelola",
      nxt ? `Aktifkan kembali akun ${m.name}? Pengelola akan dapat login kembali.` : `Nonaktifkan akun ${m.name}? Sesi aktif akan dihentikan dan akun tidak tampil di registrasi.`,
      nxt ? "Aktifkan" : "Nonaktifkan",
      nxt ? "btn-primary" : "btn-warn",
      async () => {
        await api(`/managers/${encodeURIComponent(m.id)}/status`, { method: "PATCH", body: JSON.stringify({ is_active: nxt }) });
        toast(nxt ? "Akun pengelola diaktifkan" : "Akun pengelola dinonaktifkan");
        await refresh();
      }
    );
  }

  function askDelete(m) {
    ask(
      "Hapus Permanen Pengelola",
      `Hapus akun ${m.name} secara permanen? Hanya diizinkan bila belum ada data kumbung, petani, scan, atau panen.`,
      "Hapus Permanen",
      "btn-danger",
      async () => {
        await api(`/managers/${encodeURIComponent(m.id)}`, { method: "DELETE" });
        toast("Akun pengelola dihapus");
        if (st.offset > 0 && st.offset >= st.total - 1) st.offset = Math.max(0, st.offset - PAGE);
        await refresh();
      }
    );
  }

  document.querySelectorAll("[data-close]").forEach((b) => b.addEventListener("click", () => $(b.dataset.close).close()));
  on("cfmDlg", "close", () => { st.cfm = null; });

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

  onSubmit("createForm", "cSub", async () => {
    const pin = $("cPin").value.trim();
    const withK = $("cWithK").checked;
    const payload = {
      name: $("cName").value.trim(),
      phone: $("cPhone").value.trim(),
      pin,
      email: $("cEmail").value.trim() || null,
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

  onSubmit("editForm", "eSub", async () => {
    await api(`/managers/${encodeURIComponent($("eId").value)}`, {
      method: "PATCH",
      body: JSON.stringify({ name: $("eName").value.trim(), phone: $("ePhone").value.trim(), email: $("eEmail").value.trim() || null }),
    });
    $("editDlg").close();
    toast("Profil pengelola diperbarui");
    await loadManagers();
  });

  onSubmit("pinForm", "rSub", async () => {
    const pin = $("rPin").value.trim();
    await api(`/managers/${encodeURIComponent($("rId").value)}/reset-pin`, { method: "POST", body: JSON.stringify({ new_pin: pin }) });
    $("pinDlg").close();
    toast("PIN pengelola berhasil direset");
    showCred("PIN Baru Pengelola", [$("rTarget").textContent, `PIN Baru: ${pin}`]);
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
    try {
      await navigator.clipboard.writeText($("credText").textContent);
      toast("Kredensial disalin ke clipboard");
    } catch {
      toast("Gagal menyalin otomatis, silakan salin manual", false);
    }
  });

  on("cfmOk", "click", async () => {
    if (!st.cfm) return;
    $("cfmOk").disabled = true;
    try {
      await st.cfm();
      $("cfmDlg").close();
    } catch (ex) {
      toast(ex.message, false);
    } finally {
      $("cfmOk").disabled = false;
    }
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

  api("/auth/me").then((a) => { setIn(a); return refresh(); }).catch(setOut);
})();
