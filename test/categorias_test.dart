// Tela inicial com as categorias do painel (tarefa 4342): as 12 de sempre
// nunca somem e a categoria nova só aparece onde tem loja.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zapbairro/api.dart';
import 'package:zapbairro/categorias.dart';
import 'package:zapbairro/main.dart';
import 'package:zapbairro/negocio.dart';

Map<String, dynamic> cat(String nome, {int comercios = 0}) => {
  'nome': nome,
  'comercios': comercios,
};

DocApi loja(String categoria, {String territorio = 'a'}) =>
    DocApi('x', {'categoria': categoria, 'territorio': territorio});

bool todas(Map<String, dynamic> _) => true;

void main() {
  final api12 = [for (final n in kCategorias) cat(n, comercios: 5)];

  test('sem resposta da API ficam as 12 de sempre, na ordem', () {
    final r = categoriasDaTela(visivel: todas);
    expect(r.map((c) => c.nome), kCategorias);
    expect(r.first.icone, Icons.fastfood);
    expect(r.first.cor, Colors.orange);
  });

  test('categoria nova com loja entra, com ícone padrão', () {
    final r = categoriasDaTela(
      daApi: [...api12, cat('Feira Pará Negócios', comercios: 1)],
      comercios: [loja('Feira Pará Negócios')],
      visivel: todas,
    );
    expect(r.length, 13);
    expect(r.last.nome, 'Feira Pará Negócios');
    expect(r.last.icone, kIconeCategoriaNova);
    expect(kCoresCategoriaNova, contains(r.last.cor));
  });

  test('categoria nova sem loja não aparece', () {
    final r = categoriasDaTela(
      daApi: [...api12, cat('Economia Solidária')],
      comercios: [loja('Alimentação')],
      visivel: todas,
    );
    expect(r.map((c) => c.nome), isNot(contains('Economia Solidária')));
    expect(r.length, 12);
  });

  test('sem a base de lojas, vale a contagem da API', () {
    final r = categoriasDaTela(
      daApi: [...api12, cat('Feira', comercios: 2), cat('Vazia')],
      visivel: todas,
    );
    expect(r.map((c) => c.nome), contains('Feira'));
    expect(r.map((c) => c.nome), isNot(contains('Vazia')));
  });

  test('categoria nova só aparece no território que tem loja dela', () {
    bool soB(Map<String, dynamic> d) => d['territorio'] == 'b';
    final daApi = [...api12, cat('Feira', comercios: 1)];
    final lojas = [loja('Feira', territorio: 'a')];
    expect(
      categoriasDaTela(
        daApi: daApi,
        comercios: lojas,
        visivel: soB,
      ).map((c) => c.nome),
      isNot(contains('Feira')),
    );
    expect(
      categoriasDaTela(
        daApi: daApi,
        comercios: lojas,
        visivel: todas,
      ).map((c) => c.nome),
      contains('Feira'),
    );
  });

  test('segue a ordem do painel e as 12 nunca somem', () {
    final r = categoriasDaTela(
      daApi: [cat('Feira', comercios: 1), cat('Serviços'), cat('Alimentação')],
      comercios: [loja('Feira')],
      visivel: todas,
    );
    expect(r.take(3).map((c) => c.nome), ['Feira', 'Serviços', 'Alimentação']);
    expect(r.length, 13);
    expect(r.map((c) => c.nome), containsAll(kCategorias));
  });

  test('a mesma categoria nova tem sempre a mesma cor', () {
    expect(corDaCategoriaNova('Feira'), corDaCategoriaNova('Feira'));
  });

  testWidgets('tela inicial mostra a categoria nova do painel que tem loja', (
    tester,
  ) async {
    // Tela alta: a grade só constrói os quadrinhos visíveis.
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // Morador já cadastrado: sem o diálogo do primeiro acesso por cima.
    SharedPreferences.setMockInitialValues({
      'morador_celular': '91985554004',
      'morador_cep': '66823110',
    });
    final categorias = ApiZapBairro.categorias;
    final comercios = ApiZapBairro.comercios;
    addTearDown(() {
      categorias
        ..buscarParaTeste = null
        ..esquecer();
      comercios
        ..buscarParaTeste = null
        ..esquecer();
    });
    categorias
      ..esquecer()
      ..buscarParaTeste = (uri, cab) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'categorias': [
              ...api12,
              cat('Feira Pará Negócios', comercios: 1),
              cat('Economia Solidária'),
            ],
          }),
        ),
        200,
      );
    comercios
      ..esquecer()
      ..buscarParaTeste = (uri, cab) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'comercios': [
              {
                'id': '1',
                'nome': 'Expositor',
                'categoria': 'Feira Pará Negócios',
              },
            ],
          }),
        ),
        200,
      );

    await tester.pumpWidget(const MaterialApp(home: TelaCategorias()));
    await tester.pumpAndSettle();

    expect(find.text('Alimentação'), findsOneWidget);
    expect(find.text('Imobiliárias'), findsOneWidget);
    expect(find.text('Feira Pará Negócios'), findsOneWidget);
    expect(find.text('Economia Solidária'), findsNothing);
    expect(find.byIcon(kIconeCategoriaNova), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
