// Testes da busca do ZapBairro, rodando contra os dados reais de lojistas.json.
//
// Antes, a busca era um prefixo exato do Firestore sobre o campo 'nome' — como
// os nomes começam com o conjunto ("MAGUARI - ...") e vêm em maiúsculas com
// acento, praticamente nenhum termo digitado pelo morador achava resultado.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zapbairro/conteudo_json.dart';
import 'package:zapbairro/main.dart';

void main() {
  final lojistas = lerConteudoZapBairro(
    File('lojistas.json').readAsStringSync(),
  ).lojistas;

  List<Map<String, dynamic>> buscar(String termo) {
    final palavras = palavrasDaBusca(termo);
    int nota(Map<String, dynamic> loja) => relevanciaBusca(loja, palavras);
    return semPalpites(
      lojistas.where((loja) => nota(loja) > 0).toList(),
      nota,
    )..sort((a, b) => nota(b) - nota(a));
  }

  test('normalizarTexto tira acento e maiúscula', () {
    expect(
      normalizarTexto('MAGUARI - Sabor do Açaí'),
      'maguari - sabor do acai',
    );
    expect(normalizarTexto('Alimentação'), 'alimentacao');
  });

  test('palavrasDaBusca quebra em palavras e ignora vazios', () {
    expect(palavrasDaBusca('  Açaí   Grosso '), ['acai', 'grosso']);
    expect(palavrasDaBusca('   '), isEmpty);
  });

  test('acha pelo miolo do nome, sem acento e em minúscula', () {
    final achados = buscar('acai');
    expect(achados, isNotEmpty);
    expect(achados.any((l) => l['nome'] == 'MAGUARI - Sabor do Açaí'), isTrue);
  });

  test('acha pela descrição e pela subcategoria, não só pelo nome', () {
    expect(buscar('farinha de tapioca'), isNotEmpty);
    expect(buscar('comidas tipicas'), isNotEmpty);
  });

  test('acha pela categoria', () {
    expect(buscar('alimentacao'), isNotEmpty);
  });

  test('todas as palavras digitadas precisam casar', () {
    expect(buscar('acai xilofone'), isEmpty);
  });

  test('termo inexistente devolve lista vazia', () {
    expect(buscar('zzzzqqqq'), isEmpty);
  });

  test('busca vazia não filtra nada (usada na navegação por categoria)', () {
    expect(
      relevanciaBusca(lojistas.first, palavrasDaBusca('')),
      greaterThan(0),
    );
  });

  test('nome > categoria/subcategoria > descrição na relevancia', () {
    final palavras = palavrasDaBusca('pizza');

    const porNome = {'nome': 'MAGUARI - Pizza da Esquina', 'descricao': ''};
    const porTipo = {'nome': 'MAGUARI - Cantina', 'subcategoria': 'Pizzaria'};
    const porDescricao = {
      'nome': 'MAGUARI - Cantina',
      'descricao': 'faz pizza',
    };

    expect(relevanciaBusca(porNome, palavras), kBuscaNome);
    expect(relevanciaBusca(porTipo, palavras), kBuscaTipo);
    expect(relevanciaBusca(porDescricao, palavras), kBuscaTexto);
  });

  group('busca por nome parecido', () {
    Set<String> nomes(String termo) => {
      for (final l in buscar(termo)) l['nome'].toString(),
    };
    const advocacia = 'COQUEIRO - Emerson Rodrigues Advocacia';

    test('advogado acha advocacia, e o nome vem primeiro', () {
      for (final termo in ['advogado', 'Advogada', 'advogados', 'adivogado']) {
        expect(buscar(termo).first['nome'], advocacia, reason: termo);
      }
    });

    test('frase falada no microfone', () {
      expect(nomes('Quero um advogado perto de mim.'), contains(advocacia));
    });

    test('profissão acha o ramo, pelo radical ou pelo sinônimo', () {
      expect(nomes('barbeiro'), contains('MAGUARI - Barbearia oficial'));
      expect(nomes('marcenaria'), contains('TENONÉ - Pedro Marceneiro'));
      expect(nomes('serralheiro'), contains('TENONÉ - Metalurgica Ideal'));
      expect(nomes('remédio'), contains('MAGUARI - Drogaria Maguari'));
      expect(nomes('óculos'), contains('TENONÉ - Ótica Forte'));
      expect(
        nomes('contador'),
        contains('SATÉLITE - Solange Abreu Serviços de Contabilidade'),
      );
    });

    test('erro de digitação', () {
      expect(nomes('farmasia'), contains('MAGUARI - Drogaria Maguari'));
      expect(nomes('barbeariua'), contains('MAGUARI - Barbearia oficial'));
      expect(nomes('hotica'), contains('TENONÉ - Ótica Forte'));
      expect(nomes('borraxeiro'), contains('TENONÉ - Borracharia Ideal'));
    });

    test('não enche de loja sem relação', () {
      final total = nomes('').length;
      for (final termo in [
        'advogado', 'dentista', 'farmacia', 'pedreiro', 'barbeiro', //
        'veterinario', 'costureira', 'pizza', 'mecanico', 'adivogado', //
      ]) {
        expect(nomes(termo).length, lessThan(total * 0.15), reason: termo);
      }
      expect(nomes('dentista'), isNot(contains(advocacia)));
      expect(nomes('foguete espacial'), isEmpty);
    });

    test('quem tem o texto digitado vem antes do parecido', () {
      final palavras = palavrasDaBusca('barbearia');
      final exato = relevanciaBusca({'nome': 'Barbearia do Zé'}, palavras);
      final parecido = relevanciaBusca({'nome': 'Zé Barbeiro'}, palavras);
      expect(exato, greaterThan(parecido));
      expect(parecido, greaterThan(kBuscaPalpite));
    });

    test('palpite some quando há resultado melhor', () {
      expect(semPalpites([1, 3, 1, 5], (n) => n), [3, 5]);
      expect(semPalpites([1, 1], (n) => n), [1, 1]);
    });
  });
}
