// MORADOR: cadastro do primeiro acesso com celular (com DDD) e CEP.
//
// O CEP é o que faz o território funcionar sem GPS: pelos Correios (ViaCEP)
// sabemos o bairro e a cidade do morador e sugerimos o território dele.
//
// Fica salvo no aparelho e no servidor (API /moradores, um registro por
// celular com DDD). Não guardamos nome nem localização do GPS.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Android exige o cadastro no primeiro acesso. No iOS o morador pode pular:
/// a diretriz 5.1.1 da Apple proíbe exigir dado pessoal que não é essencial
/// ao app, e a 1.0 já foi recusada por isso em 2026-08-13 (cadastro de nome +
/// WhatsApp). Para exigir também no iOS, troque por `true`.
bool get kCadastroObrigatorio => defaultTargetPlatform != TargetPlatform.iOS;

/// DDDs válidos no Brasil (Anatel).
const Set<int> kDdds = {
  11, 12, 13, 14, 15, 16, 17, 18, 19, //
  21, 22, 24, 27, 28, //
  31, 32, 33, 34, 35, 37, 38, //
  41, 42, 43, 44, 45, 46, 47, 48, 49, //
  51, 53, 54, 55, //
  61, 62, 63, 64, 65, 66, 67, 68, 69, //
  71, 73, 74, 75, 77, 79, //
  81, 82, 83, 84, 85, 86, 87, 88, 89, //
  91, 92, 93, 94, 95, 96, 97, 98, 99,
};

String _digitos(String texto) => texto.replaceAll(RegExp(r'[^0-9]'), '');

/// Celular com DDD só com dígitos ("91985554004") ou null se não for um
/// celular válido. Aceita o número com +55 ou com o 0 da operadora na frente.
String? celularComDdd(String texto) {
  var d = _digitos(texto);
  if (d.length == 13 && d.startsWith('55')) d = d.substring(2);
  if (d.length == 12 && d.startsWith('0')) d = d.substring(1);
  if (d.length != 11) return null;
  if (!kDdds.contains(int.parse(d.substring(0, 2)))) return null;
  if (d[2] != '9') return null; // celular começa com 9 depois do DDD
  return d;
}

/// Por que o celular não serve, para a mensagem embaixo do campo.
String? erroDoCelular(String texto) {
  if (celularComDdd(texto) != null) return null;
  final d = _digitos(texto);
  if (d.isEmpty) return 'Informe seu celular com DDD';
  if (d.length == 8 || d.length == 9) return 'Faltou o DDD (ex.: 91)';
  if (d.length >= 2 && !kDdds.contains(int.tryParse(d.substring(0, 2)))) {
    return 'DDD inválido';
  }
  return 'Celular inválido: DDD + 9 dígitos (ex.: 91 98555-4004)';
}

/// CEP só com dígitos ou null se não tiver 8 números.
String? cepValido(String texto) {
  final d = _digitos(texto);
  if (d.length != 8 || d == '00000000') return null;
  return d;
}

/// "91985554004" -> "(91) 98555-4004".
String formatarCelular(String celular) {
  final d = _digitos(celular);
  if (d.length != 11) return celular;
  return '(${d.substring(0, 2)}) ${d.substring(2, 7)}-${d.substring(7)}';
}

/// "66823110" -> "66823-110".
String formatarCep(String cep) {
  final d = _digitos(cep);
  if (d.length != 8) return cep;
  return '${d.substring(0, 5)}-${d.substring(5)}';
}

// =====================================================================
// CEP: bairro e cidade pelos Correios (ViaCEP, gratuito e sem chave).
// =====================================================================
enum SituacaoCep { encontrado, naoExiste, semConexao }

class ConsultaCep {
  final SituacaoCep situacao;
  final String bairro;
  final String cidade;
  final String uf;

  /// Rua do CEP (vazio em CEP de cidade inteira). Usado no cadastro do negócio.
  final String logradouro;

  const ConsultaCep(
    this.situacao, {
    this.bairro = '',
    this.cidade = '',
    this.uf = '',
    this.logradouro = '',
  });
}

/// Interpreta a resposta do ViaCEP (separado da rede para dar para testar).
ConsultaCep lerRespostaViaCep(String corpo) {
  final json = jsonDecode(corpo);
  if (json is! Map || json['erro'] == true || json['erro'] == 'true') {
    return const ConsultaCep(SituacaoCep.naoExiste);
  }
  return ConsultaCep(
    SituacaoCep.encontrado,
    bairro: (json['bairro'] ?? '').toString(),
    cidade: (json['localidade'] ?? '').toString(),
    uf: (json['uf'] ?? '').toString(),
    logradouro: (json['logradouro'] ?? '').toString(),
  );
}

