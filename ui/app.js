"use strict";
const $ = (id) => document.getElementById(id);
const esc = (s) =>
  String(s ?? "").replace(
    /[&<>"']/g,
    (x) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        x
      ],
  );
const paths = {
 answers:"M4 4h16v13H9l-5 4z M8 9h8 M8 13h5",
 personal:"M4 13v-2m4 7V6m4 15V3m4 15V6m4 7v-2",
  routes:
    "M4 3h6v5H4zM14 16h6v5h-6zM14 3h6v5h-6zM10 5.5h4M7 8v7c0 3 2 3.5 4 3.5h3",
  leads:
    "M2 20v-1a6 6 0 0 1 6-6h2a6 6 0 0 1 6 6v1M13 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0M16 10l2 2 4-5",

  script: "M4 3h16v13H9l-5 5z M8 8h8M8 12h5",
  sim: "M3 10v4m4-8v12m5-15v18m5-14v10m4-7v4",
  contacts: "M4 5h16v15H4zM8 3v4m8-4v4M8 11h8m-8 4h5",
  history: "M3 12a9 9 0 1 0 2-6L3 8m0-5v5h5m4-1v6l3 2",
  sip: "M5 8a10 10 0 0 1 14 0M2 5a14 14 0 0 1 20 0M8 11a6 6 0 0 1 8 0M12 14v7M8 21h8",
  antenna: "M4 20v-3m5 3v-8m5 8V8m5 12V4",
  mic: "M9 5a3 3 0 0 1 6 0v7a3 3 0 0 1-6 0zM5 11v1a7 7 0 0 0 14 0v-1M12 19v3",
  play: "M7 4v16l13-8z",
  stop: "M5 5h14v14H5z",
  upload: "M4 15v5h16v-5M12 15V3m-5 5 5-5 5 5",
  download: "M4 15v5h16v-5M12 3v12m-5-5 5 5 5-5",
  left: "M20 12H4l6-6m-6 6 6 6",
  right: "M4 12h16l-6-6m6 6-6 6",
  exit: "M10 4H4v16h6M9 12h12l-5-5m5 5-5 5",
  done: "M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M8 12l3 3 5-6",
  blank: "M20 12a8 8 0 1 1-16 0 8 8 0 1 1 16 0",
  refresh: "M3 5v6h6M3 11a9 9 0 1 1 2 7",
  info: "M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M12 11v5m0-9v.3",
  phone: "M6 3H3c-1 9 9 19 18 18v-5l-5-2-2 2-6-6 2-2-2-5z",
  trash: "M3 6h18M6 6l1 15h10l1-15M10 10v7m4-7v7M9 6V3h6v3",
  edit: "M4 15 16 3l5 5L9 20l-6 1zM13 6l5 5",
  send: "M3 4l18 8-18 8 3-8zM6 12h14",
};
function icon(k) {
  return `<svg aria-hidden="true" class="${k}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.85"><path d="${paths[k]}"/></svg>`;
}
document
  .querySelectorAll("[data-icon]")
  .forEach((el) => el.insertAdjacentHTML("afterbegin", icon(el.dataset.icon)));
if (location.hash) {
  sessionStorage.setItem("nevaKey",location.hash.slice(1));
  history.replaceState(null, "", "/");
}
const key = sessionStorage.getItem("nevaKey") || "";
let S,
  page = "script",
  idx = 0,
  timer,
  pages = 0,
  polling = false;
let recording = null,
  busy = false,
  playing = null,
  clip = null,
  simFlow = {},
  ended = false;
