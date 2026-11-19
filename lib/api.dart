// Cliente da API do ZapBairro (https://zapbairro.com.br/api/v1), que
// substitui o Firestore a partir da versão 1.4 (tarefa 4286 do Spacelist).
//
// Leitura: cada lista (comércios, territórios, avisos, emergências) é um
// [RecursoApi]. A tela recebe na hora o que ficou guardado no aparelho e,
// em seguida, o que veio do servidor; o servidor responde 304 quando nada
// mudou (ETag), então abrir o app quase não gasta internet. Sem internet e
// sem nada guardado, o stream manda um erro e a tela mostra o aviso dela.
//
// Gravação: eventos de uso (para as métricas do painel) vão numa fila e
// saem em lote; morador, avaliação e cadastro de negócio são enviados na
// hora e devolvem erro legível.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kApiBase = 'https://zapbairro.com.br/api/v1';

/// Um registro como as telas usavam do Firestore: id + mapa de campos.
class DocApi {
  final String id;
  final Map<String, dynamic> _dados;

  const DocApi(this.id, this._dados);

  Map<String, dynamic> data() => _dados;
}

/// Erro devolvido pela API (status e a mensagem em português do servidor).
class ErroApi implements Exception {
  final int status;
  final String mensagem;

  const ErroApi(this.status, this.mensagem);

  @override
  String toString() => mensagem;
}

/// Converte a lista de mapas da resposta no tipo que a tela usa.
typedef ConversorApi<T> = T Function(List<Map<String, dynamic>> lista);

/// Uma lista da API com cache no aparelho e atualização por ETag.
class RecursoApi<T> {
  /// Caminho depois de /api/v1, com a query (ex.: '/comercios?limite=1000').
  final String caminho;

  /// Chave da lista no JSON de resposta (ex.: 'comercios').
  final String chaveLista;
  final ConversorApi<T> converter;

  /// Depois desse tempo, quem abrir a tela dispara uma conferência no servidor.
  final Duration validade;

  /// Para os testes: troca a ida à rede.
  @visibleForTesting
  Future<http.Response> Function(Uri uri, Map<String, String> cabecalhos)?
  buscarParaTeste;

  RecursoApi({
    required this.caminho,
    required this.chaveLista,
    required this.converter,
    this.validade = const Duration(minutes: 3),
  });

  T? _valor;
  String? _etag;
  DateTime? _conferidoEm;
  bool _discoLido = false;
  Future<void>? _emAndamento;
  final StreamController<T> _novidades = StreamController<T>.broadcast();

  String get _chaveCorpo => 'api.$chaveLista.corpo';
  String get _chaveEtag => 'api.$chaveLista.etag';

  /// Último valor conhecido (memória), sem ir ao disco nem à rede.
  T? get valorAtual => _valor;

  /// Valor guardado e, depois, as atualizações do servidor.
  Stream<T> stream() {
    late final StreamController<T> saida;
    StreamSubscription<T>? inscricao;
    saida = StreamController<T>(
      onListen: () async {
        inscricao = _novidades.stream.listen(
          saida.add,
          onError: saida.addError,
        );
        await _lerDisco();
        final v = _valor;
        if (v != null && !saida.isClosed) saida.add(v);
        if (_vencido) unawaited(atualizar());
      },
      onCancel: () => inscricao?.cancel(),
    );
    return saida.stream;
  }

  /// O valor (do aparelho ou, se não houver, do servidor). Erro sem nenhum dos dois.
  Future<T> atual() async {
    await _lerDisco();
    if (_valor == null || _vencido) await atualizar();
    final v = _valor;
    if (v == null) throw const ErroApi(0, 'Sem conexão com o ZapBairro.');
    return v;
  }

  bool get _vencido =>
      _conferidoEm == null ||
      DateTime.now().difference(_conferidoEm!) > validade;

  /// Confere no servidor (uma ida por vez, mesmo com várias telas pedindo).
  Future<void> atualizar() =>
      _emAndamento ??= _buscar().whenComplete(() => _emAndamento = null);

