// Paridade com o React: cada cenario de number_vectors/vectors.json foi executado pelo componente
// REAL do React num jsdom (tecla por tecla). Aqui o mesmo cenario roda no widget Flutter e o campo
// (display), o valor emitido em onChange e os afixos precisam ser iguais.
// Regerar: node test/widgets/number_vectors/generate.mjs <pacote react>.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seedgrid_components/seedgrid_components.dart';
import 'package:seedgrid_components/src/inputs/number/numeric_field.dart';
import 'package:seedgrid_theme/seedgrid_theme.dart';

Widget host(Widget child) => MaterialApp(
  theme: SgTheme.fromInput(defaultSeedTheme, Brightness.light).toThemeData(),
  home: Scaffold(
    body: Center(child: SizedBox(width: 400, child: child)),
  ),
);

SgInputCurrencyCurrencyDisplay? _display(Object? v) =>
    v == null ? null : SgInputCurrencyCurrencyDisplay.fromValue(v as String);

Widget buildScenario(Map<String, dynamic> s, List<num?> emitted) {
  final p = (s['props'] as Map<String, dynamic>);
  final initial = (p['inputProps'] as Map<String, dynamic>?)?['value'];
  // inputProps.defaultValue do React = initialValue do Flutter (P233).
  final initialValue =
      (p['inputProps'] as Map<String, dynamic>?)?['defaultValue'];
  if (s['component'] == 'number') {
    return SgInputNumber(
      id: 'x',
      decimals: p['decimals'] as int?,
      allowNegative: p['allowNegative'] as bool?,
      emptyValueIsNull: p['emptyValueIsNull'] as bool?,
      initialValue: initialValue,
      value: initial,
      onChange: emitted.add,
    );
  }
  return SgInputCurrency(
    id: 'x',
    currency: p['currency'] as String?,
    locale: p['locale'] as String?,
    currencyDisplay: _display(p['currencyDisplay']),
    currencySymbolPlacement: p['currencySymbolPlacement'] == null
        ? null
        : SgInputCurrencyCurrencySymbolPlacement.fromValue(
            p['currencySymbolPlacement'] as String,
          ),
    currencySymbolOverride: p['currencySymbolOverride'] as String?,
    showCurrencySymbol: p['showCurrencySymbol'] as bool?,
    useGrouping: p['useGrouping'] as bool?,
    decimals: p['decimals'] as int?,
    prefixText: p['prefixText'] as String?,
    suffixText: p['suffixText'] as String?,
    emptyValueIsNull: p['emptyValueIsNull'] as bool?,
    allowNegative: p['allowNegative'] as bool?,
    initialValue: initialValue,
    value: initial,
    onChange: emitted.add,
  );
}

/// Posicao do gerador ({edit: {start, end}}): ausente = fim do texto; negativa conta do fim (como slice do JS).
int _pos(Object? p, int len) {
  if (p == null) return len;
  final n = p as int;
  return n < 0 ? (len + n).clamp(0, len) : n.clamp(0, len);
}

/// Texto e caret que a tecla fisica produz com o caret no meio ou um trecho selecionado (P233.D4), como o
/// `textAfterKey` do React. No Flutter o teclado fisico chega ao campo como a mesma troca de texto.
TextEditingValue? _keyOverSelection(String text, List sel, String key) {
  final start = (sel[0] as int).clamp(0, text.length);
  final end = (sel[1] as int).clamp(start, text.length);
  if (key == 'Backspace' || key == 'Delete') {
    if (start != end) {
      return TextEditingValue(
        text: text.substring(0, start) + text.substring(end),
        selection: TextSelection.collapsed(offset: start),
      );
    }
    if (key == 'Backspace') {
      if (start == 0) return null;
      return TextEditingValue(
        text: text.substring(0, start - 1) + text.substring(start),
        selection: TextSelection.collapsed(offset: start - 1),
      );
    }
    if (start >= text.length) return null;
    return TextEditingValue(
      text: text.substring(0, start) + text.substring(start + 1),
      selection: TextSelection.collapsed(offset: start),
    );
  }
  return TextEditingValue(
    text: text.substring(0, start) + key + text.substring(end),
    selection: TextSelection.collapsed(offset: start + key.length),
  );
}

/// Poe o caret/selecao [sel] sem mudar o texto e manda a tecla fisica [key] (Backspace ou Delete).
Future<void> _realKeyAt(
  WidgetTester t,
  String text,
  List sel,
  String key,
) async {
  final start = (sel[0] as int).clamp(0, text.length);
  final end = (sel[1] as int).clamp(start, text.length);
  t.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: start, extentOffset: end),
    ),
  );
  await t.pump();
  await t.sendKeyEvent(
    key == 'Delete' ? LogicalKeyboardKey.delete : LogicalKeyboardKey.backspace,
  );
  await t.pump();
}

