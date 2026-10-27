import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zapbairro/conteudo_json.dart';
import 'package:zapbairro/coordenadas.dart';
import 'package:zapbairro/territorio.dart';

void main() {
  final maguari = Territorio.doMapa({
    'id': 'maguari-tenone',
    'nome': 'Maguari / Tenoné',
    'tipo': 'local',
    'cidade': 'Belém',
    'uf': 'PA',
    'bairros': 'Coqueiro, Tenoné',
    'ceps': '66820, 66823',
    'localizacao': '-1.33186, -48.44317',
    'raio_km': 2,
  });
  final icoaraci = Territorio.doMapa({
    'id': 'icoaraci',
    'nome': 'Icoaraci',
    'cidade': 'Belem',
    'uf': 'pa',
    'bairros': ['Campina de Icoaraci', 'Ponta Grossa'],
    'ceps': '66810-, 66811',
  });
  final belem = Territorio.doMapa({
    'id': 'belem',
    'nome': 'Belém inteira',
    'tipo': 'Cidade',
    'cidade': 'Belém',
    'uf': 'PA',
  });
  final castanhal = Territorio.doMapa({
    'id': 'castanhal',
    'nome': 'Castanhal',
    'tipo': 'cidade',
    'cidade': 'Castanhal',
    'uf': 'PA',
  });
  final todos = [maguari, icoaraci, belem, castanhal];

  group('Territorio.doMapa', () {
    test('lê lista em texto ou em JSON, CEP só com dígitos', () {
      expect(maguari.bairros, ['coqueiro', 'tenone']);
      expect(maguari.ceps, ['66820', '66823']);
      expect(icoaraci.bairros, ['campina de icoaraci', 'ponta grossa']);
      expect(icoaraci.ceps, ['66810', '66811']);
      expect(maguari.raioMetros, 2000);
      expect(icoaraci.raioMetros, kRaioPadraoTerritorioKm * 1000);
      expect(icoaraci.uf, 'PA');
    });

    test('tipo cidade, sem diferença de maiúscula', () {
      expect(belem.cidadeInteira, isTrue);
      expect(maguari.cidadeInteira, isFalse);
      expect(icoaraci.cidadeInteira, isFalse);
    });
  });

  group('sugerirTerritorio', () {
    test('pelo começo do CEP, sem internet nem GPS', () {
      final s = sugerirTerritorio(todos, cep: '66823-110');
      expect(s?.territorio.id, 'maguari-tenone');
      expect(s?.origem, OrigemSugestao.cep);
    });

    test('pelo bairro dos Correios, com o distrito entre parênteses', () {
      final s = sugerirTerritorio(
        todos,
        cep: '66813-000',
        bairro: 'Campina de Icoaraci (Icoaraci)',
        cidade: 'Belém',
        uf: 'PA',
      );
      expect(s?.territorio.id, 'icoaraci');
    });

    test('mesmo bairro em outra cidade não conta', () {
      final s = sugerirTerritorio(
        [maguari],
        cep: '67000-000',
        bairro: 'Coqueiro',
        cidade: 'Ananindeua',
        uf: 'PA',
      );
      expect(s, isNull);
    });

    test('pelo GPS quando não há CEP', () {
      final s = sugerirTerritorio(
        todos,
        posicao: const Coordenada(-1.3330, -48.4440),
      );
      expect(s?.territorio.id, 'maguari-tenone');
      expect(s?.origem, OrigemSugestao.gps);
    });

    test('GPS longe do raio não sugere', () {
      expect(
        sugerirTerritorio(todos, posicao: const Coordenada(-1.45, -48.49)),
        isNull,
      );
    });

    test('o CEP vence o GPS', () {
      final s = sugerirTerritorio(
        todos,
        cep: '66811-000',
        posicao: const Coordenada(-1.3330, -48.4440),
      );
      expect(s?.territorio.id, 'icoaraci');
    });

    test('cidade inteira quando nenhum bairro casa', () {
      final s = sugerirTerritorio(
        todos,
        cep: '68740-000',
        bairro: 'Centro',
        cidade: 'Castanhal',
        uf: 'PA',
      );
      expect(s?.territorio.id, 'castanhal');
    });
  });

  group('FiltroTerritorio', () {
    test('local inclui a base "cidade inteira" da mesma cidade', () {
      final f = FiltroTerritorio.doTerritorio(maguari, todos);
      expect(f.ids, {'maguari-tenone', 'belem'});
      expect(f.incluiLoja('maguari-tenone'), isTrue);
      expect(f.incluiLoja('belem'), isTrue);
      expect(f.incluiLoja('icoaraci'), isFalse);
      expect(f.incluiLoja('castanhal'), isFalse);
    });

    test('loja em várias bases e loja sem base', () {
      final f = FiltroTerritorio.doTerritorio(icoaraci, todos);
      expect(f.incluiLoja('maguari-tenone, icoaraci'), isTrue);
      expect(f.incluiLoja(''), isFalse);
      expect(f.incluiLoja(null), isFalse);
    });

    test('a cidade inteira pega todos os territórios dela', () {
      final f = FiltroTerritorio.doTerritorio(belem, todos);
      expect(f.ids, {'maguari-tenone', 'icoaraci', 'belem'});
      expect(f.rotulo, 'Belém inteira');
      expect(
        FiltroTerritorio.daCidade('Belém', 'PA', todos).rotulo,
        'Belém (cidade inteira)',
      );
    });

    test('igualdade para marcar a opção escolhida', () {
      expect(
        FiltroTerritorio.doTerritorio(maguari, todos),
        FiltroTerritorio.doTerritorio(maguari, todos),
      );
      expect(
        FiltroTerritorio.doTerritorio(maguari, todos) ==
            FiltroTerritorio.doTerritorio(icoaraci, todos),
        isFalse,
      );
    });
  });

  test('agruparPorCidade mantém a ordem e separa as cidades', () {
    final grupos = agruparPorCidade(todos);
    expect(grupos.length, 2);
    expect(grupos.first.value.map((t) => t.id), [
      'maguari-tenone',
      'icoaraci',
      'belem',
    ]);
  });

  group('TerritorioService', () {
    tearDown(() => TerritorioService.escolher(null));

    test('sem filtro tudo aparece', () {
      expect(TerritorioService.lojaVisivel({'territorio': 'icoaraci'}), isTrue);
      expect(TerritorioService.lojaVisivel({}), isTrue);
    });

    test('com filtro, loja sem base some e aviso sem base fica', () {
      TerritorioService.escolher(FiltroTerritorio.doTerritorio(maguari, todos));
      expect(
        TerritorioService.lojaVisivel({'territorio': 'icoaraci'}),
        isFalse,
      );
      expect(TerritorioService.lojaVisivel({}), isFalse);
      expect(TerritorioService.itemVisivel({}), isTrue);
      expect(
        TerritorioService.itemVisivel({'territorio': 'icoaraci'}),
        isFalse,
      );
      expect(
        TerritorioService.itemVisivel({'territorio': 'maguari-tenone'}),
        isTrue,
      );
    });
  });

  test(
    'lojistas.json: todo território é válido e toda loja aponta para um',
    () {
      final conteudo = lerConteudoZapBairro(
        File('lojistas.json').readAsStringSync(),
      );
      final territorios = conteudo.territorios.map(Territorio.doMapa).toList();
      expect(territorios, isNotEmpty);
      final ids = territorios.map((t) => t.id).toSet();
      expect(ids.length, territorios.length, reason: 'id repetido');
      for (final t in territorios) {
        expect(t.valido, isTrue, reason: 'território sem id ou nome');
        expect(t.id, matches(RegExp(r'^[a-z0-9-]+$')), reason: t.id);
      }
      for (final loja in conteudo.lojistas) {
        final deles = territoriosDaLoja(loja['territorio']);
        expect(deles, isNotEmpty, reason: '${loja['nome']} sem território');
        expect(
          ids.containsAll(deles),
          isTrue,
          reason: '${loja['nome']}: território $deles não existe',
        );
      }
    },
  );
}
