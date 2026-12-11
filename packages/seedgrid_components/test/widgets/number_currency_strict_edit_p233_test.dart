// P233.F2.T3, decisao P233.D4 do dono (2026-12-10), a mesma do React: edicao sobre o texto EXIBIDO pelo
// proprio campo (1 caractere inserido ou apagado, ou um trecho trocado por no maximo 1 caractere, fora da
// tecla no fim) e lida ESTRITAMENTE pelo idioma: o separador de milhar do idioma e sempre milhar (some) e o
// decimal do idioma e sempre decimal. Colar/autopreencher (mais de 1 caractere) segue a regra dos grupos de 3.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seedgrid_components/seedgrid_components.dart';
import 'package:seedgrid_components/src/inputs/number/number_state.dart';

Widget host(Widget child) => MaterialApp(
  theme: SgTheme.fromInput(defaultSeedTheme, Brightness.light).toThemeData(),
  home: Scaffold(
    body: Center(child: SizedBox(width: 400, child: child)),
  ),
);

Finder field() => find.byKey(const ValueKey('input-x'));
String shown(WidgetTester t) => t.widget<TextField>(field()).controller!.text;

Widget build(
  String comp,
  int decimals,
  Object initialValue,
  ValueChanged<num?> onChange,
) => comp == 'Number'
    ? SgInputNumber(
        id: 'x',
        decimals: decimals,
        initialValue: initialValue,
        onChange: onChange,
      )
    : SgInputCurrency(
        id: 'x',
        decimals: decimals,
        initialValue: initialValue,
        onChange: onChange,
      );

/// Texto em pt-BR -> mesmo texto no idioma (troca `.` e `,`).
String inLocale(String loc, String ptBr) => loc == 'pt-BR'
    ? ptBr
    : ptBr.replaceAll('.', '#').replaceAll(',', '.').replaceAll('#', ',');

