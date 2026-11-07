// Cadastro do negócio: o botão no cadastro do primeiro acesso, o link da
// tela inicial, a validação e o editor de horário. O envio ao Firestore não
// roda aqui (sem Firebase nos testes de widget).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zapbairro/horario.dart';
import 'package:zapbairro/main.dart';
import 'package:zapbairro/morador.dart';
import 'package:zapbairro/tela_cadastro_negocio.dart';
import 'package:zapbairro/telas_territorio.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> celularPequeno(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 690);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('primeiro acesso tem "Cadastrar meu negócio"', (tester) async {
    await celularPequeno(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    mostrarCadastroMorador(context, obrigatorio: true),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    final botao = find.text('Cadastrar meu negócio');
    expect(botao, findsOneWidget);
    await tester.ensureVisible(botao);
    await tester.tap(botao);
    await tester.pumpAndSettle();

    expect(find.byType(TelaCadastroNegocio), findsOneWidget);
    expect(find.text('Nome do negócio'), findsOneWidget);
  });

  testWidgets(
    'editar o cadastro (não é o primeiro acesso) não mostra o botão',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => mostrarCadastroMorador(
                context,
                obrigatorio: false,
                atual: const Morador(celular: '91985554004', cep: '66823110'),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Seu cadastro'), findsOneWidget);
      expect(find.text('Cadastrar meu negócio'), findsNothing);
    },
  );

  testWidgets('tela inicial: RÁDIO e "Cadastrar negócio" ao lado do mapa', (
    tester,
  ) async {
    await celularPequeno(tester);
    // Morador já cadastrado: sem o diálogo do primeiro acesso por cima.
    SharedPreferences.setMockInitialValues({
      'morador_celular': '91985554004',
      'morador_cep': '66823110',
    });
    await tester.pumpWidget(const MaterialApp(home: TelaCategorias()));
    await tester.pumpAndSettle();

    expect(find.text('RÁDIO'), findsOneWidget);
    expect(find.text('AVALIAÇÃO'), findsOneWidget);
    final mapa = find.text('Mapa do bairro');
    final negocio = find.text('Cadastrar negócio');
    expect(mapa, findsOneWidget);
    expect(negocio, findsOneWidget);
    expect(tester.takeException(), isNull);

    // Lado a lado, na mesma linha, com os dois cartões da mesma altura.
    expect(
      tester.getRect(negocio).left,
      greaterThan(tester.getRect(mapa).right),
    );
    final cartoes = find.ancestor(of: negocio, matching: find.byType(Card));
    final cartaoMapa = find.ancestor(of: mapa, matching: find.byType(Card));
    expect(tester.getRect(cartoes).top, tester.getRect(cartaoMapa).top);
    expect(tester.getRect(cartoes).height, tester.getRect(cartaoMapa).height);

    await tester.tap(negocio);
    await tester.pumpAndSettle();
    expect(find.byType(TelaCadastroNegocio), findsOneWidget);
  });

  testWidgets('enviar vazio aponta o que falta', (tester) async {
    await celularPequeno(tester);
    await tester.pumpWidget(const MaterialApp(home: TelaCadastroNegocio()));

    final enviar = find.text('Enviar para revisão');
    final lista = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(enviar, 300, scrollable: lista);
    await tester.tap(enviar);
    await tester.pumpAndSettle();

    expect(
      find.text('Confira os campos marcados em vermelho.'),
      findsOneWidget,
    );
    expect(find.text('Marque para enviar'), findsOneWidget);
    // A lista só monta o que está na tela: sobe até cada aviso.
    for (final aviso in [
      find.text('Escolha ao menos uma opção'),
      find.textContaining('Marque os dias'),
      find.text('Informe a rua e o número'),
      find.text('Informe o nome do negócio'),
    ]) {
      await tester.scrollUntilVisible(aviso, -200, scrollable: lista);
      expect(aviso, findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('ligar um dia repete o horário do dia anterior', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: _EditorDeTeste())),
      ),
    );

    final switches = find.byType(Switch);
    expect(switches, findsNWidgets(7));
    expect(find.text('Fechado'), findsNWidgets(7));

    await tester.tap(switches.at(0)); // segunda: 08:00 às 18:00
    await tester.pump();
    expect(find.text('08:00 às 18:00'), findsOneWidget);

    await tester.tap(switches.at(1)); // terça copia a segunda
    await tester.pump();
    expect(find.text('08:00 às 18:00'), findsNWidgets(2));
    expect(find.text('Fechado'), findsNWidgets(5));

    await tester.tap(find.text('Atendo só com hora marcada'));
    await tester.pump();
    expect(find.byType(Switch), findsNothing);
  });
}

class _EditorDeTeste extends StatefulWidget {
  @override
  State<_EditorDeTeste> createState() => _EditorDeTesteState();
}

class _EditorDeTesteState extends State<_EditorDeTeste> {
  List<List<Intervalo>> dias = List.generate(7, (_) => <Intervalo>[]);
  bool horaMarcada = false;

  @override
  Widget build(BuildContext context) {
    return EditorHorario(
      dias: [
        for (final d in dias) [...d],
      ],
      horaMarcada: horaMarcada,
      onChanged: (d, h) => setState(() {
        dias = d;
        horaMarcada = h;
      }),
    );
  }
}
