import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zapbairro/busca_voz.dart';

class _Falso implements ReconhecedorVoz {
  FalhaVoz? aoPreparar;
  late void Function(String, bool) ouviu;
  late void Function(FalhaVoz?) terminou;
  bool cancelado = false;

  @override
  Future<FalhaVoz?> preparar() async => aoPreparar;

  @override
  Future<void> ouvir({
    required void Function(String texto, bool fim) aoOuvir,
    required void Function(FalhaVoz? falha) aoTerminar,
  }) async {
    ouviu = aoOuvir;
    terminou = aoTerminar;
  }

  @override
  Future<void> cancelar() async => cancelado = true;
}

void main() {
  late _Falso voz;
  late List<String> falas;

  Future<void> abrir(WidgetTester t) async {
    voz = _Falso();
    falas = [];
    ReconhecedorVoz.atual = voz;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(
            decoration: InputDecoration(
              suffixIcon: BotaoVoz(aoFalar: falas.add),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tocar(WidgetTester t) async {
    await t.tap(find.byTooltip('Pesquisar por voz'));
    await t.pumpAndSettle();
  }

  testWidgets('fala entendida vira o texto da busca', (t) async {
    await abrir(t);
    await tocar(t);
    expect(find.text('Estou ouvindo...'), findsOneWidget);
    voz.ouviu('advo', false);
    await t.pump();
    expect(find.text('advo'), findsOneWidget);
    voz.ouviu('advogado', true);
    await t.pumpAndSettle();
    expect(falas, ['advogado']);
    expect(find.text('Estou ouvindo...'), findsNothing);
  });

  testWidgets('fim sem texto final usa o que já ouviu', (t) async {
    await abrir(t);
    await tocar(t);
    voz.ouviu('pizza', false);
    voz.terminou(null);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(falas, ['pizza']);
  });

  testWidgets('silêncio avisa que não entendeu', (t) async {
    await abrir(t);
    await tocar(t);
    voz.terminou(FalhaVoz.naoEntendeu);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(falas, isEmpty);
    expect(find.textContaining('Não deu para entender'), findsOneWidget);
  });

  testWidgets('microfone negado e aparelho sem suporte têm aviso', (t) async {
    await abrir(t);
    voz.aoPreparar = FalhaVoz.negado;
    await tocar(t);
    expect(find.textContaining('não está liberado'), findsOneWidget);
    expect(find.text('Configurações'), findsOneWidget);

    voz.aoPreparar = FalhaVoz.semSuporte;
    await tocar(t);
    expect(find.textContaining('não oferece pesquisa por voz'), findsOneWidget);
  });

  testWidgets('cancelar não busca nada e solta o microfone', (t) async {
    await abrir(t);
    await tocar(t);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(falas, isEmpty);
    expect(voz.cancelado, isTrue);
  });

  test('códigos de erro do aparelho', () {
    expect(falhaDoErro('error_permission'), FalhaVoz.negado);
    expect(falhaDoErro('error_network'), FalhaVoz.semRede);
    expect(falhaDoErro('error_no_match'), FalhaVoz.naoEntendeu);
    expect(falhaDoErro('error_language_unavailable'), FalhaVoz.semSuporte);
  });
}