const tabs = {
  script: "Сценарий",
 personal:"Мой менеджер",
  answers:"Свои ответы",
  routes: "Ветки",
  sim: "Тренажёр",
  contacts: "Заявки",
  leads: "Заинтересованы",
  history: "Отчёты",
  sip: "Телефония",
};
const names = { dmitri:"Дмитрий", roman:"Роман", denis:"Денис", natasha:"Наташа", vera:"Вера" };
const findStep = (id) => S.Steps.find((s) => s.ID === id);
let source = "hello";
function voicePanel(s) {
  const id = s.ID,
    own = S.Own[id];
  $("speakers").innerHTML = Object.entries(names)
    .map(
      ([v, n]) =>
        `<button aria-pressed="${v === S.Voice}" id="voice-${v}">${n}</button>`,
    )
    .join("");
  Object.keys(names).forEach((v) =>
    click("voice-" + v, async () => {
      if (busy || recording) return;
      stopAudio();
      busy = true;
      try {
        if (S.Voice !== v) {
          await act("voice", { ID: v });
          await load();
          $("messages").replaceChildren();
          await editor();
        }
        if (!S.Own[id] && clip) {
          await play(clip);
          $("play").innerHTML = icon("stop");
        } else
          toast(
            "Для этой реплики включена своя запись. Остальные реплики озвучит " +
              names[v] +
              ".",
          );
      } finally {
        busy = false;
      }
    }),
  );
  $("audioTitle").textContent = own
    ? "Своя запись"
    : names[S.Voice] + " · " + s.Title;
  $("rec").innerHTML = icon("mic") + (own ? "Перезаписать" : "Записать");
  $("audioHint").textContent = own
    ? "Сейчас звучит ваша запись."
    : S.Sizes[id]
      ? "Нажмите на имя, чтобы выбрать и послушать голос."
      : "Звук недоступен. Восстановите реплику через «Изменить текст».";
  $("factory").hidden = !own;
  $("ownTools").hidden = !own;
  $("ownToggle").textContent = own ? "Скрыть" : "Своя запись";
  const row = S.Branches[id];
  $("quickRoute").hidden = !row;
  if (row) {
    $("quickRoute").innerHTML =
      `<div><span class="muted">Если клиент скажет «да»</span><strong>${icon("right")} ${esc(findStep(row.yes).Title)}</strong></div><button class="link" id="openBranches">${icon("routes")}Все ветки</button>`;
    click("openBranches", () => {
      source = id;
      return go("routes");
    });
  }
}
click("ownToggle", () => {
  if (busy) return;
  $("ownTools").hidden = !$("ownTools").hidden;
  $("ownToggle").textContent = $("ownTools").hidden ? "Своя запись" : "Скрыть";
});
async function setText(id, text) {
  busy = true;
  try {
    await act("text", { ID: id, Text: text });
    await load();
    $("messages").replaceChildren();
    await editor();
  } finally {
    busy = false;
  }
}
click("factory", () => setText(S.Steps[idx].ID, S.Steps[idx].Text));
click("editText", () => {
  if (busy) return;
  const s = S.Steps[idx];
  confirmBox(
    s.Title,
    `<p>Измените реплику. Для изменённых фраз используется нейросетевой синтез речи Piper на вашем ПК.</p><label>Что скажет помощник<textarea rows="5" maxlength="220" id="newText">${esc(s.Text)}</textarea></label><div class="row"><button id="defaultText" class="link">Исходный текст</button><span id="charCount" class="muted"></span></div><p class="hint">${s.ID === "hello" ? "Представьте помощника и компанию. " : ""}Сохраните смысл вопроса, чтобы ответы вели в нужные ветки.${S.Own[s.ID] ? " Своя запись будет отключена." : ""}</p>`,
    "Озвучить и сохранить",
    async () => {
      const btn = $("ok");
      btn.textContent = "Создаю пять озвучек…";
      $("defaultText").disabled = true;
      $("newText").disabled = true;
      try {
        await setText(s.ID, $("newText").value);
        closeBox();
        toast("Реплика сохранена для всех трёх голосов.");
        if (clip) {
          await play(clip);
          $("play").innerHTML = icon("stop");
        }
      } finally {
        btn.textContent = "Озвучить и сохранить";
        $("defaultText").disabled = false;
        $("newText").disabled = false;
      }
    },
  );
  const count = () =>
    ($("charCount").textContent = $("newText").value.length + " / 220");
  $("newText").oninput = count;
  count();
  click("defaultText", () => {
    $("newText").value = S.Defaults[idx].Text;
    count();
  });
});
click("toRoutes", () => {
  source = S.Branches[S.Steps[idx].ID] ? S.Steps[idx].ID : "hello";
  return go("routes");
});
click("testRoute", async () => {
  $("messages").replaceChildren();
  await go("sim");
});
const triggers = {
  yes: "Да, согласен",
  offer: "Назвал объект",
  price: "Спросил о цене",
  other: "Уже есть охрана",
  later: "Сейчас неудобно",
};
const editNode = (id) => {
  idx = S.Steps.findIndex((s) => s.ID === id);
  return go("script");
};
function routes() {
  const sources = S.Steps.filter((s) => S.Branches[s.ID]),
    s = findStep(source);
  $("questions").innerHTML = sources
    .map(
      (q, i) =>
        `<button class="step ${source === q.ID ? "selected" : ""}" id="q-${q.ID}"><span class="num">${String(i+1).padStart(2,"0")}</span>${esc(q.Title)}${icon("routes")}</button>`,
    )
    .join("");
  for (const q of sources)
    click("q-" + q.ID, () => {
      if (!busy) {
        source = q.ID;
        routes();
      }
    });
  let options = (k) =>
    S.Steps.filter(
      (t) =>
        t.ID !== source &&
        (["object","offer","price","other","later","finish","ask","askmore","quote","budget","think","unknown","choice","messenger", "lpr_gatekeeper", "hold_soft", "hold_value", "hold_audit", "hold_last", "price_roi", "price_promo", "other_switch", "other_backup", "think_real", "think_kp", "later_short"].includes(t.ID) ||
          (t.ID === "lead" &&
            k === "yes" &&
            ["ask","askmore","quote","budget"].includes(source))),
    )
      .map(
        (t) =>
          `<option value="${t.ID}" ${t.ID === S.Branches[source][k] ? "selected" : ""}>${esc(t.Title)}</option>`,
      )
      .join("");
  $("routeForm").innerHTML =
    `<div class="row"><h3>${esc(s.Title)}</h3><button class="link" id="toQuestion">${icon("edit")}К реплике</button></div><p class="routeQuote">${esc(s.Text)}</p>
 <div class="branches"><div class="branch labels"><span>Ответ клиента</span><span></span><span>Следующая реплика</span></div>
 ${Object.entries(triggers)
   .map(
     ([k, t]) =>
       `<div class="branch"><span>${t}</span>${icon("right")}<div class="routeChange"><select id="target-${k}" aria-label="${t}">${options(k)}</select><button title="Открыть следующую реплику" aria-label="Перейти к ответу «${t}»" class="link" id="jump-${k}">${icon("edit")}</button></div></div>`,
   )
   .join("")}</div>
 <div class="safeRoutes"><b>Постоянные правила</b>
 <p>«Нет, спасибо» → отказ. «Не звоните» → стоп-лист. Прямая просьба о звонке → заявка специалисту.</p>
 <p>При неясном ответе бот переспросит один раз. Ветка «Нет ясного ответа» завершает разговор.</p></div>
 <p class="hint">Изменения сохраняются сразу. Для проверки откройте тренажёр.</p>`;
  click("toQuestion", () => editNode(source));
  for (const k of Object.keys(triggers)) {
    const el = $("target-" + k);
    el.onchange = guard(async () => {
      if (busy) {
        el.value = S.Branches[source][k];
        return;
      }
      busy = true;
      el.disabled = true;
      const prev = S.Branches[source][k];
      try {
        await act("route", { ID: source, Words: k, Target: el.value });
        S.Branches[source][k] = el.value;
        $("messages").replaceChildren();
        toast("Переход сохранён.");
      } catch (e) {
        el.value = prev;
        throw e;
      } finally {
        el.disabled = false;
        busy = false;
      }
    });
    click("jump-" + k, () => {
      if (!busy) return editNode(el.value);
    });
  }
}
const interested = () => S.People.filter((p) => p.Status === "Нужен звонок");
function manage(p) {
  confirmBox(
    "Заявка специалисту",
    `<h3>${esc(p.Name)} ${esc(tel(p.Phone))}</h3><p>${esc(p.Date)} · ${esc(p.Object || "Объект не уточнён")}</p><p>${esc(p.Detail || "Клиент попросил звонок специалиста.")}</p><p>Основание — ${esc(p.Basis)}</p><label>Комментарий<textarea rows="3" maxlength="320" id="memo" placeholder="Например, договорились о встрече">${esc(p.Memo)}</textarea></label><label class="agree"><input id="handled" type="checkbox" ${p.Handled ? "checked" : ""}>Заявка обработана</label><p><button class="link" id="excludeLead">Добавить в стоп-лист</button></p>`,
    "Сохранить",
    async () => {
      await act("manage", {
        Phone: p.Phone,
        Text: $("memo").value,
        Handled: $("handled").checked,
      });
      await load();
      closeBox();
      leads();
      contacts();
    },
  );
  click("excludeLead", () =>
    confirmBox(
      "Исключить " + tel(p.Phone) + "?",
      "<p>Номер исчезнет из списка заинтересованных. Повторный импорт и звонки на него будут заблокированы.</p>",
      "Исключить",
      async () => {
        await act("block", { Phone: p.Phone });
        await load();
        closeBox();
        leads();
        contacts();
      },
      "danger",
    ),
  );
}
function leads() {
  const all = interested().reverse(),
    q = $("findLead").value.trim().toLowerCase(),
    mode = $("leadMode").value;
  const show = all.filter(
    (p) =>
      (!mode || (mode === "done") === !!p.Handled) &&
      (!q ||
        (p.Name+" "+p.Company+" "+p.City).toLowerCase().includes(q) ||
        (q.replace(/\D/g, "") && p.Phone.includes(q.replace(/\D/g, "")))),
  );
  $("leadCount").textContent = show.length + " из " + all.length;
  $("downloadLeads").disabled = !all.length;
  if (!show.length) {
    $("leadTable").innerHTML =
      `<div class="empty">${icon("leads")}<h3>${all.length ? "Нет совпадений" : "Пока нет заинтересованных"}</h3><p>${all.length ? "Измените фильтр или поисковый запрос." : "После просьбы о звонке здесь появятся номер, объект и результат разговора."}</p></div>`;
    return;
  }
  $("leadTable").innerHTML =
    `<div class="table"><table><thead><tr><th>Клиент</th><th>Объект</th><th>Обращение</th><th>Статус</th><th></th></tr></thead><tbody>${show.map((p, i) => `<tr><td><b>${esc(tel(p.Phone))}</b><p>${esc([p.Name,p.Company,p.City].filter(Boolean).join(" · "))}</p></td><td>${esc(p.Object || "—")}</td><td>${esc([p.Company,p.City,p.Detail || "Обратный звонок"].filter(Boolean).join(" · "))}<p>${esc(p.Date)}</p><p>${esc(p.Memo)}</p></td><td><span class="badge ${p.Handled ? "grey" : ""}">${p.Handled ? "Обработана" : "Ждёт звонка"}</span></td><td><button class="border" id="work${i}">Открыть</button></td></tr>`).join("")}</tbody></table></div>`;
  show.forEach((p, i) => click("work" + i, () => manage(p)));
}
$("findLead").oninput = $("leadMode").onchange = leads;
click("downloadLeads", () => download(false, true));
function summary() {
  const data = S.Journal,
    total = data.length,
    leads = data.filter((e) => e.Status === "Нужен звонок").length,
    secs = data.reduce((n, e) => n + e.Duration, 0);
  const percent = (val) =>
    total ? Math.round((val * 1000) / total) / 10 + " %" : "—";
  const totals = [
    ["Вызовы", total],
    ["Среднее время вызова", total ? clock(Math.round(secs / total)) : "—"],
    ["Нужен звонок", leads],
    ["Доля от вызовов", percent(leads)],
  ];
  const res = new Map();
  for (const e of data) res.set(e.Status, (res.get(e.Status) || 0) + 1);
  const paths = ["price", "other", "later",...S.Steps.filter(s=>s.Group==="Ответ").map(s=>s.ID)]
    .map((id) => findStep(id).Title)
    .map((title) => [
      title,
      data.filter((e) => e.Path?.includes(title)).length,
    ]);
  const bars = (arr) =>
    arr
      .map(
        ([k, n]) =>
          `<div class="bar"><div class="row"><span>${esc(k)}</span><b>${n}</b></div><div class="rail"><i style="width:${total ? (n * 100) / total : 0}%"></i></div></div>`,
      )
      .join("") || "<p>Здесь появятся результаты первых вызовов.</p>";
  $("summary").innerHTML =
    `<div class="metrics">${totals.map(([k, n], i) => `<div class="card stat ${i === 3 ? "special" : ""}">${k}<b>${n}</b></div>`).join("")}</div><div class="charts"><article class="card padded"><h3>Итоги вызовов</h3>${bars([...res].sort((a, b) => b[1] - a[1]))}</article><article class="card padded"><h3>Возражения и вопросы</h3>${bars(paths)}<p class="hint">Число вызовов, в которых бот выбрал эту реплику. В одном разговоре возможны несколько тем.</p></article></div>`;
}

