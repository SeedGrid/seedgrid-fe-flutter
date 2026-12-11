// Vetores de paridade de SgInputNumber / SgInputCurrency: roda os componentes REAIS do React
// (empacotados do src com esbuild) num jsdom, digita tecla por tecla e grava o que aparece no
// campo (display) e o que sai em onChange. A verdade e sempre o React; o Dart so confere.
// Uso: node packages/seedgrid_components/test/widgets/number_vectors/generate.mjs <pacote react> [saida.json]
// Deterministico (mesma entrada, mesmo JSON). Nao altera o repositorio React.
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";

const pkg = path.resolve(process.argv[2] ?? "");
const out = path.resolve(process.argv[3] ?? path.join(path.dirname(new URL(import.meta.url).pathname.replace(/^\//, "")), "vectors.json"));
const src = path.join(pkg, "src").replace(/\\/g, "/");

function findEsbuild(start) {
  let dir = start;
  for (let i = 0; i < 8; i++) {
    const pnpm = path.join(dir, "node_modules", ".pnpm");
    if (fs.existsSync(pnpm)) {
      const hit = fs.readdirSync(pnpm).filter((n) => /^esbuild@/.test(n)).sort().pop();
      if (hit) return path.join(pnpm, hit, "node_modules", "esbuild", "lib", "main.js");
    }
    dir = path.dirname(dir);
  }
  throw new Error("esbuild nao encontrado");
}
const esbuild = await import(pathToFileURL(findEsbuild(pkg)).href);

// ---------------------------------------------------------------- driver (roda dentro do bundle)
const driver = `
import { JSDOM } from "jsdom";

const dom = new JSDOM("<!doctype html><html><body></body></html>", { url: "http://localhost/" });
const w = dom.window;
for (const k of ["window","document","navigator","HTMLElement","HTMLInputElement","Node","Event","InputEvent","MouseEvent","KeyboardEvent","MutationObserver","getComputedStyle","localStorage"]) {
  Object.defineProperty(globalThis, k, { configurable: true, writable: true, value: k === "window" ? w : (k === "document" ? w.document : (k === "navigator" ? w.navigator : (k === "getComputedStyle" ? w.getComputedStyle.bind(w) : w[k]))) });
}
globalThis.IS_REACT_ACT_ENVIRONMENT = true;
globalThis.requestAnimationFrame = (cb) => setTimeout(() => cb(Date.now()), 0);
globalThis.cancelAnimationFrame = (id) => clearTimeout(id);

let React, act, createRoot, SgInputNumber, SgInputCurrency, setComponentsI18n;
const setter = Object.getOwnPropertyDescriptor(w.HTMLInputElement.prototype, "value").set;

async function run(Comp, props, actions, locale) {
  setComponentsI18n({ locale });
  const emitted = [];
  const el = w.document.createElement("div");
  w.document.body.appendChild(el);
  const root = createRoot(el);
  await act(async () => { root.render(React.createElement(Comp, { id: "x", ...props, onChange: (v) => emitted.push(v) })); });
  const input = el.querySelector("input");
  const affix = () => {
    const spans = [...el.querySelectorAll("span")];
    const pre = spans.find((s) => /absolute left-0 top-0/.test(s.className));
    const suf = spans.find((s) => /absolute right-0 top-0/.test(s.className));
    return { prefix: pre ? pre.textContent : null, suffix: suf ? suf.textContent : null };
  };
  const steps = [{ action: "inicial", display: input.value, emitted: null, ...affix() }];
  for (const a of actions) {
    const before = emitted.length;
    await act(async () => {
      if (a.key !== undefined) {
        input.focus();
        // P233.D4: {key, select: [inicio, fim]} = teclado fisico com o caret no meio ou um trecho selecionado.
        // Sem select, o caret fica no fim (como o campo deixa depois de cada tecla): Delete no fim de um campo
        // nao vazio nao faz nada; Delete NAO e Backspace (revisao do P233).
        if (a.select) input.setSelectionRange(a.select[0], a.select[1]);
        else input.setSelectionRange(input.value.length, input.value.length);
        input._valueTracker?.setValue?.(input.value);
        input.dispatchEvent(new w.KeyboardEvent("keydown", { key: a.key, bubbles: true, cancelable: true }));
      } else if (a.edit !== undefined) {
        // P233: teclado virtual/IME (keydown "Unidentified", o texto ja vem alterado, caret depois da edicao).
        // {edit: {start, end, insert}}: o trecho [start, end) do texto exibido vira insert; start/end ausentes = fim
        // do texto, negativos contam do fim (como slice).
        input.focus();
        input.dispatchEvent(new w.KeyboardEvent("keydown", { key: "Unidentified", keyCode: 229, bubbles: true, cancelable: true }));
        const prev = input.value;
        const pos = (p) => (p === undefined ? prev.length : (p < 0 ? Math.max(0, prev.length + p) : Math.min(p, prev.length)));
        const start = pos(a.edit.start), end = Math.max(start, pos(a.edit.end));
        setter.call(input, prev.slice(0, start) + a.edit.insert + prev.slice(end));
        input._valueTracker?.setValue?.(prev);
        const caret = start + a.edit.insert.length;
        input.setSelectionRange(caret, caret);
        input.dispatchEvent(new w.InputEvent("input", { bubbles: true }));
        input.dispatchEvent(new w.KeyboardEvent("keyup", { key: "Unidentified", keyCode: 229, bubbles: true }));
      } else if (a.input !== undefined) {
        const prev = input.value;
        setter.call(input, a.input);
        input._valueTracker?.setValue?.(prev);
        input.dispatchEvent(new w.Event("input", { bubbles: true }));
      } else if (a.paste !== undefined) {
        const ev = new w.Event("paste", { bubbles: true, cancelable: true });
        Object.defineProperty(ev, "clipboardData", { value: { getData: () => a.paste } });
        input.dispatchEvent(ev);
      } else if (a.clear) {
        el.querySelector("button[aria-label]").dispatchEvent(new w.MouseEvent("click", { bubbles: true, cancelable: true }));
      }
    });
    steps.push({ action: a, display: input.value, emitted: emitted.length > before ? emitted[emitted.length - 1] : null });
  }
  await act(async () => root.unmount());
  el.remove();
  return steps;
}

export async function main(scenarios) {
  // react-dom decide canUseDOM ao ser avaliado: so pode carregar DEPOIS de window existir.
  const R = await import("react");
  React = R.default; act = R.act;
  ({ createRoot } = await import("react-dom/client"));
  ({ SgInputNumber } = await import("${src}/inputs/SgInputNumber"));
  ({ SgInputCurrency } = await import("${src}/inputs/SgInputCurrency"));
  ({ setComponentsI18n } = await import("${src}/i18n"));
  const results = [];
  for (const s of scenarios) {
    const Comp = s.component === "currency" ? SgInputCurrency : SgInputNumber;
    results.push({ ...s, steps: await run(Comp, s.props, s.actions, s.locale) });
  }
  return results;
}
`;

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "sg-num-"));
const bundleFile = path.join(tmp, "driver.cjs");
await esbuild.build({
  stdin: { contents: driver, resolveDir: pkg, loader: "tsx", sourcefile: "driver.tsx" },
  bundle: true, platform: "node", format: "cjs", outfile: bundleFile, external: ["jsdom"], logLevel: "error",
  jsx: "automatic", nodePaths: [path.join(pkg, "node_modules")],
});

// ---------------------------------------------------------------- cenarios
const LOCALES = ["pt-BR", "pt-PT", "en-US", "es", "fr"];
const K = (...ks) => ks.map((key) => ({ key }));
const SEQS = {
  digitos: K("1", "2", "3", "4", "5", "6", "7"),
  decimal_virgula: K("1", ",", "5"),
  decimal_ponto: K("1", ".", "2", "3", "4"),
  negativo: K("-", "5"),
  negativo_duplo: K("-", "-"),
  apagar_inteiro: K("9", "9", "Backspace", "Backspace", "Backspace", "Backspace"),
  apagar_decimal: K(",", "5", "Backspace", "Backspace", "Backspace"),
  zeros: K("0", "0", "5"),
  ignora: K("a", "Enter", "x"),
  colar: [{ paste: "1.234,56" }, { paste: "-0,5" }, { paste: "abc" }, { paste: "12345678.9" }],
  digitar_texto: [{ input: "1234,5" }, { input: "-7" }, { input: "" }],
  limpar: [...K("4", "2"), { clear: true }],
  delete_vazio: K("Delete", "Backspace"),
};

const scenarios = [];
for (const locale of LOCALES) {
  for (const decimals of [2, 0, 3]) {
    for (const allowNegative of [true, false]) {
      for (const emptyValue of ["zero", "null"]) {
        for (const [name, actions] of Object.entries(SEQS)) {
          scenarios.push({ id: `num|${locale}|d${decimals}|neg${allowNegative}|${emptyValue}|${name}`, component: "number", locale, props: { decimals, allowNegative, emptyValueIsNull: emptyValue === "null" }, actions });
        }
      }
    }
  }
  for (const value of ["1234.5", "-0.5", "", "12,5", "1.234.567,891", "abc"]) {
    for (const emptyValue of ["zero", "null"]) {
      scenarios.push({ id: `num|${locale}|inicial=${value}|${emptyValue}`, component: "number", locale, props: { emptyValueIsNull: emptyValue === "null", inputProps: { value } }, actions: K("1") });
    }
  }
}

const CURRENCIES = ["BRL", "USD", "EUR", "JPY", "GBP"];
const CUR_SEQS = { digitos: SEQS.digitos, decimal: SEQS.decimal_virgula, negativo: SEQS.negativo, apagar: SEQS.apagar_inteiro, colar: SEQS.colar, limpar: SEQS.limpar };
for (const locale of LOCALES) {
  for (const currency of CURRENCIES) {
    for (const [name, actions] of Object.entries(CUR_SEQS)) {
      scenarios.push({ id: `cur|${locale}|${currency}|${name}`, component: "currency", locale, props: { currency, locale }, actions });
    }
  }
  for (const currencyDisplay of ["symbol", "narrowSymbol", "code", "name"]) {
    for (const currencySymbolPlacement of ["auto", "prefix", "suffix"]) {
      scenarios.push({ id: `cur|${locale}|BRL|display=${currencyDisplay}|place=${currencySymbolPlacement}`, component: "currency", locale, props: { currency: "BRL", locale, currencyDisplay, currencySymbolPlacement }, actions: SEQS.digitos });
    }
  }
  const extras = [
    ["semSimbolo", { showCurrencySymbol: false }],
    ["semAgrupamento", { useGrouping: false }],
    ["override", { currencySymbolOverride: "pts" }],
    ["decimais0", { decimals: 0 }],
    ["decimais4", { decimals: 4 }],
    ["afixos", { prefixText: "Total", suffixText: "/mes" }],
    ["nulo", { emptyValueIsNull: true }],
    ["semNegativo", { allowNegative: false }],
    ["localeProp", { locale: "de-DE" }],
    ["moedaInvalida", { currency: "XXXX" }],
    ["inicial", { inputProps: { value: "1234.56" } }],
  ];
  for (const [n, p] of extras) {
    scenarios.push({ id: `cur|${locale}|extra=${n}`, component: "currency", locale, props: { currency: "BRL", locale, ...p }, actions: [...SEQS.digitos, ...K("Backspace", "-")] });
  }
}

// Defeito do React (nao comparado no Dart): /d/.test(key) vale para teclas como "F1" (tem um digito no nome).
scenarios.push({ id: "defeito|num|F1", component: "number", locale: "pt-BR", props: {}, actions: K("5", "F1", "F2") });
scenarios.push({ id: "defeito|cur|F1", component: "currency", locale: "pt-BR", props: { currency: "BRL", locale: "pt-BR" }, actions: K("5", "F1") });

// ---------------------------------------------------------------- P233 (F2.T3 e decisao D4 do dono, 2026-12-10)
// Matriz {Number, Currency} x {pt-BR, en-US} x {decimals 2, 0}: ler a prop canonica (ponto decimal, sem milhar),
// colar e autopreencher (regra dos grupos de 3), digitar no fim (teclado fisico e virtual) e editar no meio do
// texto exibido (leitura estrita pelo idioma). Mesmas tabelas dos testes do React (tests/*-p233.test.mjs).
const P233_LOCALES = ["pt-BR", "en-US"];
const p233Comp = {
  number: () => ({}),
  currency: (locale) => ({ currency: locale === "pt-BR" ? "BRL" : "USD", locale }),
};
const mirror = (loc, s) => (loc === "pt-BR" ? s : s.replace(/\./g, "#").replace(/,/g, ".").replace(/#/g, ","));
for (const component of ["number", "currency"]) {
  for (const locale of P233_LOCALES) {
    const base = p233Comp[component](locale);
    for (const decimals of [2, 0]) {
      const tag = `p233|${component}|${locale}|d${decimals}`;
      // ler a prop canonica (number e string; value e defaultValue)
      for (const v of [1.234, 1234.5, 0.5, -1234.5]) {
        for (const raw of [v, String(v)]) {
          for (const how of ["value", "defaultValue"]) {
            scenarios.push({ id: `${tag}|ler|${how}=${JSON.stringify(raw)}`, component, locale, props: { ...base, decimals, inputProps: { [how]: raw } }, actions: [] });
          }
        }
      }
      // colar (evento paste) e autopreencher (troca do texto inteiro)
      const pastes = ["1.234", "1.234.567", "1.234,50", "12.5", "1234.56", "12,5", "-1.234,50"].map((s) => mirror(locale, s));
      for (const text of pastes) {
        scenarios.push({ id: `${tag}|colar=${text}`, component, locale, props: { ...base, decimals }, actions: [{ paste: text }] });
        scenarios.push({ id: `${tag}|autopreencher=${text}`, component, locale, props: { ...base, decimals }, actions: [{ input: text }] });
      }
      // digitar no fim: teclado fisico (key) e virtual (edit no fim)
      for (const seq of ["1234,5", "1234.5", "1234,5⌫"]) {
        const keys = [...seq].map((c) => (c === "⌫" ? "Backspace" : c));
        scenarios.push({ id: `${tag}|digitar=${seq}`, component, locale, props: { ...base, decimals }, actions: K(...keys) });
        scenarios.push({ id: `${tag}|digitarVirtual=${seq}`, component, locale, props: { ...base, decimals }, actions: keys.map((k) => ({ edit: k === "Backspace" ? { start: -1, insert: "" } : { insert: k } })) });
      }
    }
    // editar no meio (D4): [nome, decimals, inicial, edicao virtual, tecla fisica] sobre o texto exibido.
    const EDITS = [
      ["apagar o 2", 0, 1234, { start: 2, end: 3, insert: "" }, { select: [3, 3], key: "Backspace" }],
      ["apagar o 2 (Delete)", 0, 1234, { start: 2, end: 3, insert: "" }, { select: [2, 2], key: "Delete" }],
      ["digitar 9 depois do milhar", 2, 1234.5, { start: 2, end: 2, insert: "9" }, { select: [2, 2], key: "9" }],
      ["selecionar 50 e digitar 7", 2, 2.5, { start: 2, end: 4, insert: "7" }, { select: [2, 4], key: "7" }],
      ["apagar o milhar", 2, 1234.5, { start: 1, end: 2, insert: "" }, { select: [2, 2], key: "Backspace" }],
      ["digitar 0 entre o 3 e o 0", 2, 12.3, { start: 4, end: 4, insert: "0" }, { select: [4, 4], key: "0" }],
      ["menos no meio", 0, 1234, { start: 2, end: 2, insert: "-" }, { select: [2, 2], key: "-" }],
      ["segundo decimal no meio", 2, 1234.5, { start: 3, end: 3, insert: mirror(locale, ",") }, { select: [3, 3], key: mirror(locale, ",") }],
    ];
    for (const [name, decimals, initial, soft, hard] of EDITS) {
      const tag = `p233|${component}|${locale}|d${decimals}|editar=${name}`;
      const props = { ...base, decimals, inputProps: { defaultValue: initial } };
      scenarios.push({ id: `${tag}|virtual`, component, locale, props, actions: [{ edit: soft }] });
      scenarios.push({ id: `${tag}|teclado`, component, locale, props, actions: [hard] });
    }
    // Revisao do P233 (achados do revisor, corrigidos no React): teclas que nao editam nada no cursor e edicao
    // que nao muda o valor. [nome, decimals, inicial, emptyValueIsNull, acoes].
    const NOOPS = [
      ["Backspace na posicao 0", 2, 1234.5, false, [{ select: [0, 0], key: "Backspace" }]],
      ["Delete no fim", 2, 1234.5, false, [{ key: "Delete" }]],
      ["Delete no fim (caret explicito)", 0, 1234, false, [{ select: [5, 5], key: "Delete" }]],
      ["Delete com tudo selecionado", 2, 1234.5, false, [{ select: [0, 99], key: "Delete" }]],
      ["Delete com tudo selecionado (nulo)", 2, 1234.5, true, [{ select: [0, 99], key: "Delete" }]],
      ["Delete no campo vazio (nulo)", 2, "", true, [{ key: "Delete" }]],
    ];
    for (const [name, decimals, initial, emptyValueIsNull, actions] of NOOPS) {
      const props = { ...base, decimals, emptyValueIsNull, inputProps: { defaultValue: initial } };
      scenarios.push({ id: `p233|${component}|${locale}|d${decimals}|tecla=${name}`, component, locale, props, actions });
    }
    // Tecla nao numerica no meio (posicao 3, depois de "1.2"): o valor nao muda, nada e emitido.
    for (const ch of ["a", " ", mirror(locale, ".")]) {
      const tag = `p233|${component}|${locale}|d2|semEmissao=${JSON.stringify(ch)}`;
      const props = { ...base, decimals: 2, inputProps: { defaultValue: 1234.5 } };
      scenarios.push({ id: `${tag}|virtual`, component, locale, props, actions: [{ edit: { start: 3, end: 3, insert: ch } }] });
      scenarios.push({ id: `${tag}|teclado`, component, locale, props, actions: [{ select: [3, 3], key: ch }] });
    }
    // "_" no meio (ou sobre um trecho selecionado que nao e o texto todo) vai para a maquina de teclas e troca o
    // sinal; nao entra no texto e nao apaga a selecao; allowNegative=false nao faz nada (decisao do dono,
    // 2026-12-11: "volta a trocar o sinal como antes"). O "-" no meio segue a D4 (entra no texto, torna negativo).
    for (const initial of [1234.5, -1234.5]) {
      for (const allowNegative of [true, false]) {
        const props = { ...base, decimals: 2, allowNegative, inputProps: { defaultValue: initial } };
        const tag = `p233|${component}|${locale}|d2|sublinhadoNoMeio|inicial=${initial}|neg${allowNegative}`;
        const at = initial < 0 && allowNegative ? 4 : 3;
        scenarios.push({ id: `${tag}|virtual`, component, locale, props, actions: [{ edit: { start: at, end: at, insert: "_" } }] });
        scenarios.push({ id: `${tag}|teclado`, component, locale, props, actions: [{ select: [at, at], key: "_" }] });
        scenarios.push({ id: `${tag}|duas vezes|teclado`, component, locale, props, actions: [{ select: [at, at], key: "_" }, { select: [at, at], key: "_" }] });
        scenarios.push({ id: `${tag}|selecao|virtual`, component, locale, props, actions: [{ edit: { start: at - 1, end: at + 2, insert: "_" } }] });
        scenarios.push({ id: `${tag}|selecao|teclado`, component, locale, props, actions: [{ select: [at - 1, at + 2], key: "_" }] });
        scenarios.push({ id: `${tag}|menos|teclado`, component, locale, props, actions: [{ select: [at, at], key: "-" }] });
      }
    }
    // -0 e diferente de 0 (comparacao pelo valor canonico): "-" no meio do zero emite.
    {
      const props = { ...base, decimals: 2, inputProps: { defaultValue: 0 } };
      const tag = `p233|${component}|${locale}|d2|menosNoMeioDoZero`;
      scenarios.push({ id: `${tag}|virtual`, component, locale, props, actions: [{ edit: { start: 1, end: 1, insert: "-" } }] });
      scenarios.push({ id: `${tag}|teclado`, component, locale, props, actions: [{ select: [1, 1], key: "-" }] });
    }
  }
}

const require = (await import("node:module")).createRequire(import.meta.url);
process.env.NODE_PATH = path.join(pkg, "node_modules");
require("node:module").Module._initPaths();
const { main } = require(bundleFile);
const results = await main(scenarios);

const pj = JSON.parse(fs.readFileSync(path.join(pkg, "package.json"), "utf8"));
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, JSON.stringify({ fonte: "SgInputNumber/SgInputCurrency do React (src, jsdom)", versaoReact: pj.version, node: process.version, scenarios: results }, null, 0) + "\n");
console.log(`vetores: ${results.length} cenarios, ${results.reduce((a, r) => a + r.steps.length, 0)} passos -> ${out}`);
process.exit(0);
