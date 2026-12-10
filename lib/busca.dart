// Busca de comércios por nome parecido: sem acento, por radical (marceneiro /
// marcenaria), por sinônimo de profissão (advogado / advocacia) e tolerando
// erro de digitação (adivogado). Roda toda no aparelho, sobre a base de lojas
// que o app já baixou: buscar não gasta nenhuma leitura no servidor.
//
// O site faz a mesma conta em web/client/src/lib/buscaParecida.ts.
import 'sinonimos_busca.dart';

const Map<String, String> _acentos = {
  'á': 'a', 'à': 'a', 'ã': 'a', 'â': 'a', 'ä': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', //
  'ó': 'o', 'ò': 'o', 'õ': 'o', 'ô': 'o', 'ö': 'o', //
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', //
  'ç': 'c', 'ñ': 'n', //
};

/// Deixa o texto em minúsculas e sem acentos, para "Açaí" casar com "acai".
String normalizarTexto(String texto) {
  final buffer = StringBuffer();
  for (final letra in texto.toLowerCase().split('')) {
    buffer.write(_acentos[letra] ?? letra);
  }
  return buffer.toString();
}

// Palavras que não ajudam a achar loja, comuns em quem fala com o microfone
// ("quero um advogado perto de mim").
const Set<String> _ignoradas = {
  'a', 'o', 'as', 'os', 'um', 'uma', 'de', 'da', 'do', 'das', 'dos', 'e', //
  'em', 'no', 'na', 'nos', 'nas', 'para', 'pra', 'por', 'com', 'que', //
  'eu', 'me', 'mim', 'perto', 'onde', 'tem', 'quero', 'preciso', //
  'procuro', 'procurar', 'buscar', 'encontrar', 'algum', 'alguma', //
};

/// Quebra o que o morador digitou em palavras normalizadas.
List<String> palavrasDaBusca(String termo) {
  final todas = normalizarTexto(
    termo,
  ).split(RegExp(r'[^a-z0-9]+')).where((p) => p.isNotEmpty).toList();
  final uteis = todas.where((p) => !_ignoradas.contains(p)).toList();
  return uteis.isEmpty ? todas : uteis;
}

/// Notas de [relevanciaBusca].
const int kBuscaNome = 7;
const int kBuscaTipo = 6;
const int kBuscaParecidoNome = 5;
const int kBuscaTexto = 4;
const int kBuscaParecidoTipo = 3;
const int kBuscaParecidoTexto = 2;
const int kBuscaPalpite = 1;

/// Relevância do comércio para a busca: 0 = não casa, 7 = casa pelo nome.
/// 7, 6 e 4: o texto digitado está no nome, no ramo ou no resto do cadastro;
/// 5, 3 e 2: parecido (radical ou sinônimo) no nome, no ramo ou na descrição.
/// O parecido no nome vale mais que a palavra solta numa descrição ou
/// endereço ("Rua dos Advogados"). 1 é palpite de erro de digitação, que só vale se não houver
/// nada melhor (ver [semPalpites]). Toda palavra digitada precisa casar.
int relevanciaBusca(Map<String, dynamic> dados, List<String> palavras) {
  if (palavras.isEmpty) return 1;
  final loja = _indices[dados] ??= _IndiceLoja(dados);

  bool tem(String texto) => palavras.every((p) => _contem(texto, p));
  if (tem(loja.nome)) return kBuscaNome;
  if (tem(loja.tipo)) return kBuscaTipo;

  var nota = kBuscaParecidoNome;
  for (final parte in _consulta(palavras)) {
    final n = parte.nota(loja);
    if (n == 0) return 0;
    if (n < nota) nota = n;
  }
  if (nota < kBuscaTexto && tem(loja.tudo)) return kBuscaTexto;
  return nota;
}

/// Tira da lista os palpites de erro de digitação quando há resultado certo.
List<T> semPalpites<T>(List<T> itens, int Function(T) relevancia) {
  if (!itens.any((i) => relevancia(i) > kBuscaPalpite)) return itens;
  return itens.where((i) => relevancia(i) > kBuscaPalpite).toList();
}

// Palavra curta só vale no começo de outra: "pet" acha "pet shop", mas "gas"
// não acha "vagas".
bool _contem(String texto, String palavra) => palavra.length <= 3
    ? ' $texto'.contains(' $palavra')
    : texto.contains(palavra);