  Future<void> _lerDisco() async {
    if (_discoLido) return;
    _discoLido = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final corpo = prefs.getString(_chaveCorpo);
      if (corpo != null && _valor == null) {
        _valor = _converterCorpo(corpo);
        _etag = prefs.getString(_chaveEtag);
      }
    } catch (e) {
      // Sem preferências (testes de widget) ou cache estragado: segue sem.
      debugPrint('API $chaveLista: cache do aparelho indisponível ($e)');
    }
  }

  T _converterCorpo(String corpo) {
    final j = jsonDecode(corpo);
    final bruta = j is Map ? j[chaveLista] : null;
    final lista = bruta is List
        ? bruta
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
        : <Map<String, dynamic>>[];
    return converter(lista);
  }

  Future<void> _buscar() async {
    final uri = Uri.parse('$kApiBase$caminho');
    final cabecalhos = <String, String>{
      'Accept': 'application/json',
      if (_etag != null && _valor != null) 'If-None-Match': _etag!,
    };
    try {
      final buscar = buscarParaTeste;
      final resposta =
          await (buscar != null
                  ? buscar(uri, cabecalhos)
                  : http.get(uri, headers: cabecalhos))
              .timeout(const Duration(seconds: 15));
      if (resposta.statusCode == 304 && _valor != null) {
        _conferidoEm = DateTime.now();
        return;
      }
      if (resposta.statusCode != 200) {
        throw ErroApi(resposta.statusCode, 'HTTP ${resposta.statusCode}');
      }
      final corpo = utf8.decode(resposta.bodyBytes);
      final novo = _converterCorpo(corpo);
      _valor = novo;
      _etag = resposta.headers['etag'];
      _conferidoEm = DateTime.now();
      _novidades.add(novo);
      unawaited(_gravarDisco(corpo, _etag));
    } catch (e) {
      debugPrint('API $caminho: $e');
      if (_valor == null) _novidades.addError(e);
    }
  }

  Future<void> _gravarDisco(String corpo, String? etag) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_chaveCorpo, corpo);
      if (etag != null) await prefs.setString(_chaveEtag, etag);
    } catch (_) {}
  }

  /// Para os testes: volta ao estado de app recém-aberto.
  @visibleForTesting
  void esquecer() {
    _valor = null;
    _etag = null;
    _conferidoEm = null;
    _discoLido = false;
  }
}

List<DocApi> _paraDocs(List<Map<String, dynamic>> lista) => [
  for (final m in lista) DocApi((m['id'] ?? '').toString(), m),
];

List<Map<String, dynamic>> _comoEsta(List<Map<String, dynamic>> lista) => lista;

/// As listas que o app lê da API.
class ApiZapBairro {
  /// Todos os comércios ativos. A base é pequena (algumas centenas): o app
  /// baixa tudo uma vez e filtra por categoria, território e busca aqui,
  /// como fazia com o Firestore.
  static final comercios = RecursoApi<List<DocApi>>(
    caminho: '/comercios?limite=1000',
    chaveLista: 'comercios',
    converter: _paraDocs,
  );

  static final territorios = RecursoApi<List<Map<String, dynamic>>>(
    caminho: '/territorios',
    chaveLista: 'territorios',
    converter: _comoEsta,
    validade: const Duration(minutes: 30),
  );

  /// Categorias do painel, na ordem dele, com quantas lojas cada uma tem
  /// (tela inicial, lib/categorias.dart).
  static final categorias = RecursoApi<List<Map<String, dynamic>>>(
    caminho: '/categorias',
    chaveLista: 'categorias',
    converter: _comoEsta,
    validade: const Duration(minutes: 30),
  );

  static final avisos = RecursoApi<List<Map<String, dynamic>>>(
    caminho: '/avisos',
    chaveLista: 'avisos',
    converter: _comoEsta,
    validade: const Duration(minutes: 10),
  );

  static final emergencias = RecursoApi<List<Map<String, dynamic>>>(
    caminho: '/emergencias',
    chaveLista: 'emergencias',
    converter: _comoEsta,
    validade: const Duration(minutes: 30),
  );

  /// Avaliações de todas as lojas com esse nome (o app agrupa por nome).
  static Future<List<Map<String, dynamic>>> avaliacoesPorNome(
    String nome,
  ) async {
    final uri = Uri.parse(
      '$kApiBase/avaliacoes',
    ).replace(queryParameters: {'nome': nome.trim()});
    final resposta = await http.get(uri).timeout(const Duration(seconds: 15));
    if (resposta.statusCode != 200) {
      throw ErroApi(resposta.statusCode, 'HTTP ${resposta.statusCode}');
    }
    final j = jsonDecode(utf8.decode(resposta.bodyBytes));
    final lista = j is Map ? j['avaliacoes'] : null;
    return lista is List
        ? lista
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
        : const [];
  }