const tel = (n) =>
  n?.replace(/^7(\d{3})(\d{3})(\d\d)(\d\d)$/, "+7 ($1) $2-$3-$4") || "";
const clock = (x) =>
  [Math.floor(x / 60), Math.floor(x % 60)]
    .map((n) => String(n).padStart(2, "0"))
    .join(":");
function toast(s) {
  if ($("modal").open && $("err")) {
    $("err").textContent = s;
    return;
  }
  $("toast").textContent = s;
  $("toast").hidden = false;
  clearTimeout(timer);
  timer = setTimeout(() => ($("toast").hidden = true), 4800);
}
function guard(f) {
  return async (...args) => {
    try {
      return await f(...args);
    } catch (e) {
      toast(e.message || "Ошибка операции.");
    }
  };
}
function click(id, f) {
  $(id).onclick = guard(f);
}
function modal(html) {
  stopAudio();
  $("toast").hidden = true;
  $("box").innerHTML = html + '<div id="err" role="alert"></div>';
  if (!$("modal").open) $("modal").showModal();
}
function closeBox() {
  $("modal").close();
}
function confirmBox(title, body, label, fn, style = "dark") {
  modal(
    `<h2>${esc(title)}</h2>${body}<div class="actions"><button id="cancel" class="border">Отмена</button><button id="ok" class="${style}">${esc(label)}</button></div>`,
  );
  click("cancel", closeBox);
  click("ok", async () => {
    const b = $("ok");
    b.disabled = true;
    $("cancel").disabled = true;
    try {
      await fn();
    } finally {
      b.disabled = false;
      if ($("cancel")) $("cancel").disabled = false;
    }
  });
}
async function request(path, body, bin = false) {
  let res;
  try {
    res = await fetch("/" + path, {
      method: body === undefined ? "GET" : "POST",
      headers: { "X-Local-Key": key },
      body,
    });
  } catch {
    throw Error("Нет связи с приложением. Откройте НЕВУ заново.");
  }
  if (!res.ok) throw Error((await res.text()).trim());
  return bin ? res.arrayBuffer() : res.json();
}
const act = (Action, data = {}) =>
  request("action", JSON.stringify({ Action, ...data }));
let modelTimer,initialized=false;
async function load() {
  S = await request("state");
  const ok = S.Model === "Готово";
  $("model").textContent = ok
    ? "GigaAM готов"
    : S.Model === "Загрузка"
      ? "Загрузка модели"
      : "ИИ выключен";
  $("model").title = S.Model;
  $("speechStatus").textContent=ok?"Речь готова":S.Model==="Загрузка"?"Загрузка…":"ИИ выключен";
  $("speechStatus").onclick=guard(()=>go("personal"))
  document.querySelector(".led").classList.toggle("ok", ok);
  clearTimeout(modelTimer)
  if (S.Model === "Загрузка"||S.Brain===1) modelTimer=setTimeout(guard(load), 1000)
  $("brain").textContent=S.Brain===2?"Vikhr + GigaAM готовы":S.Brain===-1?"ИИ остановлен":S.Brain===1?"Загрузка ИИ":"Режим сценария";
  $("warning").hidden=ok||S.Model==="Загрузка"
  $("warnText").textContent=S.Model
  if(S.Cloned) names.clone="Мой голос";else delete names.clone
  $("deleteVoice").hidden=!S.Cloned
  if(!initialized){fillSettings();idx=Math.max(0,S.Steps.findIndex(x=>x.ID==="director"));initialized=true}
  $("dash").innerHTML=[["Заявки",S.People.length,"contacts"],["Звонки",S.Journal.length,"history"],["Интерес",interested().length,"leads"],["Голос",names[S.Voice],"personal"]].map(([label,v,d])=>`<button data-go="${d}"><span>${label} ↗</span><strong>${v}</strong></button>`).join("")
  $("dash").querySelectorAll("button").forEach(el=>el.onclick=guard(()=>go(el.dataset.go)))
  $("nav").innerHTML = Object.entries(tabs)
    .map(
      ([id, t]) =>
        `<button id="tab-${id}" class="${page === id ? "current" : ""}">${icon(id)}${t}${id === "leads" && interested().some((p) => !p.Handled) ? "<span>" + interested().filter((p) => !p.Handled).length + "</span>" : id === "contacts" && S.People.length ? "<span>" + S.People.length + "</span>" : ""}</button>`,
    )
    .join("");
  Object.keys(tabs).forEach((id) => click("tab-" + id, () => go(id)));
  const narrow=window.matchMedia("(max-width: 960px)").matches
  if(narrow){
    const menu={script:"Сценарий",contacts:"Заявки",sim:"Тренажёр",sip:"Связь"}
    for(const id of Object.keys(tabs)){
      const el=$("tab-"+id);el.hidden=!menu[id]
      if(menu[id])el.innerHTML=icon(id)+menu[id]
    }
    $("nav").insertAdjacentHTML("beforeend",'<button id="more">'+icon("routes")+'Ещё</button>')
    click("more",()=>{modal('<h2>Рабочее место</h2>'+["personal","answers","routes","leads","history"].map(k=>'<button class="moreItem" id="extra-'+k+'">'+icon(k)+tabs[k]+icon("right")+'</button>').join("")+'<button class="border" id="dismiss">Закрыть</button>');click("dismiss",closeBox);for(const k of ["personal","answers","routes","leads","history"])click("extra-"+k,()=>{closeBox();return go(k)})})
  }
  if (S.Activity.Active && !polling) watch();
}
async function go(id) {
  if (recording || busy || responding)
    return toast("Сначала завершите запись или обработку.");
  stopAudio();
  page = id;
  Object.keys(tabs).forEach((n) => {
    $(n).hidden = n !== id;
    $("tab-" + n).classList.toggle("current", n === id);
  });
  $("pageName").textContent = tabs[id];
  if($("more"))$("more").classList.toggle("current",$("tab-"+id).hidden)
  window.scrollTo(0, 0);
  if (id === "script") await editor();
  if (id === "sim" && !$("messages").children.length) await reset();
  if (id === "contacts") contacts();
  if (id === "routes") routes();
  if (id === "leads") leads();
  if (id === "history") journal();
  if(id==="answers") listAnswers();
 if(id==="personal") $("topic").innerHTML=S.Steps.filter(x=>x.Group==="Ответ"&&x.Hints).map(x=>`<option value="${x.ID}">${esc(x.Title)}</option>`).join("")
}
click("sipBadge", () => go("sip"));
click("toSim", () => go("sim"));
click("backScript", () => go("script"));
click("leave", () =>
  confirmBox(
    "Выйти из программы?",
    "<p>Записи и заявки сохранятся на ПК. SIP отключится. Сохранённые реквизиты останутся в вашей учётной записи Windows.</p>",
    "Выйти",
    async () => {
      await act("exit");
      sessionStorage.removeItem("nevaKey");
      closeBox();
      document.body.innerHTML =
        '<main style="padding:80px"><h2>Программа закрыта</h2>Эту вкладку можно закрыть.</main>';
    },
  ),
);