void main() {
  // Comportamentos da leitura estrita iguais aos do React (P233.D4).
  group('leitura estrita (pt-BR / en-US)', () {
    SgNumberState pt(String s) =>
        normalizeTextStrictInLocale(s, 2, true, decimalSep: ',', groupSep: '.');
    test('dois decimais: vale o ultimo (virgula no meio de 1.234,50)', () {
      expect(pt('1.2,34,50'), pt('1234,50'));
    });
    test('- no meio torna negativo, sem alternar', () {
      expect(pt('1.2-34,50').negative, isTrue);
      expect(pt('-1.2-34,50').negative, isTrue);
    });
    test('so digitos e o decimal do idioma', () {
      expect(
        normalizeTextStrictInLocale(
          '1,234.50',
          2,
          true,
          decimalSep: '.',
          groupSep: ',',
        ),
        pt('1234,50'),
      );
    });
  });

  tearDown(() {
    resetComponentsI18n();
    setComponentsI18n(const SgComponentsI18nInput(locale: 'pt-BR'));
  });

  // (caso, decimals, valor inicial, exibido antes, texto editado, caret depois da edicao, exibido depois, valor)
  // Textos em pt-BR; no en-US os separadores sao espelhados.
  final cases = <(String, int, Object, String, String, int, String, num)>[
    ('apagar o 2', 0, 1234, '1.234', '1.34', 2, '134', 134),
    (
      'digitar 9 depois de "1."',
      2,
      1234.5,
      '1.234,50',
      '1.9234,50',
      3,
      '19.234,50',
      19234.5,
    ),
    ('trocar "50" por "7"', 2, 2.5, '2,50', '2,7', 3, '2,70', 2.7),
    // ambiguo pela diferenca ("0" no fim ou no meio): o caret no meio diz que e edicao, nao tecla no fim
    ('digitar 0 entre o 3 e o 0', 2, 12.3, '12,30', '12,300', 5, '12,30', 12.3),
    (
      'apagar o separador de milhar',
      2,
      1234.5,
      '1.234,50',
      '1234,50',
      1,
      '1.234,50',
      1234.5,
    ),
  ];

  for (final comp in ['Number', 'Currency']) {
    for (final loc in ['pt-BR', 'en-US']) {
      for (final (caso, dec, init, before, edited, caret, after, value)
          in cases) {
        testWidgets(
          '$comp $loc decimals $dec | ${inLocale(loc, before)}: $caso -> ${inLocale(loc, after)}',
          (t) async {
            setComponentsI18n(SgComponentsI18nInput(locale: loc));
            final out = <num?>[];
            await t.pumpWidget(host(build(comp, dec, init, out.add)));
            expect(shown(t), inLocale(loc, before));
            await t.showKeyboard(field());
            t.testTextInput.updateEditingValue(
              TextEditingValue(
                text: inLocale(loc, edited),
                selection: TextSelection.collapsed(offset: caret),
              ),
            );
            await t.pump();
            expect(shown(t), inLocale(loc, after));
            // Edicao que nao muda o valor (apagar o milhar, "0" a mais que nao cabe) nao emite nada, como no
            // React (revisao do P233); a que muda emite uma vez.
            expect(out, init == value ? isEmpty : [value]);
            expect(
              t.widget<TextField>(field()).controller!.selection,
              TextSelection.collapsed(offset: shown(t).length),
            );
          },
        );
      }
    }
  }

  // Revisao do P233 (achados do revisor, corrigidos no React): edicao no meio que nao muda o valor canonico
  // nao grava, nao emite (onChange do campo e do formulario) e nao marca o campo como interagido.
  for (final comp in ['Number', 'Currency']) {
    for (final loc in ['pt-BR', 'en-US']) {
      // (caso, texto editado em pt-BR, caret)
      final noops = <(String, String, int)>[
        ('"a" no meio', '1.2a34,50', 4),
        ('espaco no meio', '1.2 34,50', 4),
        ('milhar do idioma no meio', '1.2.34,50', 4),
        ('apagar o milhar', '1234,50', 1),
      ];
      for (final (caso, edited, caret) in noops) {
        testWidgets('$comp $loc | 1.234,50: $caso nao emite nem marca', (
          t,
        ) async {
          setComponentsI18n(SgComponentsI18nInput(locale: loc));
          final out = <num?>[];
          final form = SgFormController(defaultValues: {'v': 1234.5});
          var notified = 0;
          form.addListener(() => notified++);
          var validated = 0;

          await t.pumpWidget(
            host(
              Column(
                children: [
                  comp == 'Number'
                      ? SgInputNumber(
                          id: 'x',
                          name: 'v',
                          control: form,
                          validateOnBlur: false,
                          onValidation: (_) => validated++,
                          onChange: out.add,
                        )
                      : SgInputCurrency(
                          id: 'x',
                          name: 'v',
                          control: form,
                          validateOnBlur: false,
                          onValidation: (_) => validated++,
                          onChange: out.add,
                        ),
                  const TextField(key: ValueKey('outro')),
                ],
              ),
            ),
          );
          await t.pump();
          expect(shown(t), inLocale(loc, '1.234,50'));
          final notifiedBefore = notified;
          await t.showKeyboard(field());
          t.testTextInput.updateEditingValue(
            TextEditingValue(
              text: inLocale(loc, edited),
              selection: TextSelection.collapsed(offset: caret),
            ),
          );
          await t.pump();
          expect(shown(t), inLocale(loc, '1.234,50'));
          expect(out, isEmpty, reason: 'onChange do campo');
          expect(notified, notifiedBefore, reason: 'onChange do formulario');
          expect(form.getValue('v'), 1234.5);
          expect(form.isDirty, isFalse);
          // Sem interacao, a perda de foco com validateOnBlur=false nao valida.
          await t.tap(find.byKey(const ValueKey('outro')));
          await t.pump();
          expect(validated, 0, reason: 'campo marcado como interagido');
        });
      }
      testWidgets(
        '$comp $loc | -0 e diferente de 0: "-" no meio do zero emite',
        (t) async {
          setComponentsI18n(SgComponentsI18nInput(locale: loc));
          final out = <num?>[];
          await t.pumpWidget(host(build(comp, 2, 0, out.add)));
          expect(shown(t), inLocale(loc, '0,00'));
          await t.showKeyboard(field());
          t.testTextInput.updateEditingValue(
            TextEditingValue(
              text: inLocale(loc, '0-,00'),
              selection: const TextSelection.collapsed(offset: 2),
            ),
          );
          await t.pump();
          expect(shown(t), inLocale(loc, '-0,00'));
          expect(out, hasLength(1));
        },
      );
    }
  }

  // "_" no meio ou sobre um trecho selecionado (que nao e o texto todo): troca o sinal pela maquina de teclas,
  // nao entra no texto e nao apaga o trecho; allowNegative=false nao faz nada (decisao do dono, 2026-12-11).
  for (final comp in ['Number', 'Currency']) {
    for (final loc in ['pt-BR', 'en-US']) {
      Widget sub(bool allowNegative, List<num?> out) => comp == 'Number'
          ? SgInputNumber(
              id: 'x',
              decimals: 2,
              allowNegative: allowNegative,
              initialValue: 1234.5,
              onChange: out.add,
            )
          : SgInputCurrency(
              id: 'x',
              decimals: 2,
              allowNegative: allowNegative,
              initialValue: 1234.5,
              onChange: out.add,
            );
      Future<void> edit(WidgetTester t, String ptBr, int caret) async {
        t.testTextInput.updateEditingValue(
          TextEditingValue(
            text: inLocale(loc, ptBr),
            selection: TextSelection.collapsed(offset: caret),
          ),
        );
        await t.pump();
      }

      testWidgets('$comp $loc | "_" no meio troca o sinal; o segundo volta', (
        t,
      ) async {
        setComponentsI18n(SgComponentsI18nInput(locale: loc));
        final out = <num?>[];
        await t.pumpWidget(host(sub(true, out)));
        await t.showKeyboard(field());
        await edit(t, '1.2_34,50', 4);
        expect(shown(t), inLocale(loc, '-1.234,50'));
        expect(out, [-1234.5]);
        await edit(t, '-1.2_34,50', 5);
        expect(shown(t), inLocale(loc, '1.234,50'));
        expect(out, [-1234.5, 1234.5]);
      });
      testWidgets(
        '$comp $loc | "_" sobre um trecho selecionado nao apaga o trecho',
        (t) async {
          setComponentsI18n(SgComponentsI18nInput(locale: loc));
          final out = <num?>[];
          await t.pumpWidget(host(sub(true, out)));
          await t.showKeyboard(field());
          // "1.234,50" com ".23" selecionado e trocado por "_"
          await edit(t, '1_4,50', 2);
          expect(shown(t), inLocale(loc, '-1.234,50'));
          expect(out, [-1234.5]);
        },
      );
      testWidgets(
        '$comp $loc | "_" no meio com allowNegative=false nao faz nada',
        (t) async {
          setComponentsI18n(SgComponentsI18nInput(locale: loc));
          final out = <num?>[];
          await t.pumpWidget(host(sub(false, out)));
          await t.showKeyboard(field());
          await edit(t, '1.2_34,50', 4);
          expect(shown(t), inLocale(loc, '1.234,50'));
          expect(out, isEmpty);
        },
      );
    }
  }
}
