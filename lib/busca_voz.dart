// Pesquisa por voz: o botão de microfone dos campos de busca. Quem transcreve
// é o reconhecimento de fala do próprio aparelho (Android, iOS ou navegador);
// o app não grava nem guarda o áudio.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'radio.dart';

enum FalhaVoz { semSuporte, negado, semRede, naoEntendeu, outra }

/// O que o reconhecedor do aparelho oferece. Separado para os testes.
abstract class ReconhecedorVoz {
  /// Trocado nos testes.
  static ReconhecedorVoz atual = ReconhecedorDoAparelho();

  /// Pede a permissão, se preciso. Devolve null quando dá para ouvir.
  Future<FalhaVoz?> preparar();

  /// [aoOuvir] recebe o texto até agora; [aoTerminar] é chamado no fim, com a
  /// falha, se houve.
  Future<void> ouvir({
    required void Function(String texto, bool fim) aoOuvir,
    required void Function(FalhaVoz? falha) aoTerminar,
  });

  Future<void> cancelar();
}

class ReconhecedorDoAparelho implements ReconhecedorVoz {
  final SpeechToText _fala = SpeechToText();

  @override
  Future<FalhaVoz?> preparar() async {
    try {
      // Cada abertura troca os avisos: o plugin só guarda os da primeira.
      _fala.errorListener = null;
      _fala.statusListener = null;
      final pronto = await _fala.initialize(
        // Só o microfone: sem pedir permissão de Bluetooth.
        options: [SpeechToText.androidNoBluetooth],
      );
      if (pronto) return null;
      return await _fala.hasPermission ? FalhaVoz.semSuporte : FalhaVoz.negado;
    } on MissingPluginException {
      return FalhaVoz.semSuporte;
    } on PlatformException catch (e) {
      debugPrint('Voz: ${e.code} ${e.message}');
      return FalhaVoz.semSuporte;
    } catch (e) {
      debugPrint('Voz: $e');
      return FalhaVoz.semSuporte;
    }
  }

