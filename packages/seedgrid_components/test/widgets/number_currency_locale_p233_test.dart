// P233.F2.T3: SgInputNumber e SgInputCurrency corretos ao LER o valor, ao COLAR e ao DIGITAR, em pt-BR e en-US.
//
// Regras decididas pelo dono (2026-12-10), as mesmas do React:
// - colar, autopreencher e troca do texto inteiro: com os dois separadores, o ultimo e o decimal; so com o
//   separador decimal do idioma, ele e o decimal; so com o separador de milhar do idioma, e milhar quando todo
//   grupo depois da primeira ocorrencia tem exatamente 3 digitos, senao e decimal. Com decimals 0 a parte
//   decimal e descartada.
// - ler o valor canonico (initialValue/value/controller): o ponto e sempre decimal e nao ha milhar.
// - digitar: sem mudanca.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seedgrid_components/seedgrid_components.dart';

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
  int decimals, {
  Object? initialValue,
  ValueChanged<num?>? onChange,
}) => comp == 'Number'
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
  tearDown(() {
    resetComponentsI18n();
    setComponentsI18n(const SgComponentsI18nInput(locale: 'pt-BR'));
  });

  for (final comp in ['Number', 'Currency']) {
    for (final loc in ['pt-BR', 'en-US']) {
      for (final dec in [0, 2]) {
        final tag = '$comp $loc decimals $dec';

        // ---------------- ler (valor canonico) ----------------
        // (valor, exibido em pt-BR com 2 casas, com 0 casas, numero emitido com 2, com 0)
        for (final (raw, d2, d0) in [
          ('1.234', '1,23', '1'),
          ('1234.5', '1.234,50', '1.234'),
          ('-12.5', '-12,50', '-12'),
          (1234.5, '1.234,50', '1.234'),
          (1.234, '1,23', '1'),
        ]) {
          testWidgets('$tag | ler ${raw is String ? "'$raw'" : raw}', (
            t,
          ) async {
            setComponentsI18n(SgComponentsI18nInput(locale: loc));
            await t.pumpWidget(host(build(comp, dec, initialValue: raw)));
            expect(shown(t), inLocale(loc, dec == 2 ? d2 : d0));
          });
        }

        // ---------------- colar (campo vazio, texto colado) e troca do texto inteiro ----------------
        // Casos escritos em pt-BR; no en-US os separadores sao espelhados. (colado, exibido 2 casas, 0 casas, valor 2, valor 0)
        for (final (txt, d2, d0, v2, v0) in [
          ('1.234', '1.234,00', '1.234', 1234, 1234),
          ('1.234.567', '1.234.567,00', '1.234.567', 1234567, 1234567),
          ('1.234,50', '1.234,50', '1.234', 1234.5, 1234),
          ('12.5', '12,50', '12', 12.5, 12),
          ('1234.56', '1.234,56', '1.234', 1234.56, 1234),
          ('12,5', '12,50', '12', 12.5, 12),
          ('1,234', '1,23', '1', 1.23, 1),
          ('1.234.56', '1.234,56', '1.234', 1234.56, 1234),
        ]) {
          final pasted = inLocale(loc, txt);
          for (final mode in ['colar', 'trocar']) {
            testWidgets('$tag | $mode "$pasted"', (t) async {
              setComponentsI18n(SgComponentsI18nInput(locale: loc));
              final out = <num?>[];
              await t.pumpWidget(
                host(
                  build(
                    comp,
                    dec,
                    initialValue: mode == 'colar' ? null : '9.5',
                    onChange: out.add,
                  ),
                ),
              );
              await t.showKeyboard(field());
              if (mode == 'colar') {
                // colar no fim do campo vazio: so ha texto inserido
                await t.enterText(field(), shown(t) + pasted);
              } else {
                // Ctrl+A + Ctrl+V / autopreenchimento: o texto inteiro e trocado
                await t.enterText(field(), pasted);
              }
              expect(shown(t), inLocale(loc, dec == 2 ? d2 : d0));
              expect(out.last, dec == 2 ? v2 : v0);
            });
          }
        }

        // ---------------- digitar ----------------
        for (final sepKey in ['.', ',']) {
          testWidgets('$tag | digitar 1234${sepKey}5 e Backspace', (t) async {
            setComponentsI18n(SgComponentsI18nInput(locale: loc));
            final out = <num?>[];
            await t.pumpWidget(host(build(comp, dec, onChange: out.add)));
            await t.showKeyboard(field());
            for (final k in '1234${sepKey}5'.split('')) {
              await t.enterText(field(), shown(t) + k);
            }
            expect(shown(t), inLocale(loc, dec == 2 ? '1.234,50' : '12.345'));
            expect(out.last, dec == 2 ? 1234.5 : 12345);
            final cur = shown(t);
            await t.enterText(field(), cur.substring(0, cur.length - 1));
            // Backspace tira o ultimo digito digitado (com 2 casas o 5; com 0 casas o 5 da parte inteira)
            expect(shown(t), inLocale(loc, dec == 2 ? '1.234,00' : '1.234'));
            expect(out.last, 1234);
          });
        }
      }
    }
  }
}