function stopAudio() {
  if (playing) {
    playing.stop();
    playing = null;
  }
  $("play").innerHTML = icon("play");
}
let ac;
function sound() {
  if (!ac) ac = new AudioContext();
  return ac.resume();
}
async function play(raw) {
  stopAudio();
  await sound();
  const src = ac.createBufferSource(),
    samples = new Int16Array(raw),
    buf = ac.createBuffer(1, samples.length, 8000),
    ch = buf.getChannelData(0);
  samples.forEach((v, i) => (ch[i] = v / 32768));
  src.buffer = buf;
  src.connect(ac.destination);
  playing = src;
  src.onended = () => {
    if (playing === src) {
      playing = null;
      $("play").innerHTML = icon("play");
    }
  };
  src.start();
}
function draw(raw, live = false) {
  const c = $("wave"),
    ctx = c.getContext("2d"),
    a = raw ? new Int16Array(raw) : null;
  ctx.clearRect(0, 0, 1000, 110);
  ctx.fillStyle = live ? "#ff9b83" : a ? "#66ecbc" : "#79cbbd";
  for (let i = 0; i < 100; i++) {
    let h = 0;
    if (a) {
      let len = Math.floor(a.length / 100),
        mx = 0;
      for (let j = i * len; j < (i + 1) * len; j++)
        mx = Math.max(mx, Math.abs(a[j]));
      h = Math.min(100, Math.sqrt(mx / 30000) * 100);
    } else
      h =
        (live ? Math.random() : 0.4 + 0.55 * Math.abs(Math.sin(i * 2.7))) *
        (10 + 62 * Math.sin(i * 0.18) ** 4 + 26 * Math.sin(i * 0.077) ** 2);
    ctx.globalAlpha = a || live ? 1 : 0.6;
    h = Math.max(6, h);
    ctx.beginPath();
    ctx.roundRect(10 * i + 2, 55 - h / 2, 5, h, 2.5);
    ctx.fill();
  }
}
async function pcm(blob,rate=8000,limit=30) {
  if (blob.size > 30 * 1024 * 1024) throw Error("Выберите файл меньше 30 МБ.");
  const offline = new OfflineAudioContext(1, 1, rate);
  let original;
  try {
    original = await offline.decodeAudioData(await blob.arrayBuffer());
  } catch {
    throw Error("Не удалось прочитать запись. Попробуйте WAV или MP3.");
  }
  if (original.duration > limit || original.duration < 0.25)
    throw Error("Допустимая длина от 0,25 до "+limit+" секунд.");
  const mix = new Float32Array(original.length);
  for (let c = 0; c < original.numberOfChannels; c++) {
    const x = original.getChannelData(c);
    x.forEach((v, i) => (mix[i] += v / original.numberOfChannels));
  }
  let peak = 0;
  mix.forEach((x) => (peak = Math.max(peak, Math.abs(x))));
  const gain = Math.min(4, 0.91 / Math.max(0.001, peak));
  const out = new Int16Array(mix.length);
  mix.forEach((v, i) => (out[i] = Math.round(v * gain * 32767)));
  return out.buffer;
}
async function process(blob, sim) {
  busy = true;
  try {
    const raw = await pcm(blob);
    if (sim) {
      const t = await request("listen", raw);
      await reply(t.Text || "");
    } else {
      const id = S.Steps[idx].ID;
      await request("audio?id=" + id, raw);
      S.Sizes[id] = raw.byteLength / 16000;
      S.Own[id] = true;
      $("messages").replaceChildren();
      await editor();
      toast("Запись сохранена на ПК.");
    }
  } finally {
    busy = false;
  }
}
async function record(sim) {
  if (recording) {
    if (recording.state === "recording") recording.stop();
    return;
  }
  if (busy || responding) return;
  stopAudio();
  busy = true;
  let stream;
  try {
    stream = await navigator.mediaDevices.getUserMedia({
      audio: { echoCancellation: true, noiseSuppression: true },
      video: false,
    });
    const r = new MediaRecorder(stream),
      pieces = [],
      btn = sim ? $("talk") : $("rec"),
      old = btn.innerHTML,
      start = Date.now();
    recording = r;
    r.ondataavailable = (e) => pieces.push(e.data);
    btn.innerHTML = icon("stop") + (sim ? "" : "Остановить");
    btn.className = "danger";
    $("up").disabled = true;
    $("play").disabled = true;
    const interval = setInterval(() => {
      const elapsed = (Date.now() - start) / 1000;
      if (!sim) {
        $("duration").textContent = clock(elapsed);
        $("audioTitle").textContent = "Идёт запись";
        draw(null, true);
      }
      if (elapsed > (sim ? 8.7 : 29.4) && r.state === "recording") r.stop();
    }, 150);
    r.onstop = guard(async () => {
      clearInterval(interval);
      stream.getTracks().forEach((t) => t.stop());
      recording = null;
      btn.className = sim ? "border" : "mint";
      btn.innerHTML = old;
      $("up").disabled = false;
      try {
        await process(new Blob(pieces, { type: r.mimeType }), sim);
      } catch (e) {
        if (!sim) await editor();
        throw e;
      } finally {
        busy = false;
      }
    });
    r.start();
  } catch {
    stream?.getTracks().forEach((t) => t.stop());
    recording = null;
    busy = false;
    throw Error(
      "Нет доступа к микрофону. Разрешите его в браузере или загрузите аудиофайл.",
    );
  }
}
function ready() {
  return S.Steps.filter((s) => S.Sizes[s.ID]).length === S.Steps.length;
}
async function editor() {
  const s = S.Steps[idx],
    id = s.ID,
    n = Object.keys(S.Sizes).length;
  $("count").textContent = `${n} из ${S.Steps.length} готовы`;
  $("progress").style.width = (n / S.Steps.length) * 100 + "%";
  $("steps").innerHTML = S.Steps.map(
    (a, i) =>
      `<button id="s${i}" class="step ${idx === i ? "selected" : ""} ${[3, 7].includes(i) ? "divided" : ""}"><span class="num">${String(i + 1).padStart(2, "0")}</span>${esc(a.Title)}${icon(S.Sizes[a.ID] ? "done" : "blank")}</button>`,
  ).join("");
  S.Steps.forEach((_, i) => click("s" + i, () => select(i)));
  $("group").textContent = s.Group;
  $("index").textContent = `Реплика ${idx + 1} из ${S.Steps.length}`;
  $("title").textContent = s.Title;
  $("copy").textContent = s.Text;
  $("prev").disabled = idx === 0;
  $("next").innerHTML =
    (idx === S.Steps.length - 1 ? "В тренажёр" : "Далее") + icon("right");
  $("logic").innerHTML =
    icon("info") +
    "<span>" +
    esc(
      s.Group==="Руководитель"?"Режим «Бизнес · руководитель». Следующий вопрос зависит от уже известных условий и потребностей клиента.":s.Group==="Ответ"?"Этот ответ прозвучит перед уточняющим вопросом.":s.End
        ? "Разговор завершится с результатом «" + s.End + "»."
        : id === "retry"
          ? "При повторном неясном ответе бот попрощается."
          : "В звонке бот ждёт ответ после реплики. Просьба больше не звонить добавляет номер в стоп-лист.",
    ) +
    "</span>";
  $("rules").innerHTML = s.Hints
    ? `<h3>Слова клиента</h3><p>Например, ${esc(s.Hints)}.</p><label for="words">Свои фразы через запятую</label><div class="actions"><input id="words" maxlength="240" value="${esc(S.Extra[id] || "")}" placeholder="Дополнить словарь"><button class="border" id="saveWords">Сохранить</button></div>`
    : "";
  if (s.Hints)
    click("saveWords", async () => {
      const Words = $("words").value;
      await act("rules", { ID: id, Words });
      S.Extra[id] = Words;
      toast("Словарь обновлён.");
    });
  clip = null;
  $("play").disabled = true;
  $("play").innerHTML = icon("play");
  draw(null);
  $("duration").textContent = clock(Math.ceil(S.Sizes[id] || 0));
  voicePanel(s);
  displayTune(S.Delivery);
  if (S.Sizes[id]) {
    const raw = await request("audio?id=" + id, undefined, true);
    if (S.Steps[idx].ID !== id || recording) return;
    clip = raw;
    $("duration").textContent=clock(Math.ceil(raw.byteLength/16000));
    draw(clip);
    $("play").disabled = false;
  }
}
async function select(i) {
  if (busy) return toast("Сначала завершите запись.");
  stopAudio();
  if (i === S.Steps.length) return go("sim");
  idx = i;
  await editor();
}
click("prev", () => select(idx - 1));
click("next", () => select(idx + 1));
click("play", async () => {
  if (playing) return stopAudio();
  if (clip) {
    await play(clip);
    $("play").innerHTML = icon("stop");
  }
});
click("rec", () => record(false));
click("up", () => {
  if (!busy) $("audio").click();
});
$("audio").onchange = guard(async (e) => {
  const f = e.target.files[0];
  e.target.value = "";
  if (f && !busy) {
    stopAudio();
    await process(f, false);
  }
});