  /// Envia um formulário (POST) e devolve a resposta; erro vira [ErroApi]
  /// com a mensagem do servidor.
  static Future<Map<String, dynamic>> enviar(
    String rota,
    Map<String, dynamic> corpo,
  ) async {
    http.Response resposta;
    try {
      resposta = await http
          .post(
            Uri.parse('$kApiBase/$rota'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(corpo),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ErroApi(0, 'O servidor demorou a responder. Tente de novo.');
    } catch (_) {
      throw const ErroApi(0, 'Sem conexão com a internet.');
    }
    Object? j;
    try {
      j = jsonDecode(utf8.decode(resposta.bodyBytes));
    } catch (_) {}
    if (resposta.statusCode != 200) {
      final msg = j is Map && j['erro'] is String
          ? j['erro'] as String
          : 'Erro ${resposta.statusCode} no servidor.';
      throw ErroApi(resposta.statusCode, msg);
    }
    return j is Map ? Map<String, dynamic>.from(j) : const {};
  }
}

/// Plataforma no formato da API ('android', 'ios', 'web').
String get plataformaApi {
  if (kIsWeb) return 'web';
  return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
}

/// Eventos de uso (abrir loja, buscar, clicar no WhatsApp...), base das
/// métricas do painel. Ficam numa fila e saem em lote a cada ~20 segundos e
/// quando o app vai para o segundo plano. Sem internet, voltam para a fila
/// (até [_limiteFila]). Nada aqui identifica o morador além do celular do
/// cadastro opcional, que a API só usa para ligar ao cadastro.
class Eventos {
  static const _limiteFila = 300;
  static const _kDispositivo = 'dispositivo_id';
  static final List<Map<String, dynamic>> _fila = [];
  static Timer? _relogio;
  static bool _enviando = false;
  static String? _dispositivo;
  static String? _versao;

  /// Território escolhido e celular do cadastro, preenchidos pelo app.
  static String? Function() territorioAtual = () => null;
  static String? Function() moradorAtual = () => null;

  /// Desligado nos testes de widget.
  static bool ativo = true;

  static void registrar(
    String tipo, {
    String? comercio,
    String? categoria,
    String? especialidade,
    String? termo,
    int? resultados,
  }) {
    if (!ativo) return;
    _fila.add({
      'tipo': tipo,
      'comercio': ?comercio,
      'categoria': ?categoria,
      'especialidade': ?especialidade,
      'termo': ?termo,
      'resultados': ?resultados,
      'territorio': ?territorioAtual(),
      'quando': DateTime.now().toUtc().toIso8601String(),
    });
    if (_fila.length > _limiteFila) {
      _fila.removeRange(0, _fila.length - _limiteFila);
    }
    _relogio ??= Timer(const Duration(seconds: 20), enviar);
  }

  static Future<String> _idDoDispositivo() async {
    if (_dispositivo != null) return _dispositivo!;
    try {
      final prefs = await SharedPreferences.getInstance();
      var id = prefs.getString(_kDispositivo);
      if (id == null || id.isEmpty) {
        final r = Random.secure();
        id = List.generate(
          16,
          (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
        await prefs.setString(_kDispositivo, id);
      }
      return _dispositivo = id;
    } catch (_) {
      return _dispositivo = '';
    }
  }

  static Future<String> _versaoDoApp() async {
    if (_versao != null) return _versao!;
    try {
      final p = await PackageInfo.fromPlatform();
      return _versao = '${p.version}+${p.buildNumber}';
    } catch (_) {
      return _versao = '';
    }
  }

  /// Manda o que está na fila (chamado sozinho; o app chama também ao pausar).
  static Future<void> enviar() async {
    _relogio?.cancel();
    _relogio = null;
    if (_enviando || _fila.isEmpty) return;
    _enviando = true;
    final lote = List<Map<String, dynamic>>.of(_fila.take(100));
    try {
      await ApiZapBairro.enviar('eventos', {
        'dispositivo': await _idDoDispositivo(),
        'plataforma': plataformaApi,
        'versao': await _versaoDoApp(),
        'territorio': ?territorioAtual(),
        'morador': ?moradorAtual(),
        'eventos': lote,
      });
      _fila.removeRange(0, min(lote.length, _fila.length));
    } on ErroApi catch (e) {
      // 4xx (fora o 429) não adianta repetir: descarta o lote.
      if (e.status >= 400 && e.status < 500 && e.status != 429) {
        _fila.removeRange(0, min(lote.length, _fila.length));
      }
      debugPrint('Eventos: $e');
    } catch (e) {
      debugPrint('Eventos: $e');
    } finally {
      _enviando = false;
      if (_fila.isNotEmpty) {
        _relogio ??= Timer(const Duration(seconds: 60), enviar);
      }
    }
  }
}
