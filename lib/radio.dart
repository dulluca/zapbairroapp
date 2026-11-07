// RÁDIO ZAPBAIRRO: a programação da rádio tocando dentro do app.
//
// O endereço da rádio (kRadioUrl) hoje é uma página com um player HTML e uma
// lista de faixas em MP3 (músicas e comerciais). O app lê essa lista da
// própria página e toca em sequência, sem parar: o que a equipe da rádio
// mudar na página aparece no app sem atualização. Se o endereço virar um
// stream de áudio direto (Icecast/Shoutcast), ele toca do mesmo jeito. Se a
// página mudar de formato e não der para ler, o app abre a página no
// navegador.
//
// Toca enquanto o app está aberto, inclusive navegando entre as telas (a
// barrinha da rádio fica no rodapé). Ao sair do app ou bloquear a tela,
// pausa: tocar em segundo plano exige o serviço de mídia do Android, com
// notificação e declaração no Play Console.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:url_launcher/url_launcher.dart';

const String kRadioUrl = 'https://red-sound-c3cf.niltonsilva23.workers.dev/';

class FaixaRadio {
  final String titulo;
  final String tipo;
  final Uri endereco;

  const FaixaRadio(this.titulo, this.tipo, this.endereco);
}

final RegExp _objetoComSrc = RegExp(
  r'''\{[^{}]*?\bsrc\s*:\s*(["'`])([^"'`]+)\1[^{}]*\}''',
);

final RegExp _naoEAudio = RegExp(
  r'\.(js|css|png|jpe?g|gif|svg|webp|ico|html?)(\?|#|$)',
  caseSensitive: false,
);

/// Lê a lista de faixas do player HTML: objetos `{ title, type, src }` no
/// JavaScript da página. Os endereços relativos valem a partir de [base].
List<FaixaRadio> lerFaixasDaPagina(String html, Uri base) {
  String campo(String bloco, String nome) =>
      RegExp('\\b$nome\\s*:\\s*(["\'`])(.*?)\\1').firstMatch(bloco)?.group(2) ??
      '';

  final faixas = <FaixaRadio>[];
  for (final m in _objetoComSrc.allMatches(html)) {
    final src = m.group(2)!.trim();
    if (src.isEmpty || _naoEAudio.hasMatch(src)) continue;
    final bloco = m.group(0)!;
    final endereco = base.resolve(src);
    final titulo = campo(bloco, 'title');
    faixas.add(
      FaixaRadio(
        titulo.isEmpty
            ? Uri.decodeComponent(endereco.pathSegments.last)
            : titulo,
        campo(bloco, 'type'),
        endereco,
      ),
    );
  }
  return faixas;
}

enum EstadoRadio { parada, carregando, tocando, pausada, erro }

class RadioService with WidgetsBindingObserver {
  RadioService._();

  static final RadioService instancia = RadioService._();

  final ValueNotifier<EstadoRadio> estado = ValueNotifier(EstadoRadio.parada);
  final ValueNotifier<FaixaRadio?> faixa = ValueNotifier(null);

  /// A tela da rádio está aberta (a barrinha do rodapé some).
  final ValueNotifier<bool> telaAberta = ValueNotifier(false);

  List<FaixaRadio> faixas = const [];
  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _escutas = [];

  /// Rádio ligada (tocando, carregando ou pausada): mostra a barrinha.
  bool get ligada =>
      estado.value != EstadoRadio.parada && estado.value != EstadoRadio.erro;

  Stream<Duration> get posicao =>
      _player?.positionStream ?? const Stream<Duration>.empty();
  Duration? get duracao => _player?.duration;

  int get indice => _player?.currentIndex ?? 0;

  Future<void> alternar() async {
    if (estado.value == EstadoRadio.tocando ||
        estado.value == EstadoRadio.carregando) {
      await pausar();
    } else {
      await tocar();
    }
  }

  Future<void> tocar() async {
    final player = _player;
    if (player != null &&
        faixas.isNotEmpty &&
        estado.value != EstadoRadio.erro) {
      unawaited(player.play());
      return;
    }
    // Primeira vez ou depois de um erro: lê a página de novo.
    await _descartar();
    estado.value = EstadoRadio.carregando;
    try {
      final lista = await _carregarFaixas();
      if (lista.isEmpty) throw const FormatException('página sem faixas');
      faixas = lista;
      final p = _player = AudioPlayer();
      WidgetsBinding.instance.addObserver(this);
      _escutas
        ..add(p.playerStateStream.listen(_aoMudarEstado))
        ..add(
          p.currentIndexStream.listen((i) {
            if (i != null && i < faixas.length) faixa.value = faixas[i];
          }),
        )
        ..add(
          p.playbackEventStream.listen(
            (_) {},
            onError: (Object e, StackTrace _) {
              debugPrint('Rádio: erro ao tocar: $e');
              estado.value = EstadoRadio.erro;
            },
          ),
        );
      await p.setAudioSources([
        for (final f in faixas) AudioSource.uri(f.endereco),
      ]);
      await p.setLoopMode(LoopMode.all);
      faixa.value = faixas.first;
      // play() só termina quando a música para: não espera.
      unawaited(p.play());
    } catch (e) {
      debugPrint('Rádio: não foi possível tocar: $e');
      await _descartar();
      estado.value = EstadoRadio.erro;
    }
  }