Future<ConsultaCep> consultarCep(String cep) async {
  final d = cepValido(cep);
  if (d == null) return const ConsultaCep(SituacaoCep.naoExiste);
  try {
    final resposta = await http
        .get(Uri.https('viacep.com.br', '/ws/$d/json/'))
        .timeout(const Duration(seconds: 8));
    if (resposta.statusCode == 400) {
      return const ConsultaCep(SituacaoCep.naoExiste);
    }
    if (resposta.statusCode != 200) {
      return const ConsultaCep(SituacaoCep.semConexao);
    }
    return lerRespostaViaCep(utf8.decode(resposta.bodyBytes));
  } catch (e) {
    debugPrint('Não foi possível consultar o CEP: $e');
    return const ConsultaCep(SituacaoCep.semConexao);
  }
}

// =====================================================================
// Cadastro salvo
// =====================================================================
class Morador {
  final String celular;
  final String cep;
  final String bairro;
  final String cidade;
  final String uf;

  const Morador({
    required this.celular,
    required this.cep,
    this.bairro = '',
    this.cidade = '',
    this.uf = '',
  });
}

class MoradorService {
  static const _kCelular = 'morador_celular';
  static const _kCep = 'morador_cep';
  static const _kBairro = 'morador_bairro';
  static const _kCidade = 'morador_cidade';
  static const _kUf = 'morador_uf';
  static const _kPulou = 'morador_pulou_cadastro';

  /// Cadastro desta sessão, para a tela de território não ler o disco toda
  /// hora. Atualizado em [atual] e [salvar].
  static final ValueNotifier<Morador?> cadastro = ValueNotifier(null);

  static Future<Morador?> atual() async {
    final prefs = await SharedPreferences.getInstance();
    final celular = prefs.getString(_kCelular) ?? '';
    final cep = prefs.getString(_kCep) ?? '';
    final m = (celular.isEmpty || cep.isEmpty)
        ? null
        : Morador(
            celular: celular,
            cep: cep,
            bairro: prefs.getString(_kBairro) ?? '',
            cidade: prefs.getString(_kCidade) ?? '',
            uf: prefs.getString(_kUf) ?? '',
          );
    cadastro.value = m;
    return m;
  }

  /// Precisa mostrar o cadastro ao abrir o app?
  static Future<bool> precisaPedir() async {
    if (await atual() != null) return false;
    if (kCadastroObrigatorio) return true;
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_kPulou) ?? false);
  }

  /// iOS: o morador tocou em "Agora não"; não perguntamos de novo sozinhos.
  static Future<void> marcarQuePulou() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPulou, true);
  }

  static Future<void> salvar(Morador m, {String territorio = ''}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCelular, m.celular);
    await prefs.setString(_kCep, m.cep);
    await prefs.setString(_kBairro, m.bairro);
    await prefs.setString(_kCidade, m.cidade);
    await prefs.setString(_kUf, m.uf);
    cadastro.value = m;

    // Sem await: o app segue na hora. Sem internet, fica marcado para
    // reenviar na próxima abertura (reenviarSePreciso, chamado no main()).
    await prefs.setString(_kTerritorioEnvio, territorio);
    await prefs.setBool(_kPendenteEnvio, true);
    unawaited(_enviar(m, territorio));
  }

  static const _kPendenteEnvio = 'morador_envio_pendente';
  static const _kTerritorioEnvio = 'morador_envio_territorio';

  static Future<void> _enviar(Morador m, String territorio) async {
    try {
      await ApiZapBairro.enviar('moradores', {
        'telefone': m.celular,
        'cep': m.cep,
        'bairro': m.bairro,
        'cidade': m.cidade,
        'uf': m.uf,
        'territorio': territorio,
        'plataforma': plataformaApi,
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kPendenteEnvio, false);
    } on ErroApi catch (e) {
      // Recusado pelo servidor (dado inválido): não adianta reenviar.
      if (e.status >= 400 && e.status < 500 && e.status != 429) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_kPendenteEnvio, false);
      }
      debugPrint('Não foi possível salvar o morador: $e');
    } catch (e) {
      debugPrint('Não foi possível salvar o morador: $e');
    }
  }

  /// Cadastro feito sem internet: manda agora.
  static Future<void> reenviarSePreciso() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_kPendenteEnvio) ?? false)) return;
      final m = await atual();
      if (m == null) return;
      await _enviar(m, prefs.getString(_kTerritorioEnvio) ?? '');
    } catch (e) {
      debugPrint('Reenvio do morador: $e');
    }
  }
}