let responding = false;
async function reset() {
  if (responding || recording) return;
  simFlow = {};
  ended = false;
  $("messages").replaceChildren();
  $("phrase").value = "";
  await reply("", true);
}
async function reply(text, initial = false) {
  if (ended || responding || recording) return;
  responding = true;
  stopAudio();
  try {
    const { Step: s, Flow: f, Live: live } = await act("simulate", {
      Text: text,
      Flow: simFlow, ID:$("simMode").value,
    });
    simFlow = f;
    showExamples(f);
    $("brief").hidden=!f.Business;
    if(f.Business){
      const facts=[["Собеседник",f.Role],["Охрана",f.Provider],["Задача",f.Service],["Объект",f.Object],["Площадь",f.Area],["Канал",f.Channel],["Связаться",f.When]];
      $("brief").innerHTML="<h3>Что узнали</h3>"+(facts.filter(x=>x[1]).map(([k,v])=>`<p><b>${k}</b> · ${esc(v)}</p>`).join("")||"<p>Уточняем, кто отвечает за охрану.</p>")+(f.Topics||[]).map(t=>`<p>${esc(t)}</p>`).join("")+"<hr>";
    }
    const box = $("messages");
    if (!initial)
      box.insertAdjacentHTML(
        "beforeend",
        `<div class="bubble user">${esc(text || "Не удалось распознать речь")}</div>`,
      );
    box.insertAdjacentHTML(
      "beforeend",
      `<div class="bubble"><b>НЕВА · ${esc(s.Title)} ${(live?.Audio || S.Sizes[s.ID]) ? '<button class="link" title="Воспроизвести">' + icon("play") + "</button>" : ""}</b>${esc(s.Text)}</div>`,
    );
    ended = !!s.End;
    if (ended)
      box.insertAdjacentHTML(
        "beforeend",
        `<span class="badge">Итог · ${esc(s.End)}${f.Object ? " · " + esc(f.Object) : ""}</span>`,
      );
    box.scrollTop = box.scrollHeight;
    $("phrase").value = "";
    for (const name of ["phrase", "send", "talk"]) $(name).disabled = ended;
    document
      .querySelectorAll("#chips button")
      .forEach((b) => (b.disabled = ended));
    if (live && !live.Audio) toast("Текст найден, но озвучка недоступна. Проверьте длину ответа и голос.");
    if (live?.Audio || S.Sizes[s.ID]) {
      const btn = box.querySelector(".bubble:last-of-type button");
      const listen = guard(async () => {
        let raw = live ? Uint8Array.from(atob(live.Audio), c => c.charCodeAt(0)).buffer : await request("audio?id=" + s.ID, undefined, true);
        if(f.Part){let pre=await request("audio?id="+f.Part,undefined,true);let joined=new Uint8Array(pre.byteLength+1920+raw.byteLength);joined.set(new Uint8Array(pre));joined.set(new Uint8Array(raw),pre.byteLength+1920);raw=joined.buffer}
        if (page === "sim" && !recording) await play(raw);
      });
      btn.onclick = listen;
      await listen();
    }
  } finally {
    responding = false;
  }
}
function showExamples(f){
  $("chips").replaceChildren();
  const examples={
    repeat_call:["Да, удобно","Перезвоните завтра"],continuation:["Пока выбираем","Уже подключили"],
    director:["Я руководитель","По какому вопросу?","Сейчас передам трубку","Директора нет"],
    hold:["Алло, здравствуйте","Ещё секундочку"],handoff:["Да, я управляющая","Я директор"],
    authority:["Решаю сама","Нужно согласовать с учредителем"],
    security:["Да, уже работаем","Нет, пока ни с кем","Есть только кнопка"],
    partner:["И то и другое","Только сигнализация","Платим слишком много"],
    priority:["Группа долго едет","Много ложных тревог","Цена высокая","Всё устраивает"],
    uncovered:["Ночью","Защита сотрудников днём","Обе услуги"],
    cost:["Монтаж","Абонентская плата"],place:["Москва, район Сокол"],site:["Кафе"],area:["36 квадратных метров"],
    channel:["В Телеграм","На почту"],proposal:["Только кнопку","Обе услуги"],quote_ok:["Да, давайте","Нет"],
    absent:["Завтра после обеда"],followup:["Через неделю","Мы сами перезвоним"],later:["Завтра утром"]
  };
  const options=f.Business?(examples[f.Last]||["Да","Нет","Давайте сравним условия"]):["Да, удобно","Квартиру","Сколько стоит в Москве?","Уже есть охрана"];
  for(const t of [...options,"Пришлите КП на почту","Это дорого","Сейчас занят","Нет, спасибо","Больше не звоните"]){
    const b=document.createElement("button");b.textContent=t;b.onclick=guard(()=>reply(t));$("chips").append(b);
  }
}
$("simMode").onchange=guard(reset);
click("reset", reset);
click("talk", () => record(true));
click("send", () => {
  if ($("phrase").value.trim()) return reply($("phrase").value);
});
$("phrase").onkeydown = (e) => {
  if (e.key === "Enter") $("send").click();
};
async function download(template = false, leadsOnly = false) {
  const bytes = await request(
    leadsOnly ? "leads" : template ? "template" : "report",
    undefined,
    true,
  );
  const link = document.createElement("a");
  link.download = leadsOnly
    ? "НЕВА — заинтересованные.xlsx"
    : template
      ? "НЕВА — шаблон.xlsx"
      : "НЕВА — отчёт.xlsx";
  if(window.webkit?.messageHandlers?.exportFile){
    const reader=new FileReader()
    reader.onload=()=>window.webkit.messageHandlers.exportFile.postMessage({name:link.download,data:reader.result.split(",")[1]})
    reader.readAsDataURL(new Blob([bytes]));return
  }
  link.href = URL.createObjectURL(new Blob([bytes]));
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 10000);
}
document
  .querySelectorAll(".report")
  .forEach((b) => (b.onclick = guard(() => download())));
