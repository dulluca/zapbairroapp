import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zapbairro/api.dart';
import 'package:zapbairro/servicos.dart';

http.Response _json(Object corpo, {int status = 200, String? etag}) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(corpo)),
      status,
      headers: {'content-type': 'application/json', 'etag': ?etag},
    );

RecursoApi<List<DocApi>> _recurso() => RecursoApi<List<DocApi>>(
  caminho: '/comercios',
  chaveLista: 'comercios',
  converter: (l) => [for (final m in l) DocApi('${m['id']}', m)],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'primeira leitura vem do servidor e fica guardada no aparelho',
    () async {
      final r = _recurso();
      final pedidos = <Map<String, String>>[];
      r.buscarParaTeste = (uri, cab) async {
        pedidos.add(cab);
        return _json({
          'comercios': [
            {'id': 'a', 'nome': 'Açaí do Zé'},
          ],
        }, etag: '"v1"');
      };

      final lojas = await r.atual();
      expect(lojas.single.id, 'a');
      expect(lojas.single.data()['nome'], 'Açaí do Zé');
      expect(pedidos.single.containsKey('If-None-Match'), isFalse);

      // App reaberto sem internet: o que ficou guardado aparece.
      await Future<void>.delayed(Duration.zero);
      final reaberto = _recurso();
      reaberto.buscarParaTeste = (uri, cab) async => throw Exception('offline');
      final primeiro = await reaberto.stream().first;
      expect(primeiro.single.data()['nome'], 'Açaí do Zé');
    },
  );

  test('304 mantém o valor e manda o ETag', () async {
    final r = _recurso();
    var vez = 0;
    final cabecalhos = <Map<String, String>>[];
    r.buscarParaTeste = (uri, cab) async {
      cabecalhos.add(cab);
      vez++;
      return vez == 1
          ? _json({
              'comercios': [
                {'id': 'a'},
              ],
            }, etag: '"v1"')
          : http.Response('', 304);
    };
    await r.atualizar();
    await r.atualizar();
    expect(cabecalhos.last['If-None-Match'], '"v1"');
    expect(r.valorAtual!.single.id, 'a');
  });

  test('sem nada guardado e sem internet, o stream avisa o erro', () async {
    final r = _recurso();
    r.buscarParaTeste = (uri, cab) async => http.Response('', 500);
    final erro = Completer<Object>();
    final sub = r.stream().listen((_) {}, onError: erro.complete);
    expect(
      await erro.future.timeout(const Duration(seconds: 2)),
      isA<ErroApi>(),
    );
    await sub.cancel();
  });

  test('várias telas pedindo juntas fazem uma ida só ao servidor', () async {
    final r = _recurso();
    var idas = 0;
    r.buscarParaTeste = (uri, cab) async {
      idas++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return _json({'comercios': []});
    };
    await Future.wait([r.atualizar(), r.atualizar(), r.atualizar()]);
    expect(idas, 1);
  });

  test('resumo de avaliações junta lojas de mesmo nome', () {
    final resumo = resumirAvaliacoesPorNome([
      DocApi('1', {
        'nome': 'Pizzaria Boa ',
        'avaliacao': {
          'media': 5.0,
          'total': 2,
          'por_nota': {'5': 2},
        },
      }),
      DocApi('2', {
        'nome': 'pizzaria boa',
        'avaliacao': {
          'media': 2.0,
          'total': 1,
          'por_nota': {'2': 1},
        },
      }),
      DocApi('3', {
        'nome': 'Sem nota',
        'avaliacao': {'media': null, 'total': 0, 'por_nota': {}},
      }),
    ]);
    final r = resumo['pizzaria boa']!;
    expect(r.total, 3);
    expect(r.media, closeTo(4.0, 0.001));
    expect(r.quantidadeDaNota(5), 2);
    expect(r.quantidadeDaNota(2), 1);
    expect(resumo.containsKey('sem nota'), isFalse);
  });
}
