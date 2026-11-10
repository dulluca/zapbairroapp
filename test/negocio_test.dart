import 'package:flutter_test/flutter_test.dart';
import 'package:zapbairro/horario.dart';
import 'package:zapbairro/negocio.dart';

CadastroNegocio _cadastro({
  List<String>? dias,
  bool horaMarcada = false,
  String bairro = 'Coqueiro',
  String endereco = 'Alameda 11, 25',
}) {
  return CadastroNegocio(
    nome: '  Padaria Pão Quente ',
    cep: '66823-110',
    endereco: endereco,
    bairro: bairro,
    cidade: 'Belém',
    uf: 'PA',
    descricao: 'Pães e bolos feitos na hora',
    dias:
        dias ??
        [
          '08:00-18:00',
          '08:00-18:00',
          '08:00-18:00',
          '08:00-18:00',
          '08:00-18:00',
          '08:00-12:00',
          '',
        ],
    horaMarcada: horaMarcada,
    atendimento: const ['Orçamento grátis', 'Entrega grátis'],
    atendimentoDetalhe: 'pedido mínimo R\$ 20',
    responsavel: 'Maria da Silva',
    celular: '91985554004',
    whatsapp: '91988887777',
    email: 'contato@paoquente.com.br',
    site: 'https://paoquente.com.br',
  );
}