  @override
  Future<void> ouvir({
    required void Function(String texto, bool fim) aoOuvir,
    required void Function(FalhaVoz? falha) aoTerminar,
  }) async {
    _fala.errorListener = (e) => aoTerminar(falhaDoErro(e.errorMsg));
    _fala.statusListener = (s) {
      if (s == SpeechToText.doneStatus) aoTerminar(null);
    };
    try {
      await _fala.listen(
        onResult: (r) => aoOuvir(r.recognizedWords, r.finalResult),
        listenOptions: SpeechListenOptions(
          localeId: 'pt-BR',
          listenMode: ListenMode.search,
          cancelOnError: true,
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      debugPrint('Voz: $e');
      aoTerminar(FalhaVoz.outra);
    }
  }

  @override
  Future<void> cancelar() async {
    _fala.errorListener = null;
    _fala.statusListener = null;
    try {
      await _fala.cancel();
    } catch (e) {
      debugPrint('Voz: $e');
    }
  }
}

/// Traduz o código de erro do plugin.
FalhaVoz falhaDoErro(String codigo) {
  if (codigo.contains('permission') || codigo.contains('not-allowed')) {
    return FalhaVoz.negado;
  }
  if (codigo.contains('network') || codigo.contains('server')) {
    return FalhaVoz.semRede;
  }
  if (codigo.contains('no_match') ||
      codigo.contains('speech_timeout') ||
      codigo.contains('no-speech')) {
    return FalhaVoz.naoEntendeu;
  }
  if (codigo.contains('language') ||
      codigo.contains('disabled') ||
      codigo.contains('not_installed') ||
      codigo.contains('service-not-allowed')) {
    return FalhaVoz.semSuporte;
  }
  return FalhaVoz.outra;
}

String mensagemDaFalha(FalhaVoz falha) => switch (falha) {
  FalhaVoz.negado =>
    'O microfone não está liberado para o ZapBairro. Libere nas configurações '
        'do aparelho ou digite o que procura.',
  FalhaVoz.semSuporte =>
    'Este aparelho não oferece pesquisa por voz em português. Digite o que '
        'procura.',
  FalhaVoz.semRede =>
    'A pesquisa por voz precisa de internet. Confira a conexão e tente de novo.',
  FalhaVoz.naoEntendeu =>
    'Não deu para entender. Toque no microfone e fale de '
        'novo.',
  FalhaVoz.outra =>
    'A pesquisa por voz falhou. Tente de novo ou digite o que '
        'procura.',
};

/// O microfone do campo de busca. Chama [aoFalar] com o texto entendido.
class BotaoVoz extends StatefulWidget {
  final void Function(String texto) aoFalar;

  const BotaoVoz({super.key, required this.aoFalar});

  @override
  State<BotaoVoz> createState() => _BotaoVozState();
}

class _BotaoVozState extends State<BotaoVoz> {
  bool _ocupado = false;

  Future<void> _tocar() async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    FocusScope.of(context).unfocus();
    try {
      final falha = await ReconhecedorVoz.atual.preparar();
      if (!mounted) return;
      if (falha != null) {
        _avisar(falha);
        return;
      }
      // A rádio tocando entraria no microfone.
      final radio = RadioService.instancia;
      final tocava = radio.estado.value == EstadoRadio.tocando;
      if (tocava) await radio.pausar();
      if (!mounted) return;
      final resposta = await showModalBottomSheet<Object>(
        context: context,
        builder: (_) => const PainelOuvindo(),
      );
      if (tocava) unawaited(radio.tocar());
      if (!mounted) return;
      if (resposta is FalhaVoz) _avisar(resposta);
      if (resposta is String) widget.aoFalar(resposta);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  void _avisar(FalhaVoz falha) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(mensagemDaFalha(falha)),
          duration: const Duration(seconds: 6),
          action: falha == FalhaVoz.negado && !kIsWeb
              ? SnackBarAction(
                  label: 'Configurações',
                  onPressed: () => Geolocator.openAppSettings(),
                )
              : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Pesquisar por voz',
    icon: Icon(Icons.mic, color: Colors.green[700]),
    onPressed: _ocupado ? null : _tocar,
  );
}

/// Painel "Estou ouvindo": fecha devolvendo o texto (String), a [FalhaVoz] ou
/// null quando a pessoa cancela.
class PainelOuvindo extends StatefulWidget {
  const PainelOuvindo({super.key});

  @override
  State<PainelOuvindo> createState() => _PainelOuvindoState();
}

class _PainelOuvindoState extends State<PainelOuvindo> {
  String _texto = '';
  bool _fechado = false;
  Timer? _espera;
  Timer? _limite;

  @override
  void initState() {
    super.initState();
    // Rede de segurança: aparelho que nunca avisa que terminou.
    _limite = Timer(const Duration(seconds: 25), _terminar);
    ReconhecedorVoz.atual.ouvir(
      aoOuvir: (texto, fim) {
        if (!mounted || _fechado) return;
        if (texto.trim().isNotEmpty) setState(() => _texto = texto.trim());
        if (fim) _terminar();
      },
      aoTerminar: (falha) {
        if (!mounted || _fechado) return;
        // O texto final às vezes chega logo depois do aviso de fim.
        _espera ??= Timer(
          const Duration(milliseconds: 900),
          () => _terminar(falha),
        );
      },
    );
  }

  void _terminar([FalhaVoz? falha]) {
    if (!mounted || _fechado) return;
    _fechado = true;
    Navigator.of(
      context,
    ).pop<Object>(_texto.isNotEmpty ? _texto : falha ?? FalhaVoz.naoEntendeu);
  }

  @override
  void dispose() {
    _fechado = true;
    _espera?.cancel();
    _limite?.cancel();
    ReconhecedorVoz.atual.cancelar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.mic, size: 56, color: Colors.green[700]),
            const SizedBox(height: 12),
            const Text(
              'Estou ouvindo...',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _texto.isEmpty
                  ? 'Fale o que você procura, como "advogado" ou "pizzaria".'
                  : _texto,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Cancelar'),
                ),
                if (_texto.isNotEmpty)
                  TextButton(onPressed: _terminar, child: const Text('Buscar')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
