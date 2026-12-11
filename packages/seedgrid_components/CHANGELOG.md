## Não lançado — 2026-11-17

### Adicionado

* `SgNotificationBell`: ação ao abrir por tipo (P186, paridade com o React). `registerNotificationAction(tipo, SgNotificationAction(label, icon, run))` (devolve a função que desfaz), `unregisterNotificationAction` e `getNotificationAction`; `SgNotification.actionable` (o backend declara que a notificação ainda é abrível); o item só é clicável com `actionable=true` e ação registrada, senão é informativo (o toque só marca como lida) e o sino avisa no console quando falta a ação; prop `actions` por instância (vence o registro); erro do `run` mantém o painel aberto com mensagem legível; `onOpen` vira válvula de escape.

### Alterado

* **BREAKING** — `SgInputNumber` e `SgInputCurrency` perderam `required` e `requiredMessage` (tipos, asterisco no rótulo e validação). Para exigir um valor, use `minValue` e `minValueMessage`.
* **BREAKING** — O zero conta como valor: `minValue` e `maxValue` validam também o `0` (antes o zero era tratado como vazio e pulava os limites). Com `emptyValueIsNull`, o vazio de verdade (`null`) continua sem erro de limite.
* A mensagem padrão de mínimo e máximo usa o separador decimal do idioma (pt-BR `0,01`; en-US `0.01`).
* `Ctrl+A` seguido de dígito substitui o valor; `Backspace` com tudo selecionado apaga tudo.
* `SgInputNumber` e `SgInputCurrency` (P233.F2.T2): a troca do texto inteiro (Ctrl+A + Ctrl+V, autopreenchimento) vale o texto novo mesmo quando ele termina igual ao antigo (`2,50` → `50` dá `50,00`, não mais uma tecla). Uma tecla só insere um caractere no fim ou apaga o último; qualquer outra diferença é troca do texto inteiro (regra "tecla só no fim" do React).
* `SgInputNumber` e `SgInputCurrency` (P233.F2.T3): o texto colado, autopreenchido ou trocado por inteiro é lido no idioma do campo. Com `.` e `,`, o último é o decimal; só com o separador decimal do idioma, ele é o decimal; só com o separador de milhar do idioma, é milhar quando todo grupo depois da primeira ocorrência tem 3 dígitos, senão é decimal. Em pt-BR, `1.234` colado dá `1.234,00` (antes `1,23`) e `12.5` dá `12,50`; em en-US, `1,234` dá `1,234.00`. O valor canônico (`initialValue`, `value`, formulário) não muda: o ponto é sempre decimal (`'1.234'` = 1,234). Digitar não muda.
* `SgInputNumber` e `SgInputCurrency` (P233.D4): a edição sobre o texto exibido (um caractere inserido ou apagado, ou um trecho trocado por no máximo um caractere, fora da tecla no fim) é lida estritamente pelo idioma: o separador de milhar do idioma é sempre milhar e o decimal do idioma é sempre decimal. Em pt-BR, apagar o `2` de `1.234` (sem casas) dá `134` (antes `1`); digitar `9` depois de `1.` em `1.234,50` dá `19.234,50`; trocar `50` por `7` em `2,50` dá `2,70`; em en-US, espelhado. Só os dígitos, o `-` (torna negativo, não alterna) e o decimal do idioma contam; com dois decimais vale o último; com `emptyValueIsNull`, sem dígito vira vazio. A tecla só é "no fim" se o caret está no fim. Colar e autopreencher continuam com a regra dos grupos de 3; digitar no fim não muda.
* `SgInputNumber` e `SgInputCurrency` (revisão do P233): a edição no meio que não muda o valor (apagar o separador de milhar; digitar `a`, espaço ou o separador de milhar do idioma no meio; um `0` que não cabe nas casas) não grava, não chama o `onChange` do campo nem o do formulário e não marca o campo como interagido; a comparação é pelo valor canônico (`-0` é diferente de `0`). O `_` no meio do texto ou sobre um trecho selecionado (que não seja o texto todo) troca o sinal, como antes, sem entrar no texto e sem apagar o trecho; com `allowNegative: false` não faz nada. O `-` no meio continua tornando o número negativo, sem alternar. Delete com o cursor no fim e Backspace com o cursor no início não fazem nada (como no React).
* **BREAKING** — Campos com máscara (`SgInputCPF`, `SgInputCNPJ`, `SgInputCPFCNPJ`, `SgInputPhone`, `SgInputPostalCode`) guardam e entregam sempre o valor mascarado (`529.982.247-25`, `(11) 98765-4321`, `01310-100`), digitado ou posto por código (`setValue`, `reset`, valor inicial). Valor externo maior que a máscara é cortado nela.
* **BREAKING** — `SgInputDateTime`: `valueMode` (`local` padrão, `utc` ou `offset`) e fusos IANA em `timeZone`; antes o `onChange` entregava sempre o instante UTC.
* `SgMultiSelect` e `SgMultiSelectChips`: `requiredMessage` e o erro de obrigatório aparece também fora de formulário, ao perder o foco.
* `SgButton`: `onClick` pode devolver um `Future`; enquanto pendente o botão fica em `loading` automático e cliques são ignorados. `onClick` síncrono segue igual.
* `SgClock` e `SgCalendar`: nova prop `draggable` no topo (`null` = automático, arrasta a partir de 640 px; `true`; `false`), com prioridade sobre `cardProps.draggable`.
* A classe de regras de validação (`rules`) foi removida. A validação usa as props diretas de cada campo (`required`, `requiredMessage`, `minLength`, `validation`...), como no React; `SgFormController.registerField` recebe `required` (mensagem) no lugar de `rules`. Em `SgMultiSelect`, `SgMultiSelectChips` e `SgPeriodSelector`, `required` só acrescenta o asterisco (como no React).
* `disabled` virou `enabled` (padrão `true`, igual ao React), inclusive em itens, nós e opções. `disabled: true` equivale a `enabled: false`.

### Novo

* `SgRealtimeProvider` e `SgNotificationBell` criam sozinhos o cliente do SDK `seedgrid_pulse_subscriber` (`SgPulseSdkConnection`), como o React. O SDK entra por dependência git com tag fixa (`flutter-subscriber-v2.0.0`) até ir ao pub.dev. `connectionFactory` passa a ser um extra opcional (testes, simulação); sem ele o widget não fica mais `unavailable` por falta de cliente. `apiUrl` e `tokenEndpoint` absolutos seguem como exceção de plataforma.
* Botão `danger` (tema escuro) e botão/selo/avatar `info`: texto branco com contraste ≥ 4,5:1 nos dois temas; alerta e link não mudam.
* Selo e avatar `danger` (tema): o texto sobre o vermelho de erro é branco com contraste ≥ 4,5:1 (o vermelho escurece só o necessário); o número do selo do `SgNotificationBell` deixa de sair preto.
* Tema (`seedgrid_theme`): a cor de destaque tem contraste mínimo de 4,5:1 garantido (mesma fórmula do React): texto sobre fundo, texto do contorno, anel de foco; fundo cheio de botão na cor pura da semente.
* Showcase: aviso para girar o aparelho com o celular deitado.
* `SgColorPicker` (somente Flutter, sem equivalente no React): seletor de cor com área em gradiente (saturação e brilho) e barra de matiz, ou três barras (`mode: SgColorPickerMode.sliders`), campo hex, cores predefinidas e `showSgColorPicker`.

## 0.0.1

* TODO: Describe initial release.