void main() {
  final doc =
      jsonDecode(
            File('test/widgets/number_vectors/vectors.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final scenarios = (doc['scenarios'] as List).cast<Map<String, dynamic>>();

  // Passos que o React trata por um caminho que o teclado do Flutter nao tem (documentado no relatorio):
  //  - {input: ''}: `handleChange` com texto vazio (programatico); no Flutter, apagar tudo e Backspace.
  //  - 'Enter' e outras teclas nao imprimiveis: nao produzem texto, logo nao chegam ao campo.
  bool comparable(Object? action) {
    if (action is Map && action['input'] == '') return false;
    if (action is Map &&
        action['key'] is String &&
        (action['key'] as String).length > 1 &&
        action['key'] != 'Backspace' &&
        action['key'] != 'Delete') {
      return false;
    }
    return true;
  }

  setUp(resetComponentsI18n);

  testWidgets(
    '${scenarios.length} cenarios do React (digitar, colar, apagar, limpar, locales, moedas) batem',
    (t) async {
      final failures = <String>[];
      var steps = 0;
      for (final s in scenarios) {
        setComponentsI18n(SgComponentsI18nInput(locale: s['locale'] as String));
        final emitted = <num?>[];
        await t.pumpWidget(
          const SizedBox(),
        ); // desmonta o cenario anterior: o State nao pode vazar
        await t.pumpWidget(host(buildScenario(s, emitted)));
        final field = find.byKey(const ValueKey('input-x'));
        final recorded = (s['steps'] as List).cast<Map<String, dynamic>>();
        String shown() => t.widget<TextField>(field).controller!.text;
        String where(int i) => '${s['id']} passo $i';

        // inicial
        if (shown() != recorded[0]['display']) {
          failures.add(
            '${where(0)}: display "${shown()}" != "${recorded[0]['display']}"',
          );
        }
        final fieldState = t.state<NumericFieldState>(
          find.byType(NumericField),
        );
        if (fieldState.c.prefixText != recorded[0]['prefix']) {
          failures.add(
            '${where(0)}: prefixo "${fieldState.c.prefixText}" != "${recorded[0]['prefix']}"',
          );
        }
        if (fieldState.c.suffixText != recorded[0]['suffix']) {
          failures.add(
            '${where(0)}: sufixo "${fieldState.c.suffixText}" != "${recorded[0]['suffix']}"',
          );
        }

        await t.showKeyboard(field);
        final actions = (s['steps'] as List)
            .skip(1)
            .map((e) => (e as Map<String, dynamic>)['action'])
            .toList();
        for (var i = 0; i < actions.length; i++) {
          final a = actions[i] as Map<String, dynamic>;
          final rec = recorded[i + 1];
          if (!comparable(a)) continue;
          final before = emitted.length;
          if (a['key'] != null && a['select'] != null) {
            // P233.D4: teclado fisico com o caret no meio ou trecho selecionado.
            final v = _keyOverSelection(
              shown(),
              a['select'] as List,
              a['key'] as String,
            );
            if (v != null) {
              t.testTextInput.updateEditingValue(v);
              await t.pump();
            } else {
              // A tecla nao edita nada no cursor (Backspace na posicao 0, Delete no fim): poe o caret e manda a
              // tecla fisica de verdade; o Flutter nao muda o texto e o campo nao pode emitir nada.
              await _realKeyAt(
                t,
                shown(),
                a['select'] as List,
                a['key'] as String,
              );
            }
          } else if (a['edit'] != null) {
            // P233: teclado virtual/IME, o trecho [start, end) vira insert, caret depois da edicao.
            final e = a['edit'] as Map<String, dynamic>;
            final cur = shown();
            final start = _pos(e['start'], cur.length);
            final end = _pos(e['end'], cur.length).clamp(start, cur.length);
            final insert = e['insert'] as String;
            t.testTextInput.updateEditingValue(
              TextEditingValue(
                text: cur.substring(0, start) + insert + cur.substring(end),
                selection: TextSelection.collapsed(
                  offset: start + insert.length,
                ),
              ),
            );
            await t.pump();
          } else if (a['key'] != null) {
            final k = a['key'] as String;
            final cur = shown();
            if (k == 'Delete') {
              // Delete com o caret no fim (onde o campo sempre o deixa): nao e Backspace. Campo nao vazio: a tecla
              // fisica nao apaga nada. Campo vazio: no React segue para a maquina de teclas, que so troca para zero
              // com emptyValue=zero (e nesse caso o campo nunca fica vazio).
              await _realKeyAt(t, cur, [cur.length, cur.length], k);
            } else if (k == 'Backspace') {
              if (cur.isEmpty) {
                // React com campo vazio: so troca para zero se emptyValue=zero (campo nunca fica vazio nesse caso)
              } else {
                await t.enterText(field, cur.substring(0, cur.length - 1));
              }
            } else {
              await t.enterText(field, cur + k);
            }
          } else if (a['input'] != null) {
            await t.enterText(field, a['input'] as String);
          } else if (a['paste'] != null) {
            await t.enterText(field, shown() + (a['paste'] as String));
          } else if (a['clear'] == true) {
            await t.tap(find.byKey(const ValueKey('clear-x')));
            await t.pump();
          }
          steps++;
          final gotEmitted = emitted.length > before ? emitted.last : null;
          if (shown() != rec['display']) {
            failures.add(
              '${where(i + 1)} ${jsonEncode(a)}: display "${shown()}" != "${rec['display']}"',
            );
          }
          if (gotEmitted != rec['emitted']) {
            failures.add(
              '${where(i + 1)} ${jsonEncode(a)}: emitido "$gotEmitted" != "${rec['emitted']}"',
            );
          }
        }
      }
      expect(
        steps,
        greaterThan(4000),
        reason: 'o teste precisa comparar milhares de passos de verdade',
      );
      expect(
        failures,
        isEmpty,
        reason:
            '${failures.length} divergencias em $steps passos; primeiras:\n${failures.take(25).join('\n')}',
      );
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