final Expando<_IndiceLoja> _indices = Expando();

class _IndiceLoja {
  _IndiceLoja(Map<String, dynamic> dados) {
    String campo(String chave) => normalizarTexto(
      (dados[chave] ?? '').toString(),
    ).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

    nome = campo('nome');
    final subcategoria = campo('subcategoria');
    tipo = '${campo('categoria')} $subcategoria';
    descricao = campo('descricao');
    tudo = '$nome $tipo $descricao ${campo('endereco')}';
    nomeSolto = ' $nome ';
    nomeTipo = ' $nome $subcategoria ';
    palavras = _compridas(nomeTipo);
    radicais = palavras.map(radical).toSet();
    radicaisNome = _compridas(nome).map(radical).toSet();
    radicaisDescricao = descricao
        .split(' ')
        .map(radical)
        .where((r) => r.length >= 5)
        .toSet();
  }

  late final String nome, tipo, descricao, tudo, nomeSolto, nomeTipo;
  late final Set<String> palavras, radicais, radicaisNome, radicaisDescricao;

  static Set<String> _compridas(String s) =>
      s.split(' ').where((p) => p.length >= 4).toSet();

  bool alvoNoTipo(String alvo) => _temAlvo(nomeTipo, alvo);
  bool alvoNaDescricao(String alvo) => _temAlvo(' $descricao ', alvo);
}

bool _temAlvo(String texto, String alvo) => alvo.endsWith('*')
    ? texto.contains(' ${alvo.substring(0, alvo.length - 1)}')
    : texto.contains(' $alvo ');

/// Um pedaço da busca: a palavra digitada e o que mais vale no lugar dela.
class _Parte {
  _Parte(this.palavra, this.alvos, this.palpites);

  final String palavra;
  final Set<String> alvos;
  final Set<String> palpites;

  late final String _radical = radical(palavra);

  int nota(_IndiceLoja loja) {
    if (_contem(loja.nome, palavra) ||
        (_radical.length >= 4 && loja.radicaisNome.contains(_radical)) ||
        alvos.any((a) => _temAlvo(loja.nomeSolto, a))) {
      return kBuscaParecidoNome;
    }
    if (_contem(loja.tudo, palavra)) return kBuscaParecidoTipo;
    if (_radical.length >= 4 && loja.radicais.contains(_radical)) {
      return kBuscaParecidoTipo;
    }
    if (alvos.any(loja.alvoNoTipo)) return kBuscaParecidoTipo;
    if (_radical.length >= 5 && loja.radicaisDescricao.contains(_radical)) {
      return kBuscaParecidoTexto;
    }
    if (alvos.any(loja.alvoNaDescricao)) return kBuscaParecidoTexto;
    if (alvos.isEmpty &&
        (palpites.any(loja.alvoNoTipo) ||
            loja.palavras.any((p) => erroDeDigitacao(palavra, p)))) {
      return kBuscaPalpite;
    }
    return 0;
  }
}

class _Grupo {
  _Grupo(String linha) {
    final lados = linha.split('=>');
    List<String> termos(String s) =>
        s.trim().split(RegExp(r'\s+')).map((t) => t.replaceAll('_', ' ')).toList();
    gatilhos = termos(lados[0]);
    alvos = termos(lados[1]).toSet();
  }

  late final List<String> gatilhos;
  late final Set<String> alvos;
}

final List<_Grupo> _grupos = kSinonimosBusca
    .split('\n')
    .where((l) => l.contains('=>'))
    .map(_Grupo.new)
    .toList();

String _chaveDaConsulta = '';
List<_Parte> _ultimaConsulta = const [];

// A mesma busca roda contra todas as lojas: monta uma vez só.
List<_Parte> _consulta(List<String> palavras) {
  final chave = palavras.join(' ');
  if (chave != _chaveDaConsulta) {
    _ultimaConsulta = _montarConsulta(palavras);
    _chaveDaConsulta = chave;
  }
  return _ultimaConsulta;
}