  Future<void> pausar() async => _player?.pause();

  Future<void> proxima() async => _player?.seekToNext();

  Future<void> anterior() async {
    final p = _player;
    if (p == null) return;
    // Como no player da página: no começo da faixa volta para a anterior;
    // depois de alguns segundos, recomeça a mesma.
    if (p.position > const Duration(seconds: 4)) {
      await p.seek(Duration.zero);
    } else {
      await p.seekToPrevious();
    }
  }

  /// Desliga de vez (botão X da barrinha).
  Future<void> desligar() async {
    await _descartar();
    faixa.value = null;
    estado.value = EstadoRadio.parada;
  }

  Future<void> _descartar() async {
    for (final e in _escutas) {
      await e.cancel();
    }
    _escutas.clear();
    final p = _player;
    _player = null;
    faixas = const [];
    WidgetsBinding.instance.removeObserver(this);
    await p?.dispose();
  }

  void _aoMudarEstado(PlayerState s) {
    if (estado.value == EstadoRadio.erro) return;
    final carregando =
        s.processingState == ProcessingState.loading ||
        s.processingState == ProcessingState.buffering;
    estado.value = !s.playing
        ? EstadoRadio.pausada
        : carregando
        ? EstadoRadio.carregando
        : EstadoRadio.tocando;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      pausar();
    }
  }

  /// Baixa a página da rádio. Se o endereço já for áudio, é uma faixa só
  /// (stream ao vivo).
  Future<List<FaixaRadio>> _carregarFaixas() async {
    final uri = Uri.parse(kRadioUrl);
    final cliente = http.Client();
    try {
      final resposta = await cliente
          .send(http.Request('GET', uri))
          .timeout(const Duration(seconds: 12));
      final tipo = resposta.headers['content-type'] ?? '';
      if (tipo.startsWith('audio/') || tipo.contains('mpegurl')) {
        return [FaixaRadio('Rádio ZapBairro ao vivo', 'Ao vivo', uri)];
      }
      if (resposta.statusCode != 200) {
        throw http.ClientException('HTTP ${resposta.statusCode}', uri);
      }
      final html = await resposta.stream
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      return lerFaixasDaPagina(html, uri);
    } finally {
      cliente.close();
    }
  }
}

Future<void> abrirRadioNoNavegador() =>
    launchUrl(Uri.parse(kRadioUrl), mode: LaunchMode.externalApplication);

void abrirTelaRadio(BuildContext context) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const TelaRadio()));
}

// =====================================================================
// TELA DA RÁDIO (cores da página da rádio)
// =====================================================================
const Color _fundo = Color(0xFF101820);
const Color _fundoClaro = Color(0xFF263746);
const Color _amarelo = Color(0xFFF7C948);
const Color _cinza = Color(0xFFAEBBC5);

class TelaRadio extends StatefulWidget {
  const TelaRadio({super.key});

  @override
  State<TelaRadio> createState() => _TelaRadioState();
}

class _TelaRadioState extends State<TelaRadio> {
  final radio = RadioService.instancia;

  @override
  void initState() {
    super.initState();
    radio.telaAberta.value = true;
  }

  @override
  void dispose() {
    radio.telaAberta.value = false;
    super.dispose();
  }

