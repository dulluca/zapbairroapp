import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zapbairro/versao_app.dart';

const _json = '''
{
  "android": {"versao": "1.3.0", "build": 13, "minima": 11,
              "loja": "https://play.google.com/store/apps/details?id=com.zapbairro.app"},
  "ios": {"versao": "1.3.0", "build": 13, "minima": 0, "loja": ""},
  "titulo": "Nova versão do ZapBairro",
  "mensagem": "Agora dá para cadastrar o seu negócio."
}
''';

void main() {
  group('lerInfoVersao', () {
    test('lê o bloco da plataforma e os textos da raiz', () {
      final info = lerInfoVersao(_json, 'android')!;
      expect(info.versao, '1.3.0');
      expect(info.build, 13);
      expect(info.minima, 11);
      expect(info.loja!.queryParameters['id'], 'com.zapbairro.app');
      expect(info.titulo, 'Nova versão do ZapBairro');
      expect(info.mensagem, 'Agora dá para cadastrar o seu negócio.');
    });

    test('iOS sem link da loja fica sem loja', () {
      expect(lerInfoVersao(_json, 'ios')!.loja, isNull);
    });

    test('números como texto também valem', () {
      final info = lerInfoVersao(
        '{"android": {"build": "14", "minima": "12", "loja": "https://x.com"}}',
        'android',
      )!;
      expect(info.build, 14);
      expect(info.minima, 12);
    });

    test('link que não é de loja é ignorado', () {
      final info = lerInfoVersao(
        '{"android": {"build": 14, "loja": "javascript:alert(1)"}}',
        'android',
      )!;
      expect(info.loja, isNull);
    });

    test('arquivo quebrado ou sem a plataforma devolve null', () {
      expect(lerInfoVersao('<html>404</html>', 'android'), isNull);
      expect(lerInfoVersao('[]', 'android'), isNull);
      expect(lerInfoVersao('{"ios": {}}', 'android'), isNull);
    });
  });

  group('decidirAviso', () {
    final info = lerInfoVersao(_json, 'android')!;

    test('build atual ou mais nova: nada', () {
      expect(decidirAviso(buildInstalada: 13, info: info), TipoAviso.nenhum);
      expect(decidirAviso(buildInstalada: 20, info: info), TipoAviso.nenhum);
    });

    test('abaixo da última: opcional', () {
      expect(decidirAviso(buildInstalada: 12, info: info), TipoAviso.opcional);
      expect(decidirAviso(buildInstalada: 11, info: info), TipoAviso.opcional);
    });

    test('abaixo da mínima: obrigatório', () {
      expect(
        decidirAviso(buildInstalada: 10, info: info),
        TipoAviso.obrigatorio,
      );
    });

    test('sem loja ou sem build instalada: nada', () {
      final ios = lerInfoVersao(_json, 'ios')!;
      expect(decidirAviso(buildInstalada: 5, info: ios), TipoAviso.nenhum);
      expect(decidirAviso(buildInstalada: 0, info: info), TipoAviso.nenhum);
    });
  });

  group('deveLembrar', () {
    final agora = DateTime(2026, 11, 11, 10);

    test('nunca adiou: lembra', () {
      expect(
        deveLembrar(
          buildOferecida: 13,
          buildAdiada: null,
          adiadaEm: null,
          agora: agora,
        ),
        isTrue,
      );
    });

    test('adiou a mesma build há pouco: não lembra', () {
      expect(
        deveLembrar(
          buildOferecida: 13,
          buildAdiada: 13,
          adiadaEm: agora.subtract(const Duration(days: 1)),
          agora: agora,
        ),
        isFalse,
      );
    });

    test('passaram os dias: lembra de novo', () {
      expect(
        deveLembrar(
          buildOferecida: 13,
          buildAdiada: 13,
          adiadaEm: agora.subtract(const Duration(days: kDiasEntreLembretes)),
          agora: agora,
        ),
        isTrue,
      );
    });

    test('saiu outra build: lembra na hora', () {
      expect(
        deveLembrar(
          buildOferecida: 14,
          buildAdiada: 13,
          adiadaEm: agora,
          agora: agora,
        ),
        isTrue,
      );
    });
  });

  group('AvisoVersaoNova', () {
    final info = lerInfoVersao(_json, 'android')!;

    Future<void> abrir(WidgetTester tester, TipoAviso tipo) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: tipo == TipoAviso.opcional,
                  builder: (_) => AvisoVersaoNova(info: info, tipo: tipo),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('opcional mostra a mensagem, Atualizar e Agora não', (
      tester,
    ) async {
      await abrir(tester, TipoAviso.opcional);
      expect(find.text('Nova versão do ZapBairro'), findsOneWidget);
      expect(
        find.text('Agora dá para cadastrar o seu negócio.'),
        findsOneWidget,
      );
      expect(find.text('Versão 1.3.0'), findsOneWidget);
      expect(find.text('Atualizar'), findsOneWidget);

      await tester.tap(find.text('Agora não'));
      await tester.pumpAndSettle();
      expect(find.byType(AvisoVersaoNova), findsNothing);
    });

    testWidgets('obrigatório não tem Agora não nem fecha no voltar', (
      tester,
    ) async {
      await abrir(tester, TipoAviso.obrigatorio);
      expect(find.text('Agora não'), findsNothing);
      expect(find.text('Atualizar'), findsOneWidget);
      expect(find.textContaining('não é mais atendida'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AvisoVersaoNova), findsOneWidget);
    });
  });
}