function importer() {
  confirmBox(
    "Импорт заявок",
    `<p>Загрузите книгу без пароля или таблицу CSV. НЕВА просмотрит видимые листы и найдёт номера по заголовкам или содержимому.</p>
    <label>Файл до 32 МБ · до 50 000 строк<input type="file" id="xlsx" accept=".xlsx,.xlsm,.xls,.xlsb,.ods,.csv,.tsv,.txt,.xltx,.xltm"></label>
    <label>Столбец телефона<input type="number" min="1" max="16384" id="phoneCol" placeholder="Автоматически · A = 1, B = 2, C = 3"></label>
    <p class="hint">Российские номера можно писать с 8, +7 или без кода. Для других стран укажите + и код страны. Несколько номеров разделите точкой с запятой. Добавочные не набираются.</p>
    <label class="agree"><input type="checkbox" id="repeatOrg" checked>Разрешить разные номера одной компании</label>
    <p class="hint">В XLS, XLSB и ODS могут импортироваться скрытые строки. Дубли телефонов и стоп-лист пропускаются. Сохраняйте источник согласия в столбце «Основание».</p>
    <button class="link" id="template">${icon("download")}Скачать шаблон</button>`,
    "Добавить",
    async () => {
      const file = $("xlsx").files[0];
      if (!file) throw Error("Выберите файл.");
      if (file.size > 32 * 1024 * 1024) throw Error("Размер файла больше 32 МБ.");
      const query=new URLSearchParams({ext:file.name.slice(file.name.lastIndexOf(".")),col:$("phoneCol").value,repeat:$("repeatOrg").checked?"1":"0"});
      const res = await request("excel?"+query, file);
      await load();
      $("query").value = "";
      pages = 0;
      $("filter").value = "";
      contacts();
      modal(
        `<h2>Добавлено заявок · ${res.Added}</h2><p>Дубли — ${res.Duplicates}. В стоп-листе — ${res.Blocked}. Некорректные номера — ${res.Invalid}.</p>${res.Lines ? "<p>Проверьте строки " + res.Errors.map(esc).join(", ") + "</p>" : ""}<div class="actions"><button id="endImport" class="dark">К заявкам</button></div>`,
      );
      click("endImport", closeBox);
    },
  );
  click("template", () => download(true));
}
click("import", importer);
click("clear", () =>
  confirmBox(
    "Очистить заявки и журнал?",
    "<p>Все заявки и история звонков будут удалены с этого ПК. Сначала скачайте отчёт, если он нужен. Стоп-лист, голос и словарь сохранятся.</p>",
    "Очистить",
    async () => {
      await act("clear");
      await load();
      contacts();
      closeBox();
    },
    "danger",
  ),
);
function status(p) {
  return `<span class="badge ${p.Status === "Нужен звонок" ? "" : p.Status === "Новая" ? "grey" : ["Не звонить", "Отказ", "Ошибка"].includes(p.Status) ? "red" : "gold"}">${esc(p.Status)}</span>`;
}
function contacts() {
  const P = S.People;
  const stats = [
    ["Всего заявок", P.length],
    ["Новые", P.filter((p) => p.Status === "Новая").length],
    ["Вызовы", S.Journal.length],
    ["Нужен звонок", P.filter((p) => p.Status === "Нужен звонок").length],
  ];
  $("stats").innerHTML = stats
    .map(
      ([s, n], i) =>
        `<div class="card stat ${i === 3 ? "special" : ""}">${s}<b>${n}</b></div>`,
    )
    .join("");
  $("blockCount").textContent =
    `Номеров в стоп-листе: ${S.Blocked}. Вызов только по выбранной заявке после подтверждения согласия. Звонки оплачиваются по тарифу оператора.`;
  const old = $("filter").value;
  const values = ["", ...new Set(P.map((p) => p.Status))];
  $("filter").innerHTML = values
    .map((x) => `<option value="${esc(x)}">${esc(x || "Все статусы")}</option>`)
    .join("");
  if (values.includes(old)) $("filter").value = old;
  renderRows();
}
function renderRows() {
  const q = $("query").value.trim().toLowerCase(),
    v = $("filter").value;
  const people = S.People.filter(
    (p) =>
      (!v || p.Status === v) &&
      (!q ||
        (p.Name+" "+p.Company+" "+p.City).toLowerCase().includes(q) ||
        (q.replace(/\D/g, "") && p.Phone.includes(q.replace(/\D/g, "")))),
  );
  const area = $("people");
  $("pager").replaceChildren();
  if (!S.People.length) {
    area.innerHTML = `<div class="empty">${icon("contacts")}<h3>Загрузите заявки из Excel</h3><p>В шаблоне есть столбцы для номера, компании, города и сценария. Каждый звонок запускается отдельно.</p><button class="link" id="template2">${icon("download")}Скачать шаблон</button></div>`;
    click("template2", () => download(true));
    return;
  }
  if (!people.length) {
    area.innerHTML = '<div class="empty">Нет подходящих заявок</div>';
    return;
  }
  const limit = 25;
  pages = Math.min(pages, Math.floor((people.length - 1) / limit));
  const start = pages * limit;
  const slice = people.slice(start, start + limit);
  area.innerHTML = `<div class="table"><table><thead><tr><th>Клиент</th><th>Основание</th><th>Статус</th><th>Объект</th><th></th></tr></thead><tbody>${slice.map((p, i) => `<tr><td><b>${tel(p.Phone)}</b><p>${esc([p.Name,p.Company,p.City].filter(Boolean).join(" · "))}</p></td><td>${esc(p.Basis || "Не указано")}</td><td>${status(p)}<p>${esc(p.Date)}</p><p>${esc(p.Detail)}</p></td><td>${esc(p.Object || "—")}</td><td><button class="border" id="open${i}">${icon("phone")}Выбрать</button></td></tr>`).join("")}</tbody></table></div>`;
  slice.forEach((p, i) => {
    if (p.Status === "Нужен звонок") $("open" + i).textContent = "Заявка";
    click("open" + i, () =>
      p.Status === "Нужен звонок" ? manage(p) : callBox(p),
    );
    $("open" + i).disabled = ["Не звонить", "Отказ"].includes(p.Status);
  });
  $("pager").innerHTML =
    `<span>${start + 1}–${start + slice.length} из ${people.length}</span><div class="actions"><button class="link" id="upPage">${icon("left")}Назад</button><button class="link" id="downPage">Далее${icon("right")}</button></div>`;
  $("upPage").disabled = !start;
  $("downPage").disabled = start + slice.length === people.length;
  for (const [id, d] of [
    ["upPage", -1],
    ["downPage", 1],
  ])
    click(id, () => {
      pages += d;
      renderRows();
      window.scrollTo(0, 0);
    });
}
$("query").oninput = $("filter").onchange = () => {
  pages = 0;
  renderRows();
};
function journal() {
  summary();
  $("journal").innerHTML = S.Journal.length
    ? `<div class="table"><table><thead><tr><th>Дата и время</th><th>Клиент</th><th>Результат</th><th>Объект</th><th>Время вызова</th><th>Голос и реплики</th></tr></thead><tbody>${S.Journal.slice()
        .reverse()
        .map(
          (e) =>
            `<tr><td>${esc(e.Date)}</td><td><b>${tel(e.Phone)}</b><p>${esc(e.Name)}</p></td><td>${status(e)}<p>${esc(e.Detail)}</p></td><td>${esc(e.Object || "—")}</td><td>${clock(e.Duration)}</td><td>${esc(e.Voice || "—")}<p>${esc((e.Path || []).join(" → "))}</p></td></tr>`,
        )
        .join("")}</tbody></table></div>`
    : `<div class="empty">${icon("history")}<h3>Звонков пока нет</h3><p>Здесь появятся итоги разговоров с клиентами. Тренировки и тесты не учитываются.</p></div>`;
}
const config = () => ({
  Server: $("server").value,
  Login: $("login").value,
  Password: $("pwd").value,
  Port: +$("port").value,
  Timeout: +$("timeout").value,
  Prefix: $("prefix").value,
});
function badge(ok) {
  $("sipBadge").innerHTML =
    icon("antenna") + (ok ? "SIP проверен" : "Mango SIP");
}
["server", "login", "pwd", "port"].forEach(
  (id) => ($(id).oninput = () => badge(false)),
);
async function start(kind, params = {}) {
  await act(kind, { Config: config(), ...params });
  await watch();
}
click("saveAccount",async()=>{
  await act("saveAccount",{Config:config()});
  toast("Данные SIP сохранены в Windows");
});
click("forgetAccount",async()=>{
  await act("forgetAccount");
  for(const id of ["login","server","pwd"]) $(id).value="";
  badge(false);
  toast("Сохранённые данные SIP удалены");
});
click("check", () => start("check"));
function callBox(p) {
  const test = !p,
    n = test ? $("self").value.trim() : p.Phone;
  if (test && !n) return toast("Введите свой номер телефона.");
  const enough = test ? !!S.Sizes.line : ready() && S.Model==="Готово";
  const disabled = !enough || !config().Login || !config().Password;
  const name = test ? "Тестовый звонок" : "Звонок по заявке";
  let body = `<h3>${esc(tel(n))}</h3><p>${esc([p?.Name,p?.Company].filter(Boolean).join(" · "))}</p>`;
  if (!test)
    body += `<p>${esc(p.Status)} ${esc(p.Date)}</p><p><button id="block" class="link">Добавить в стоп-лист</button></p>`;
  body+=`<label>Сценарий<select id="variant"><option value="director">Бизнес · руководитель</option><option value="repeat_call" ${p?.Script==="repeat_call"?"selected":""}>Повторный разговор</option><option value="hello">Обратный звонок по заявке</option><option value="retail" ${p?.Script==="retail"?"selected":""}>Магазин</option><option value="home" ${p?.Script==="home"?"selected":""}>Жильё</option></select></label><label>Город или регион<input id="region" value="${esc(p?.City)}" placeholder="Уточнить в разговоре"></label>`
  if(test)body+=`<label class="agree"><input id="lineOnly" type="checkbox" ${S.Model!=="Готово"||!ready()?"checked disabled":""}>Только проверка линии без диалога</label>`
  if (disabled) {
    modal(
      `<h2>${name}</h2>${body}<p>${!enough && S.Model!=="Готово"?"Сначала дождитесь загрузки GigaAM или повторите загрузку.":!enough ? "Восстановите недостающую реплику через «Изменить текст»." : "Сначала заполните данные SIP."}</p><div class="actions"><button id="cancel" class="border">Закрыть</button><button id="fix" class="dark">${enough ? "Телефония" : "К сценарию"}</button></div>`,
    );
    click("cancel", closeBox);
    click("fix", () => {
      closeBox();
      if (!enough) idx = Math.max(0,S.Steps.findIndex((s) => !S.Sizes[s.ID]));
      return go(enough ? "sip" : "script");
    });
  } else {
    if (!test)
      body += `<label>Источник и дата согласия<input maxlength="250" id="basis" value="${esc(p.Basis)}" placeholder="Например, заявка №… от …"></label>`;
    body += `<label class="agree"><input id="consent" type="checkbox">${test ? "Это мой номер, которого нет в списке клиентов." : "Клиент запросил обратный звонок и согласился на разговор об услугах охраны. Подтверждение согласия у меня есть."}</label><p class="hint">Будет выполнен один вызов через Mango. Действует тариф оператора.</p>`;
    confirmBox(name, body, "Позвонить", async () => {
      if (!$("consent").checked) throw Error("Подтвердите условие звонка.");
      await start(test ? "test" : "call", {
        Phone: n, ID:$("variant").value, Text:$("region").value, IntroOnly:test&&$("lineOnly").checked,
        Basis: test ? "" : $("basis").value,
        Consent: true,
      });
    });
  }
  if (!test)
    click("block", () =>
      confirmBox(
        "Исключить " + tel(n) + "?",
        "<p>Повторный импорт и звонки на этот номер будут заблокированы.</p>",
        "Исключить",
        async () => {
          await act("block", { Phone: n });
          await load();
          contacts();
          closeBox();
        },
        "danger",
      ),
    );
}
click("test", () => callBox(null));
$("modal").oncancel = (e) => {
  if (polling || busy) e.preventDefault();
};
async function watch() {
  if (polling) return;
  polling = true;
  modal(
    '<h2 id="activityTitle">Подключение</h2><div class="row"><div id="phase" class="status"></div><time id="elapsed"></time></div><div class="trace" id="trace"></div><p id="nextCard" class="hint"></p><div class="actions"><button class="danger" id="hangup">Остановить</button></div>',
  );
  click("hangup", async () => {
    await act("stop");
    $("hangup").disabled = true;
    $("hangup").textContent = "Завершение…";
  });
  try {
    while (true) {
      const a = await request("activity");
      $("activityTitle").textContent =
        a.Kind === "check" ? "Проверка SIP" : tel(a.Number);
      $("phase").textContent = a.Active ? a.Phase : a.Result;
      $("elapsed").textContent = clock(a.Seconds);
      $("trace").innerHTML = (a.Trace || [])
        .map((t) => "<div>" + esc(t) + "</div>")
        .join("");
      $("trace").scrollTop = $("trace").scrollHeight;
      if (!a.Active) {
        if (a.Kind === "check") badge(a.Result === "Регистрация успешна");
        await load();
        if (page === "contacts") contacts();
        if (page === "history") journal();
        if(a.Kind==="call"&&S.Settings.Next>0&&page==="contacts"&&!/Ошибка|Запрещено|Остановлен/.test(a.Result)) nextCard(a.Number);
        break;
      }
      await new Promise((r) => setTimeout(r, 450));
    }
  } finally {
    polling = false;
    const b = $("hangup");
    b.disabled = false;
    b.className = "dark";
    b.textContent = "Готово";
    click("hangup", closeBox);
  }
}
guard(async () => {
  await load();
  await go("script");
  const saved=await act("getAccount");
  if(saved.Login) {
    for(const [id,k] of Object.entries({server:"Server",login:"Login",pwd:"Password",port:"Port",timeout:"Timeout",prefix:"Prefix"})) $(id).value=saved[k];
  }
})();