void main() {
  group('e-mail e site', () {
    test('e-mail opcional, em minúsculas', () {
      expect(emailValido(''), '');
      expect(emailValido(' Contato@Loja.com.BR '), 'contato@loja.com.br');
      expect(emailValido('contato@loja'), isNull);
      expect(emailValido('contato loja@x.com'), isNull);
    });

    test('site vira link; @perfil vira Instagram', () {
      expect(siteValido(''), '');
      expect(siteValido('www.loja.com.br'), 'https://www.loja.com.br');
      expect(siteValido('http://loja.com'), 'http://loja.com');
      expect(siteValido('@pao.quente'), 'https://instagram.com/pao.quente');
      expect(siteValido('minha loja'), isNull);
      expect(siteValido('loja'), isNull);
    });
  });

  group('horário do editor', () {
    test('coluna do dia no formato que o app lê', () {
      const dois = [Intervalo(480, 720), Intervalo(840, 1080)];
      expect(textoColunaDia(dois), '08:00-12:00 e 14:00-18:00');
      expect(lerDia(textoColunaDia(dois)), dois);
      expect(textoColunaDia(const [Intervalo(0, 1440)]), '24h');
      expect(textoColunaDia(const []), '');
      // Até meia-noite: 24:00 é lido de volta.
      expect(lerDia(textoColunaDia(const [Intervalo(1080, 1440)])), const [
        Intervalo(1080, 1440),
      ]);
    });

    test('resumo junta dias seguidos com o mesmo horário', () {
      const util = [Intervalo(480, 1080)];
      const sabado = [Intervalo(480, 720)];
      expect(
        resumoHorario([util, util, util, util, util, sabado, []]),
        'Seg a Sex: 08:00 às 18:00 | Sáb: 08:00 às 12:00',
      );
      expect(
        resumoHorario([[], [], [], [], [], sabado, sabado]),
        'Sáb e Dom: 08:00 às 12:00',
      );
      expect(
        resumoHorario(List.generate(7, (_) => const [Intervalo(0, 1440)])),
        'Seg a Dom: 24 horas',
      );
    });

    test('erros dos turnos', () {
      expect(erroDosTurnos(const [Intervalo(480, 1080)]), isNull);
      expect(erroDosTurnos(const [Intervalo(1080, 120)]), isNull); // madrugada
      expect(erroDosTurnos(const [Intervalo(480, 480)]), isNotNull);
      expect(
        erroDosTurnos(const [Intervalo(480, 720), Intervalo(700, 1080)]),
        contains('antes do 1º acabar'),
      );
      expect(
        erroDosTurnos(const [Intervalo(1080, 120), Intervalo(840, 900)]),
        contains('meia-noite'),
      );
    });
  });

  test('entrega / visita / orçamento na ordem da tela', () {
    expect(
      textoAtendimento(['Orçamento grátis', 'Entrega grátis'], ''),
      'Entrega grátis · Orçamento grátis',
    );
    expect(
      textoAtendimento(['Entrega com taxa'], 'R\$ 5'),
      'Entrega com taxa (R\$ 5)',
    );
    expect(textoAtendimento([], ''), '');
  });

  group('cadastro', () {
    test('ida e volta pelo Firestore', () {
      final mapa = _cadastro().paraMapa();
      expect(mapa['nome'], 'Padaria Pão Quente');
      expect(mapa['cep'], '66823110');
      expect(mapa['seg'], '08:00-18:00');
      expect(mapa['dom'], '');
      expect(
        mapa['horario'],
        'Seg a Sex: 08:00 às 18:00 | Sáb: 08:00 às 12:00',
      );
      expect(
        mapa['entrega'],
        'Entrega grátis · Orçamento grátis (pedido mínimo R\$ 20)',
      );

      final volta = CadastroNegocio.doMapa(mapa);
      expect(volta.paraMapa(), mapa);
    });

    test('hora marcada zera os dias', () {
      final mapa = _cadastro(horaMarcada: true).paraMapa();
      expect(mapa['horario'], 'Com hora marcada');
      for (final c in kChavesDias) {
        expect(mapa[c], '');
      }
    });

    test('endereço completo com bairro e CEP, sem repetir o bairro', () {
      expect(
        _cadastro().enderecoCompleto,
        'Alameda 11, 25 - Coqueiro - CEP 66823-110',
      );
      expect(
        _cadastro(endereco: 'Rua A, 10, Coqueiro').enderecoCompleto,
        'Rua A, 10, Coqueiro - CEP 66823-110',
      );
    });
  });

  group('comércio publicado', () {
    test('mesmo formato do lojistas.json, sem dado pessoal', () {
      final dados = _cadastro().paraMapa();
      final c = comercioDoCadastro(
        dados,
        cadastroId: 'abc',
        categoria: 'Alimentação',
        subcategoria: 'Padaria',
        territorio: 'maguari-tenone',
        localizacao: '-1.33, -48.44',
      );
      expect(c['telefone'], '5591988887777');
      expect(c['telefone2'], '5591988887777');
      expect(c['endereco'], 'Alameda 11, 25 - Coqueiro - CEP 66823-110');
      expect(c['seg'], '08:00-18:00');
      expect(c['email'], 'contato@paoquente.com.br');
      expect(c['origem'], kOrigemAutocadastro);
      expect(c['visitas'], 0);
      // Nome do responsável e celular de notificações não vão para o app.
      expect(c.containsKey('responsavel'), isFalse);
      expect(c.containsKey('celular'), isFalse);
      expect(c.values, isNot(contains('91985554004')));
      expect(HorarioSemana.doComercio(c), isNotNull);
    });

    test('a revisão manda: endereço editado e sem "Pedidos e suporte"', () {
      final c = comercioDoCadastro(
        {
          ..._cadastro().paraMapa(),
          'endereco_publicado': 'Conj. Maguari, Alameda 11',
          'telefone2': '',
        },
        cadastroId: 'abc',
        categoria: 'Alimentação',
        subcategoria: 'Padaria',
        territorio: '',
      );
      expect(c['endereco'], 'Conj. Maguari, Alameda 11');
      expect(c['telefone2'], '');
    });
  });

  test('importação mantém só o autocadastro que não está na planilha', () {
    final antigos = {
      'a': {'nome': 'Padaria Pão Quente', 'origem': kOrigemAutocadastro},
      'b': {'nome': 'Oficina do Zé', 'origem': kOrigemAutocadastro},
      'c': {'nome': 'North Açaí'},
    };
    final planilha = [
      {'nome': 'North Açaí'},
      {'nome': 'oficina  do zé '},
    ];
    expect(autocadastrosAManter(antigos, planilha), {'a'});
  });

  test('importação também mantém o comércio criado no painel do site', () {
    final antigos = {
      'p': {'nome': 'Loja do Painel', 'origem': kOrigemPainel},
      'q': {'nome': 'Outra do Painel', 'origem': kOrigemPainel},
      'r': {'nome': 'Da Planilha'},
    };
    final planilha = [
      {'nome': 'Da Planilha'},
      {'nome': 'Outra do Painel'},
    ];
    expect(autocadastrosAManter(antigos, planilha), {'p'});
  });
}