  String _relogio(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _fundo,
      appBar: AppBar(
        backgroundColor: _fundo,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Rádio ZapBairro'),
      ),
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.topCenter,
            radius: 1.3,
            colors: [_fundoClaro, _fundo, Color(0xFF080D12)],
          ),
        ),
        child: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: Listenable.merge([radio.estado, radio.faixa]),
            builder: (context, _) {
              final estado = radio.estado.value;
              final faixa = radio.faixa.value;
              final tocando =
                  estado == EstadoRadio.tocando ||
                  estado == EstadoRadio.carregando;
              return ListView(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
                children: [
                  Center(
                    child: Container(
                      width: 92,
                      height: 92,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: const LinearGradient(
                          colors: [_amarelo, Color(0xFFFF8C42)],
                        ),
                      ),
                      child: Icon(
                        tocando ? Icons.graphic_eq : Icons.radio,
                        size: 46,
                        color: _fundo,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'RÁDIO ZAPBAIRRO',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Seu local está aqui!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _amarelo, fontSize: 14),
                  ),
                  const SizedBox(height: 26),
                  const Text(
                    '● RÁDIO ONLINE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFFFCF4A),
                      fontSize: 11,
                      letterSpacing: 2.2,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    faixa?.titulo ?? 'Toque para ouvir a programação',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      height: 1.3,
                    ),
                  ),
                  if ((faixa?.tipo ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      faixa!.tipo,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _cinza, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (radio.ligada) _progresso(),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        iconSize: 34,
                        color: Colors.white,
                        tooltip: 'Faixa anterior',
                        onPressed: radio.ligada ? radio.anterior : null,
                        icon: const Icon(Icons.skip_previous),
                      ),
                      const SizedBox(width: 18),
                      _botaoTocar(estado),
                      const SizedBox(width: 18),
                      IconButton(
                        iconSize: 34,
                        color: Colors.white,
                        tooltip: 'Próxima faixa',
                        onPressed: radio.ligada ? radio.proxima : null,
                        icon: const Icon(Icons.skip_next),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    switch (estado) {
                      EstadoRadio.parada => 'Toque em ▶ para ouvir.',
                      EstadoRadio.carregando => 'Carregando a programação...',
                      EstadoRadio.tocando =>
                        'Tocando. Pode navegar pelo app que a rádio continua.',
                      EstadoRadio.pausada => 'Pausada.',
                      EstadoRadio.erro =>
                        'Não foi possível tocar agora. Confira a internet.',
                    },
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _cinza, fontSize: 12.5),
                  ),
                  if (estado == EstadoRadio.erro)
                    Center(
                      child: TextButton(
                        onPressed: abrirRadioNoNavegador,
                        child: const Text(
                          'Abrir a rádio no navegador',
                          style: TextStyle(color: _amarelo),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _botaoTocar(EstadoRadio estado) {
    final carregando = estado == EstadoRadio.carregando;
    final tocando = estado == EstadoRadio.tocando;
    return SizedBox(
      width: 74,
      height: 74,
      child: Material(
        color: _amarelo,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: radio.alternar,
          child: Center(
            child: carregando
                ? const SizedBox(
                    width: 30,
                    height: 30,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: _fundo,
                    ),
                  )
                : Icon(
                    tocando ? Icons.pause : Icons.play_arrow,
                    size: 40,
                    color: _fundo,
                    semanticLabel: tocando ? 'Pausar' : 'Tocar',
                  ),
          ),
        ),
      ),
    );
  }

  Widget _progresso() {
    return StreamBuilder<Duration>(
      stream: radio.posicao,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        final total = radio.duracao;
        final fracao = total == null || total.inMilliseconds == 0
            ? null
            : (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
        return Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: fracao,
                minHeight: 5,
                color: _amarelo,
                backgroundColor: Colors.white12,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _relogio(pos),
                  style: const TextStyle(color: _cinza, fontSize: 11),
                ),
                Text(
                  total == null ? '' : _relogio(total),
                  style: const TextStyle(color: _cinza, fontSize: 11),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

// =====================================================================
// BARRINHA DO RODAPÉ: aparece em todas as telas enquanto a rádio está
// ligada (menos na própria tela da rádio).
// =====================================================================
class ComBarraDaRadio extends StatelessWidget {
  final Widget child;
  final GlobalKey<NavigatorState> navegador;

  const ComBarraDaRadio({
    super.key,
    required this.child,
    required this.navegador,
  });

  @override
  Widget build(BuildContext context) {
    final radio = RadioService.instancia;
    return ListenableBuilder(
      listenable: Listenable.merge([
        radio.estado,
        radio.faixa,
        radio.telaAberta,
      ]),
      builder: (context, _) {
        final media = MediaQuery.of(context);
        // Com o teclado aberto a barrinha some (ficaria atrás dele).
        final mostrar =
            radio.ligada &&
            !radio.telaAberta.value &&
            media.viewInsets.bottom == 0;
        final tocando = radio.estado.value == EstadoRadio.tocando;
        // A árvore do app (child) fica sempre no mesmo lugar: trocar o
        // formato dela recriaria a navegação e o app voltaria ao início.
        return Column(
          children: [
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: mostrar,
                child: child,
              ),
            ),
            if (mostrar)
              Material(
                color: _fundo,
                child: InkWell(
                  onTap: () => navegador.currentState?.push(
                    MaterialPageRoute(builder: (_) => const TelaRadio()),
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(bottom: media.padding.bottom),
                    child: SizedBox(
                      height: 54,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Icon(
                            tocando ? Icons.graphic_eq : Icons.radio,
                            color: _amarelo,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'RÁDIO ZAPBAIRRO',
                                  style: TextStyle(
                                    color: _amarelo,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1,
                                  ),
                                ),
                                Text(
                                  radio.faixa.value?.titulo ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            color: Colors.white,
                            onPressed: radio.alternar,
                            icon: Icon(
                              tocando ? Icons.pause : Icons.play_arrow,
                              semanticLabel: tocando ? 'Pausar' : 'Tocar',
                            ),
                          ),
                          IconButton(
                            color: _cinza,
                            onPressed: radio.desligar,
                            icon: const Icon(
                              Icons.close,
                              semanticLabel: 'Desligar a rádio',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