function fillSettings(){
 const s=S.Settings
 $("delay").value=s.Delay/1000
 $("nextDelay").value=s.Next
 $("capacity").value=s.Limit
 $("styleMode").selectedIndex=s.Style
 $("tempoRate").value=s.Speed||100
}
click("saveSettings",async()=>{
 const Settings={Delay:Math.round(1000*+$("delay").value),Next:+$("nextDelay").value,Limit:+$("capacity").value,Style:$("styleMode").selectedIndex,Speed:+$("tempoRate").value}
 await act("settings",{Settings});await load();toast("Настройки сохранены")
})
click("retryModel",async()=>{await act("retryModel");await load()})
function nextCard(number){
 const target=$("nextCard")
 const i=S.People.findIndex(p=>p.Phone===number)
 const next=[...S.People.slice(i+1),...S.People.slice(0,i)].find(p=>p.Status==="Новая")
 if(!next)return
 let n=S.Settings.Next
 target.textContent="Следующая карточка через "+n+" с. «Готово» отменит переход."
 const id=setInterval(()=>{
  if(!target.isConnected||!$("modal").open||page!=="contacts"){clearInterval(id);return}
  if(--n>0){target.textContent="Следующая карточка через "+n+" с. «Готово» отменит переход.";return}
  clearInterval(id);closeBox();callBox(next)
 },1000)
}
click("cloneVoice",async()=>{
 const file=$("reference").files[0]
 if(!file||!$("mine").checked)throw Error("Выберите запись и подтвердите права на голос.")
 if(S.Cloned&&!confirm("Заменить ранее созданный голос?"))return
 const raw=await pcm(file,22050,30)
 if(raw.byteLength<220500)throw Error("Нужны хотя бы 5 секунд голоса.")
 busy=true;$("cloneVoice").disabled=true
 const t=Date.now(),tick=setInterval(()=>{$("voiceInfo").textContent="Готовлю реплики на ПК. Прошло "+clock(Math.floor((Date.now()-t)/1000))+". Оставьте окно открытым."},500)
 try{
 await request("clone?own=yes",raw)
 await load();$("reference").value="";$("mine").checked=false
 $("voiceInfo").textContent="Голос готов. Прослушайте приветствие в разделе «Сценарий». Собственные записи имеют приоритет."
 $("messages").replaceChildren()
 }catch(e){$("voiceInfo").textContent=e.message}
 finally{clearInterval(tick);busy=false;$("cloneVoice").disabled=false}
})
click("deleteVoice",async()=>{
 if(!confirm("Удалить все созданные копии реплик этого голоса?"))return
 await act("deleteClone");await load();$("voiceInfo").textContent="Копии удалены."
})
let recommendedRate=100
click("analyze",async()=>{
 const f=$("sample").files[0]
 if(!f)throw Error("Выберите запись.")
 const bytes=await pcm(f,8000,600), out=$("analysis")
 busy=true;$("analyze").disabled=true;$("training").hidden=true
 try{
 const result=[],topics=new Set()
 for(let n=0;n<bytes.byteLength;n+=400000){
   out.textContent="Разбираю речь · "+Math.round(n/bytes.byteLength*100)+" %"
   if(bytes.byteLength-n<4000)break
   const x=await request("analyze",bytes.slice(n,n+400000))
   if(x.Text)result.push(x.Text)
   if(x.Topic)topics.add(x.Topic)
 }
 if(!result.length)throw Error("Не удалось распознать речь.")
 const txt=result.join(" "),rate=Math.round(txt.trim().split(/\s+/).length*60*16000/bytes.byteLength)
 const picks=[["price","дорог"],["other","уже есть"],["later","занят"],["block","не звон"],["priceinfo","сколько"],["camera","камер"],["button","кнопк"],["panel","сигнализац"]].filter(x=>txt.includes(x[1])).map(x=>findStep(x[0]).Title)
 recommendedRate=Math.max(90,Math.min(110,Math.round(100*rate/140)))
 out.textContent="Около "+rate+" слов/мин с паузами. Темп для пробы "+recommendedRate+" %. Темы и реакции — "+[...new Set([...picks,...topics])].join(", ")+"."
 $("transcript").value=txt;$("training").hidden=false
 $("transcript").onselect=()=>{const t=$("transcript");$("example").value=t.value.slice(t.selectionStart,t.selectionEnd).slice(0,160)}
 }finally{busy=false;$("analyze").disabled=false;if(out.textContent.startsWith("Разбираю"))out.textContent=""}
})
click("learn",async()=>{
 const ID=$("topic").value,v=$("example").value.trim().replaceAll(","," ")
 if(v.length<4)throw Error("Выделите фразу в расшифровке или введите вопрос.")
 const Words=[S.Extra[ID],v].filter(Boolean).join(", ")
 await act("rules",{ID,Words});S.Extra[ID]=Words;toast("Пример сохранён для похожих вопросов.")
})
click("tempo",async()=>{
 await act("settings",{Settings:{...S.Settings,Speed:recommendedRate}});await load();fillSettings();toast("Темп применён")
})