List<_Parte> _montarConsulta(List<String> palavras) {
  final partes = <_Parte>[];
  var i = 0;
  while (i < palavras.length) {
    // Expressão de duas palavras ("ar condicionado") antes da palavra solta.
    if (i + 1 < palavras.length) {
      final par = '${palavras[i]} ${palavras[i + 1]}';
      final alvos = _alvosDe(par);
      if (alvos.isNotEmpty) {
        partes.add(_Parte(par, alvos, const {}));
        i += 2;
        continue;
      }
    }
    final palavra = palavras[i];
    final alvos = _alvosDe(palavra);
    partes.add(
      _Parte(palavra, alvos, alvos.isEmpty ? _palpitesDe(palavra) : const {}),
    );
    i++;
  }
  return partes;
}

Set<String> _alvosDe(String termo) => {
  for (final g in _grupos)
    if (g.gatilhos.any(
      (t) => t.endsWith('*')
          ? termo.startsWith(t.substring(0, t.length - 1))
          : termo == t || _singular(termo) == t,
    ))
      ...g.alvos,
};

Set<String> _palpitesDe(String palavra) => {
  for (final g in _grupos)
    if (g.gatilhos.any((t) => !t.endsWith('*') && erroDeDigitacao(palavra, t)))
      ...g.alvos,
};

String _singular(String p) {
  if (p.length < 4 || !p.endsWith('s')) return p;
  if (p.endsWith('oes') || p.endsWith('aes')) {
    return '${p.substring(0, p.length - 3)}ao';
  }
  if (p.endsWith('ais')) return '${p.substring(0, p.length - 2)}l';
  if (p.endsWith('eis')) return '${p.substring(0, p.length - 2)}l';
  if (p.endsWith('ns')) return '${p.substring(0, p.length - 2)}m';
  if (p.endsWith('res') || p.endsWith('zes')) return p.substring(0, p.length - 2);
  return p.substring(0, p.length - 1);
}

// Do mais comprido para o mais curto.
const List<String> _sufixos = [
  'amento', 'imento', 'adeira', 'adeiro', 'acao', 'icao', 'adora', 'ador', //
  'eiro', 'eira', 'aria', 'eria', 'ista', 'agem', 'inho', 'inha', 'ado', //
  'ada', 'ico', 'ica', 'ia', 'ar', 'er', 'ir', 'or', 'ao', 'a', 'o', 'e', //
];

/// Radical aproximado: "marceneiro" e "marcenaria" viram "marcen". Nunca
/// corta para menos de 4 letras, para palavras curtas não se confundirem.
String radical(String palavra) {
  final p = _singular(palavra);
  for (final s in _sufixos) {
    if (p.endsWith(s) && p.length - s.length >= 4) {
      return p.substring(0, p.length - s.length);
    }
  }
  return p;
}

/// Como a palavra soa, para "farmasia", "hotica" e "xaveiro" valerem.
String _som(String p) => p
    .replaceAll('ph', 'f')
    .replaceAll('ch', 'x')
    .replaceAll('sh', 'x')
    .replaceAll('qu', 'k')
    .replaceAllMapped(RegExp('c(?=[ei])'), (_) => 's')
    .replaceAll('c', 'k')
    .replaceAllMapped(RegExp('g(?=[ei])'), (_) => 'j')
    .replaceAll('h', '')
    .replaceAll('z', 's')
    .replaceAll('y', 'i')
    .replaceAll('w', 'v')
    .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);

/// Diferem por um deslize: mesmo som, ou 1 letra (2 nas palavras compridas).
bool erroDeDigitacao(String digitada, String certa) {
  if (digitada.length < 4 || certa.length < 4) return false;
  final a = _som(digitada), b = _som(certa);
  if (a.isEmpty || b.isEmpty || a[0] != b[0]) return false;
  if (a == b) return true;
  final menor = a.length < b.length ? a.length : b.length;
  final limite = menor < 5 ? 0 : (menor < 9 ? 1 : 2);
  if ((a.length - b.length).abs() > limite) return false;
  return _distancia(a, b) <= limite;
}

// Distância de edição, contando letras vizinhas trocadas como um erro só.
int _distancia(String a, String b) {
  var antes2 = <int>[];
  var antes = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final atual = List<int>.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      final custo = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = antes[j - 1] + custo;
      if (antes[j] + 1 < v) v = antes[j] + 1;
      if (atual[j - 1] + 1 < v) v = atual[j - 1] + 1;
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        if (antes2[j - 2] + 1 < v) v = antes2[j - 2] + 1;
      }
      atual[j] = v;
    }
    antes2 = antes;
    antes = atual;
  }
  return antes[b.length];
}
