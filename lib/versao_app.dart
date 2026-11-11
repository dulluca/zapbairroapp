// Aviso de versao nova (tarefa 4285 do Spacelist).
//
// Ao abrir (e ao voltar para o app depois de algumas horas), o app compara a
// build instalada (o numero depois do "+" no pubspec) com o arquivo
// https://zapbairro.com.br/app/versao.json, editado pela tela "Versao do app"
// do painel do site:
//
//   {
//     "android": {"versao": "1.3.0", "build": 13, "minima": 11,
//                 "loja": "https://play.google.com/store/apps/details?id=com.zapbairro.app"},
//     "ios":     {"versao": "1.3.0", "build": 13, "minima": 0, "loja": ""},
//     "titulo":   "Nova versao do ZapBairro",
//     "mensagem": "Tem novidade no app: ..."
//   }
//
// - build instalada < "build": aviso com "Atualizar" e "Agora nao". Quem toca
//   em "Agora nao" so e lembrado de novo depois de [kDiasEntreLembretes] dias
//   (ou quando sair outra build).
// - build instalada < "minima": aviso obrigatorio, sem "Agora nao".
// - Sem link da loja da plataforma, sem internet ou arquivo com defeito: nada
//   acontece. O aviso nunca impede o app de abrir por falha nossa.
//
// Nao depende do Firestore: continua valendo depois da troca para MySQL, e e
// por ele que avisaremos quem ficou na versao antiga.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const String kVersaoUrl = 'https://zapbairro.com.br/app/versao.json';

/// Depois do "Agora nao", quantos dias ate lembrar de novo da mesma build.
const int kDiasEntreLembretes = 3;

/// Intervalo minimo entre duas consultas ao arquivo quando o app volta do
/// segundo plano.
const Duration kIntervaloVerificacao = Duration(hours: 6);

enum TipoAviso { nenhum, opcional, obrigatorio }

class InfoVersao {
  final String versao;
  final int build;
  final int minima;
  final Uri? loja;
  final String titulo;
  final String mensagem;

  const InfoVersao({
    required this.versao,
    required this.build,
    required this.minima,
    required this.loja,
    this.titulo = '',
    this.mensagem = '',
  });
}

int _inteiro(Object? valor) {
  if (valor is int) return valor;
  if (valor is num) return valor.toInt();
  if (valor is String) return int.tryParse(valor.trim()) ?? 0;
  return 0;
}

String _texto(Object? valor) => valor is String ? valor.trim() : '';

/// Le o versao.json para a plataforma ('android' ou 'ios'). Devolve null se o
/// arquivo nao tiver o bloco da plataforma ou nao for JSON valido.
InfoVersao? lerInfoVersao(String textoJson, String plataforma) {
  Object? raiz;
  try {
    raiz = jsonDecode(textoJson);
  } on FormatException {
    return null;
  }
  if (raiz is! Map) return null;
  final bloco = raiz[plataforma];
  if (bloco is! Map) return null;

  final link = _texto(bloco['loja']);
  final loja = link.isEmpty ? null : Uri.tryParse(link);
  final valida =
      loja != null &&
      (loja.scheme == 'https' ||
          loja.scheme == 'market' ||
          loja.scheme == 'itms-apps');

  return InfoVersao(
    versao: _texto(bloco['versao']),
    build: _inteiro(bloco['build']),
    minima: _inteiro(bloco['minima']),
    loja: valida ? loja : null,
    titulo: _texto(raiz['titulo']),
    mensagem: _texto(raiz['mensagem']),
  );
}

/// Que aviso a build instalada recebe. Sem link da loja nao ha para onde
/// mandar o morador, entao nao avisa.
TipoAviso decidirAviso({
  required int buildInstalada,
  required InfoVersao info,
}) {
  if (info.loja == null || buildInstalada <= 0) return TipoAviso.nenhum;
  if (buildInstalada < info.minima) return TipoAviso.obrigatorio;
  if (buildInstalada < info.build) return TipoAviso.opcional;
  return TipoAviso.nenhum;
}

/// O aviso opcional aparece de novo? Nao, se o morador tocou em "Agora nao"
/// para esta mesma build ha menos de [kDiasEntreLembretes] dias.
bool deveLembrar({
  required int buildOferecida,
  required int? buildAdiada,
  required DateTime? adiadaEm,
  required DateTime agora,
}) {
  if (buildAdiada == null || adiadaEm == null) return true;
  if (buildAdiada != buildOferecida) return true;
  return agora.difference(adiadaEm) >=
      const Duration(days: kDiasEntreLembretes);
}

class VerificadorVersao {
  static const _kBuildAdiada = 'versao_build_adiada';
  static const _kAdiadaEm = 'versao_adiada_em';

  static Future<InfoVersao?>? _consulta;
  static DateTime? _consultadaEm;
  static bool _avisoAberto = false;

  /// Comeca a consulta sem esperar (chamado no main(), enquanto o app sobe).
  /// Os testes de widget nao passam pelo main(), entao nao consultam a rede.
  static void iniciar() {
    _consulta = _buscar();
    _consultadaEm = DateTime.now();
  }