const presets={natural:[100,0,100,100],warm:[97,1,118,100],calm:[91,-1,134,92],assured:[99,-2,111,108],bright:[111,2,85,105]};
const controls=[["Speed","Темп",85,120,"%"],["Pitch","Высота тона",-4,4," полут."],["Pause","Паузы",60,165,"%"],["Volume","Громкость",50,140,"%"]];
$("knobs").innerHTML=controls.map(([k,label,min,max])=>`<label><span>${label}<output id="out${k}"></output></span><input type="range" min="${min}" max="${max}" id="v${k}"></label>`).join("");
function displayTune(d){
  $("mood").value=presets[d.Style]?.every((v,i)=>d[controls[i][0]]===v)?d.Style:"custom";
  for(const [k,,, ,unit] of controls){
    $("v"+k).value=d[k];$("out"+k).textContent=d[k]+unit;
  }
}
function tuning(){
  const d={Style:$("mood").value};
  for(const [k] of controls)d[k]=+$("v"+k).value;
  return d;
}
$("mood").onchange=()=>{
  const Style=$("mood").value;
  if(!presets[Style])return;
  const [Speed,Pitch,Pause,Volume]=presets[Style];
  displayTune({Style,Speed,Pitch,Pause,Volume});
};
for(const [k] of controls)$("v"+k).oninput=()=>displayTune(tuning());
click("hearTune",async()=>{
  await sound();
  await play(await request("preview?id="+S.Steps[idx].ID,JSON.stringify(tuning()),true));
});
click("applyTune",async()=>{
  await act("delivery",{Delivery:tuning()});await load();fillSettings();
  $("messages").replaceChildren();await editor();toast("Настройки голоса сохранены.");
});
let editing=-1;
function editAnswer(i){
  editing=i;
  const row=S.Replies?.[i];
  $("replyTitle").textContent=row?"Редактирование ответа":"Новый ответ";
  $("replyQuestions").value=row?.Questions.join("\n")||"";
  $("approved").value=row?.Answer||"";
  $("replyQuestions").focus();
}
function listAnswers(){
  const rows=S.Replies||[];
  $("replyCount").textContent="Библиотека · "+rows.length;
  $("replyList").innerHTML=rows.map((r,i)=>`<article><b>${esc(r.Questions[0])}</b><p>${esc(r.Answer)}</p><div class="actions"><button class="link" id="change${i}">Изменить</button><button id="remove${i}" class="link">Удалить</button></div></article>`).join("")||"<p>Здесь появятся сохранённые ответы.</p>";
  rows.forEach((r,i)=>{
    click("change"+i,()=>editAnswer(i));
    click("remove"+i,()=>confirmBox("Удалить ответ?","<p>"+esc(r.Answer)+"</p>","Удалить",async()=>{
      await act("replies",{Replies:rows.filter((_,k)=>k!==i)});
      closeBox();await load();editAnswer(-1);listAnswers();
    }));
  });
}
click("newAnswer",()=>editAnswer(-1));
click("saveAnswer",async()=>{
  const Questions=$("replyQuestions").value.split(/\r?\n/).map(x=>x.trim()).filter(Boolean),Answer=$("approved").value.trim();
  const Replies=[...(S.Replies||[])];
  Replies[editing<0?Replies.length:editing]={Questions,Answer};
  await act("replies",{Replies});await load();editAnswer(-1);listAnswers();
  toast("Ответ сохранён для тренажёра и звонков.");
});
click("hearAnswer",async()=>{
  await sound();
  await play(await request("say",JSON.stringify($("approved").value),true));
});
click("tryMatch",async()=>{
  const Text=$("tryPhrase").value.trim();
  if(!Text)throw Error("Введите фразу клиента.");
  const found=await act("tryReply",{Text});
  $("matchResult").textContent=found||"Нет уверенного совпадения. Добавьте пример или включите ИИ.";
});
