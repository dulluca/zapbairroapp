// O cadastro (celular + CEP) e a folha de escolha do território, numa tela
// estreita de celular: campos, mensagens de erro e a troca do filtro.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zapbairro/telas_territorio.dart';
import 'package:zapbairro/territorio.dart';

void main() {
  const maguari = Territorio(
    id: 'maguari-tenone',
    nome: 'Maguari / Tenoné',
    cidade: 'Belém',
    uf: 'PA',
    ceps: ['66820', '66823'],
  );
  const icoaraci = Territorio(
    id: 'icoaraci',
    nome: 'Icoaraci',
    cidade: 'Belém',
    uf: 'PA',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TerritorioService.territorios.value = const [maguari, icoaraci];
    TerritorioService.escolher(null);
  });

  Future<void> abrir(
    WidgetTester tester,
    Widget Function(BuildContext) tela,
  ) async {
    tester.view.physicalSize = const Size(360, 690);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Builder(builder: tela)),
      ),
    );
  }

  testWidgets('cadastro obrigatório: sem "Agora não" e com erros claros', (
    tester,
  ) async {
    await abrir(
      tester,
      (context) => ElevatedButton(
        onPressed: () => mostrarCadastroMorador(context, obrigatorio: true),
        child: const Text('abrir'),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Celular com DDD'), findsOneWidget);
    expect(find.text('CEP'), findsOneWidget);
    expect(find.text('Agora não'), findsNothing);

    await tester.enterText(find.byType(TextFormField).at(0), '985554004');
    await tester.enterText(find.byType(TextFormField).at(1), '6682');
    await tester.tap(find.text('Começar'));
    await tester.pump();

    expect(find.text('Faltou o DDD (ex.: 91)'), findsOneWidget);
    expect(find.text('Informe o CEP com 8 números'), findsOneWidget);

    // O voltar do Android não fecha o cadastro obrigatório.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bem-vindo ao ZapBairro!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cadastro opcional (iOS) tem "Agora não"', (tester) async {
    await abrir(
      tester,
      (context) => ElevatedButton(
        onPressed: () => mostrarCadastroMorador(context, obrigatorio: false),
        child: const Text('abrir'),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();
    expect(find.text('Bem-vindo ao ZapBairro!'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('morador_pulou_cadastro'), isTrue);
  });

  testWidgets('botão Território troca o filtro e volta para Todos', (
    tester,
  ) async {
    await abrir(tester, (_) => const Column(children: [BotaoTerritorio()]));

    expect(find.textContaining('Todos (base completa)'), findsOneWidget);

    await tester.tap(find.byType(BotaoTerritorio));
    await tester.pumpAndSettle();
    expect(find.text('Todos os territórios'), findsOneWidget);
    expect(find.text('Belém (cidade inteira)'), findsOneWidget);
    expect(find.text('Icoaraci'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Maguari / Tenoné'));
    await tester.pumpAndSettle();
    expect(TerritorioService.filtro.value?.ids, {'maguari-tenone'});
    expect(find.textContaining('Maguari / Tenoné'), findsOneWidget);

    await tester.tap(find.byType(BotaoTerritorio));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todos os territórios'));
    await tester.pumpAndSettle();
    expect(TerritorioService.filtro.value, isNull);
  });

  testWidgets('sem território cadastrado o botão não aparece', (tester) async {
    TerritorioService.territorios.value = const [];
    await abrir(tester, (_) => const Column(children: [BotaoTerritorio()]));
    expect(find.textContaining('Território'), findsNothing);
  });
}