  /// O app voltou do segundo plano: consulta de novo se ja passou
  /// [kIntervaloVerificacao] desde a ultima vez.
  static bool renovarSeVencida() {
    final ultima = _consultadaEm;
    if (ultima == null) return false; // nunca iniciado (testes)
    if (DateTime.now().difference(ultima) < kIntervaloVerificacao) {
      return false;
    }
    iniciar();
    return true;
  }

  static String? get _plataforma {
    if (kIsWeb) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return null;
    }
  }

  static Future<InfoVersao?> _buscar() async {
    final plataforma = _plataforma;
    if (plataforma == null) return null;
    // O minuto na URL fura cache de proxy/CDN sem estourar o servidor.
    final minuto = DateTime.now().millisecondsSinceEpoch ~/ 60000;
    final uri = Uri.parse('$kVersaoUrl?t=$minuto');
    try {
      final resposta = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resposta.statusCode != 200) return null;
      return lerInfoVersao(utf8.decode(resposta.bodyBytes), plataforma);
    } catch (e) {
      debugPrint('Aviso de versao: sem consulta ($e)');
      return null;
    }
  }

  static Future<int> _buildInstalada() async {
    try {
      final pacote = await PackageInfo.fromPlatform();
      return int.tryParse(pacote.buildNumber) ?? 0;
    } catch (e) {
      return 0;
    }
  }

  /// Mostra o aviso se a consulta disser que ha versao nova. Espera a consulta
  /// terminar (ela comecou no main, normalmente ja acabou).
  static Future<void> mostrarSePreciso(BuildContext context) async {
    final consulta = _consulta;
    if (consulta == null || _avisoAberto) return;
    final info = await consulta;
    if (info == null) return;
    final instalada = await _buildInstalada();
    final tipo = decidirAviso(buildInstalada: instalada, info: info);
    if (tipo == TipoAviso.nenhum) return;

    if (tipo == TipoAviso.opcional) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final adiadaEm = prefs.getString(_kAdiadaEm);
        if (!deveLembrar(
          buildOferecida: info.build,
          buildAdiada: prefs.getInt(_kBuildAdiada),
          adiadaEm: adiadaEm == null ? null : DateTime.tryParse(adiadaEm),
          agora: DateTime.now(),
        )) {
          return;
        }
      } catch (_) {
        // Sem preferencias, avisa mesmo assim.
      }
    }

    if (!context.mounted || _avisoAberto) return;
    _avisoAberto = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: tipo == TipoAviso.opcional,
        builder: (_) => AvisoVersaoNova(info: info, tipo: tipo),
      );
    } finally {
      _avisoAberto = false;
    }
  }

  static Future<void> adiar(int build) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kBuildAdiada, build);
      await prefs.setString(_kAdiadaEm, DateTime.now().toIso8601String());
    } catch (_) {}
  }

  /// Abre a loja. No Android tenta o app da Play Store direto (market://) e,
  /// se nao der, o link https.
  static Future<void> abrirLoja(Uri loja) async {
    if (loja.host == 'play.google.com') {
      final id = loja.queryParameters['id'];
      if (id != null && id.isNotEmpty) {
        try {
          if (await launchUrl(
            Uri.parse('market://details?id=$id'),
            mode: LaunchMode.externalApplication,
          )) {
            return;
          }
        } catch (_) {}
      }
    }
    try {
      await launchUrl(loja, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Aviso de versao: nao abriu a loja ($e)');
    }
  }
}

class AvisoVersaoNova extends StatelessWidget {
  final InfoVersao info;
  final TipoAviso tipo;

  const AvisoVersaoNova({super.key, required this.info, required this.tipo});

  bool get _obrigatorio => tipo == TipoAviso.obrigatorio;

  @override
  Widget build(BuildContext context) {
    final titulo = info.titulo.isNotEmpty
        ? info.titulo
        : 'Nova versão do ZapBairro';
    final mensagem = _obrigatorio
        ? 'Esta versão do app não é mais atendida. Atualize para continuar '
              'usando o ZapBairro.'
        : (info.mensagem.isNotEmpty
              ? info.mensagem
              : 'Tem novidade no ZapBairro. Atualize para aproveitar.');
    final loja = defaultTargetPlatform == TargetPlatform.iOS
        ? 'App Store'
        : 'Google Play';

    return PopScope(
      canPop: !_obrigatorio,
      child: AlertDialog(
        icon: Icon(Icons.system_update, size: 40, color: Colors.green[800]),
        title: Text(titulo, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(mensagem, textAlign: TextAlign.center),
            if (info.versao.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Versão ${info.versao}',
                style: TextStyle(color: Colors.grey[600], fontSize: 13),
              ),
            ],
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          if (!_obrigatorio)
            TextButton(
              onPressed: () {
                VerificadorVersao.adiar(info.build);
                Navigator.of(context).pop();
              },
              child: const Text('Agora não'),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.green[800]),
            icon: const Icon(Icons.download),
            label: const Text('Atualizar'),
            onPressed: () {
              final destino = info.loja;
              if (destino != null) VerificadorVersao.abrirLoja(destino);
              // Obrigatorio: o aviso fica aberto ate a build nova ser
              // instalada (o app reinicia na atualizacao).
              if (!_obrigatorio) Navigator.of(context).pop();
            },
          ),
        ],
        contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        semanticLabel: 'Atualizar pelo $loja',
      ),
    );
  }
}
