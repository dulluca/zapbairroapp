import 'package:flutter_test/flutter_test.dart';
import 'package:zapbairro/radio.dart';

// Trecho da página da rádio como estava em 2026-11-07 (CSS com chaves e a
// lista de faixas no JavaScript).
const _pagina = '''
<style>
  .player { width: min(100%, 440px); padding: 30px 25px 24px; }
  @font-face { font-family: X; src: url(fonte.woff2); }
</style>
<audio id="audio" preload="metadata"></audio>
<script>
(() => {
  const tracks = [
    { title: "Cazuza — Exagerado", type: "Música 1 de 3", src: "audio/01-cazuza-exagerado.mp3" },
    { title: "Comercial 1 — Rádio ZapBairro", type: "Publicidade 2 de 3", src: "audio/02-comercial-zapbairro.mp3" },
    { title: "Barão Vermelho — O Poeta Está Vivo", type: "Música 3 de 3", src: "audio/03-barao-vermelho-o-poeta-esta-vivo.mp3" }
  ];
  const audio = document.getElementById("audio");
})();
</script>
''';

void main() {
  final base = Uri.parse(kRadioUrl);

  test('lê as faixas da página na ordem', () {
    final faixas = lerFaixasDaPagina(_pagina, base);
    expect(faixas.map((f) => f.titulo), [
      'Cazuza — Exagerado',
      'Comercial 1 — Rádio ZapBairro',
      'Barão Vermelho — O Poeta Está Vivo',
    ]);
    expect(faixas[1].tipo, 'Publicidade 2 de 3');
    expect(
      faixas.first.endereco.toString(),
      'https://red-sound-c3cf.niltonsilva23.workers.dev/audio/01-cazuza-exagerado.mp3',
    );
  });

  test('aspas simples, outra ordem dos campos e endereço completo', () {
    const js = """
      const tracks = [
        { src: 'https://cdn.exemplo.com/a.mp3', title: 'Faixa A' },
        { type: 'Vinheta', src: "/b.mp3" },
        { title: "Imagem", src: "capa.png" }
      ];
    """;
    final faixas = lerFaixasDaPagina(js, base);
    expect(faixas, hasLength(2));
    expect(faixas[0].endereco.toString(), 'https://cdn.exemplo.com/a.mp3');
    expect(faixas[0].titulo, 'Faixa A');
    expect(
      faixas[1].endereco.toString(),
      'https://red-sound-c3cf.niltonsilva23.workers.dev/b.mp3',
    );
    expect(faixas[1].titulo, 'b.mp3'); // sem título, usa o nome do arquivo
  });

  test('página sem lista de faixas', () {
    expect(
      lerFaixasDaPagina('<html><body>Em breve</body></html>', base),
      isEmpty,
    );
  });
}
