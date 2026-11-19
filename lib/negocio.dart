// NEGÓCIO: autocadastro do lojista e a revisão pela equipe ZapBairro.
//
// O lojista preenche "Cadastrar meu negócio" e o pedido vai para a coleção
// 'cadastros_negocios' com status 'pendente'. Nada aparece no app até a
// equipe revisar na área restrita: lá ela completa categoria, especialidade,
// território e localização e aprova. Só então nasce o documento em
// 'comercios', no mesmo formato do lojistas.json, e o negócio aparece.
//
// Na coleção 'comercios' (que qualquer um lê) vão só os dados do negócio.
// O nome do responsável e o celular de notificações ficam só no cadastro.
//
// Dart puro (sem Flutter) para os testes e para o importar.dart.
import 'horario.dart';

const String kColecaoCadastros = 'cadastros_negocios';

/// Marca do comércio que entrou pelo app (e não pela planilha). O
/// importar.dart não apaga esses comércios.
const String kOrigemAutocadastro = 'autocadastro';

/// Marca do comércio criado na área administrativa do site
/// (zapbairro.com.br/admin). Também sobrevive à importação.
const String kOrigemPainel = 'painel';

/// Origens que só existem no Firestore (não vieram da planilha).
const Set<String> kOrigensForaDaPlanilha = {kOrigemAutocadastro, kOrigemPainel};

/// As 12 categorias de sempre, na ordem da tela inicial. Desde a 1.4 a tela
/// lê a lista do painel (lib/categorias.dart); esta fica como reserva.
const List<String> kCategorias = [
  'Alimentação',
  'Serviços',
  'Beleza & Estética',
  'Comércio',
  'Saúde & Bem-estar',
  'Educação',
  'Pet Shop',
  'Automotivo',
  'Moda & Acessórios',
  'Construção',
  'Lazer & Eventos',
  'Imobiliárias',
];

/// "Faz entrega / visita / orçamento grátis": o lojista marca o que vale.
const List<String> kOpcoesAtendimento = [
  'Entrega grátis',
  'Entrega com taxa',
  'Visita / atendimento a domicílio',
  'Orçamento grátis',
  'Atendimento só no local',
];

enum StatusCadastro { pendente, aprovado, recusado }

StatusCadastro statusDoTexto(Object? valor) => StatusCadastro.values.firstWhere(
  (s) => s.name == valor,
  orElse: () => StatusCadastro.pendente,
);

String _digitos(String texto) => texto.replaceAll(RegExp(r'[^0-9]'), '');
String _texto(Object? valor) => (valor ?? '').toString().trim();

// =====================================================================
// E-mail e site
// =====================================================================
final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

/// E-mail em minúsculas, '' quando vazio, null quando inválido.
String? emailValido(String texto) {
  final e = texto.trim().toLowerCase();
  if (e.isEmpty) return '';
  return _email.hasMatch(e) ? e : null;
}

/// Site como link que abre: "loja.com.br" -> "https://loja.com.br" e
/// "@minhaloja" -> Instagram. '' quando vazio, null quando não parece site.
String? siteValido(String texto) {
  var s = texto.trim();
  if (s.isEmpty) return '';
  if (s.contains(' ')) return null;
  if (s.startsWith('@')) {
    final perfil = s.substring(1);
    if (!RegExp(r'^[A-Za-z0-9._]{1,30}$').hasMatch(perfil)) return null;
    return 'https://instagram.com/$perfil';
  }
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(s)) {
    s = 'https://$s';
  }
  final uri = Uri.tryParse(s);
  if (uri == null || !uri.host.contains('.') || uri.host.endsWith('.')) {
    return null;
  }
  return s;
}

// =====================================================================
// Horário: do editor da tela para as colunas seg..dom
// =====================================================================

/// Texto da coluna de um dia, no formato que o horario.dart lê:
/// "08:00-12:00 e 14:00-18:00", "24h" ou "" (fechado).
String textoColunaDia(List<Intervalo> turnos) {
  if (turnos.isEmpty) return '';
  if (turnos.length == 1 && turnos.first.diaInteiro) return '24h';
  return turnos.map((t) => t.toString()).join(' e ');
}

const List<String> _diasCurtos = [
  'Seg',
  'Ter',
  'Qua',
  'Qui',
  'Sex',
  'Sáb',
  'Dom',
];

/// Resumo de uma linha para a coluna 'horario' (texto livre da versão 1.0):
/// "Seg a Sex: 08:00 às 18:00 | Sáb: 08:00 às 12:00".
String resumoHorario(List<List<Intervalo>> dias) {
  String turnos(List<Intervalo> t) {
    if (t.length == 1 && t.first.diaInteiro) return '24 horas';
    return t
        .map((i) => '${formatarHora(i.inicio)} às ${formatarHora(i.fim)}')
        .join(' e ');
  }

  bool iguais(List<Intervalo> a, List<Intervalo> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  final partes = <String>[];
  var i = 0;
  while (i < 7) {
    if (dias[i].isEmpty) {
      i++;
      continue;
    }
    var fim = i;
    while (fim + 1 < 7 && iguais(dias[fim + 1], dias[i])) {
      fim++;
    }
    final quando = fim == i
        ? _diasCurtos[i]
        : fim == i + 1
        ? '${_diasCurtos[i]} e ${_diasCurtos[fim]}'
        : '${_diasCurtos[i]} a ${_diasCurtos[fim]}';
    partes.add('$quando: ${turnos(dias[i])}');
    i = fim + 1;
  }
  return partes.join(' | ');
}

/// Problema nos turnos de um dia (null = ok). Dois turnos: o segundo começa
/// depois que o primeiro acaba, e só o último pode passar da meia-noite.
String? erroDosTurnos(List<Intervalo> turnos) {
  for (final t in turnos) {
    if (t.inicio == t.fim) return 'Abre e fecha na mesma hora';
  }
  if (turnos.length == 2) {
    final a = turnos[0];
    final b = turnos[1];
    if (a.viraODia) return 'O 1º turno passa da meia-noite';
    if (b.inicio < a.fim) return 'O 2º turno começa antes do 1º acabar';
  }
  return null;
}

/// Horário lido de um cadastro ou comércio (para o editor da revisão).
List<List<Intervalo>> diasDoMapa(Map<String, dynamic> dados) => [
  for (final chave in kChavesDias) lerDia(dados[chave]) ?? const <Intervalo>[],
];

// =====================================================================
// Entrega / visita / orçamento
// =====================================================================

/// "Entrega grátis · Orçamento grátis (pedido mínimo R$ 20)".
String textoAtendimento(Iterable<String> opcoes, String detalhe) {
  final base = kOpcoesAtendimento.where(opcoes.contains).join(' · ');
  final d = detalhe.trim();
  if (base.isEmpty) return d;
  return d.isEmpty ? base : '$base ($d)';
}

// =====================================================================
// O cadastro
// =====================================================================
class CadastroNegocio {
  final String nome;
  final String cep;
  final String endereco;
  final String bairro;
  final String cidade;
  final String uf;
  final String descricao;

  /// Colunas seg..dom (formato do horario.dart) e o resumo em texto.
  final List<String> dias;
  final bool horaMarcada;

  final List<String> atendimento;
  final String atendimentoDetalhe;

  /// Quem cadastrou e o celular para os avisos do ZapBairro (não publicados).
  final String responsavel;
  final String celular;

  /// WhatsApp que os clientes usam para falar com o negócio (publicado).
  final String whatsapp;

  final String email;
  final String site;

  const CadastroNegocio({
    required this.nome,
    required this.cep,
    required this.endereco,
    this.bairro = '',
    this.cidade = '',
    this.uf = '',
    required this.descricao,
    required this.dias,
    this.horaMarcada = false,
    required this.atendimento,
    this.atendimentoDetalhe = '',
    required this.responsavel,
    required this.celular,
    required this.whatsapp,
    this.email = '',
    this.site = '',
  });

  String get horarioTexto {
    if (horaMarcada) return 'Com hora marcada';
    final turnos = [for (final d in dias) lerDia(d) ?? const <Intervalo>[]];
    return resumoHorario(turnos);
  }

  String get entrega => textoAtendimento(atendimento, atendimentoDetalhe);

  /// "Rua X, 123 - Coqueiro - CEP 66823-110" (o bairro só se o lojista não
  /// escreveu).
  String get enderecoCompleto {
    final partes = <String>[endereco.trim()];
    final b = bairro.trim();
    if (b.isNotEmpty && !endereco.toLowerCase().contains(b.toLowerCase())) {
      partes.add(b);
    }
    final c = _digitos(cep);
    if (c.length == 8) partes.add('CEP ${c.substring(0, 5)}-${c.substring(5)}');
    return partes.where((p) => p.isNotEmpty).join(' - ');
  }

  /// O que vai para 'cadastros_negocios' (sem os campos de controle, que a
  /// tela acrescenta: status, criadoEm, plataforma).
  Map<String, dynamic> paraMapa() => {
    'nome': nome.trim(),
    'cep': _digitos(cep),
    'endereco': endereco.trim(),
    'bairro': bairro,
    'cidade': cidade,
    'uf': uf,
    'descricao': descricao.trim(),
    for (var i = 0; i < 7; i++) kChavesDias[i]: horaMarcada ? '' : dias[i],
    'horario': horarioTexto,
    'hora_marcada': horaMarcada,
    'atendimento': atendimento,
    'atendimento_detalhe': atendimentoDetalhe.trim(),
    'entrega': entrega,
    'responsavel': responsavel.trim(),
    'celular': celular,
    'whatsapp': whatsapp,
    'email': email,
    'site': site,
  };

  static CadastroNegocio doMapa(Map<String, dynamic> m) => CadastroNegocio(
    nome: _texto(m['nome']),
    cep: _texto(m['cep']),
    endereco: _texto(m['endereco']),
    bairro: _texto(m['bairro']),
    cidade: _texto(m['cidade']),
    uf: _texto(m['uf']),
    descricao: _texto(m['descricao']),
    dias: [for (final c in kChavesDias) _texto(m[c])],
    horaMarcada: m['hora_marcada'] == true,
    atendimento: [
      for (final o in (m['atendimento'] is List ? m['atendimento'] : []))
        o.toString(),
    ],
    atendimentoDetalhe: _texto(m['atendimento_detalhe']),
    responsavel: _texto(m['responsavel']),
    celular: _texto(m['celular']),
    whatsapp: _texto(m['whatsapp']),
    email: _texto(m['email']),
    site: _texto(m['site']),
  );
}

/// Celular de 11 dígitos -> número com DDI, como a planilha guarda
/// ("91985554004" -> "5591985554004").
String comDdi(String celular) {
  final d = _digitos(celular);
  if (d.isEmpty) return '';
  return d.startsWith('55') && d.length >= 12 ? d : '55$d';
}

/// Documento de 'comercios' a partir do cadastro revisado. [dados] é o
/// cadastro como a equipe deixou na revisão (pode ter corrigido nome,
/// endereço, horário...).
Map<String, dynamic> comercioDoCadastro(
  Map<String, dynamic> dados, {
  required String cadastroId,
  required String categoria,
  required String subcategoria,
  required String territorio,
  String localizacao = '',
}) {
  final whatsapp = comDdi(_texto(dados['whatsapp']));
  final telefone2 = dados.containsKey('telefone2')
      ? comDdi(_texto(dados['telefone2']))
      : whatsapp;
  return {
    'categoria': categoria.trim(),
    'subcategoria': subcategoria.trim(),
    'nome': _texto(dados['nome']),
    'descricao': _texto(dados['descricao']),
    'endereco': _texto(dados['endereco_publicado']).isNotEmpty
        ? _texto(dados['endereco_publicado'])
        : CadastroNegocio.doMapa(dados).enderecoCompleto,
    'cep': _digitos(_texto(dados['cep'])),
    'localizacao': localizacao.trim(),
    'horario': _texto(dados['horario']),
    for (final c in kChavesDias) c: _texto(dados[c]),
    'entrega': _texto(dados['entrega']),
    'telefone': whatsapp,
    'telefone2': telefone2,
    'email': _texto(dados['email']),
    'site': _texto(dados['site']),
    'territorio': territorio.trim(),
    'visitas': 0,
    'origem': kOrigemAutocadastro,
    'cadastroId': cadastroId,
  };
}

// =====================================================================
// importar.dart: os comércios do autocadastro sobrevivem à importação
// =====================================================================

String _nomeNormalizado(Object? nome) =>
    _texto(nome).toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Ids dos comércios do autocadastro (ou criados no painel do site) que a
/// importação deve manter: os que ainda não estão na planilha (pelo nome).
/// Quando a equipe passa o negócio para a planilha, a linha dela vale e o
/// documento do Firestore sai.
Set<String> autocadastrosAManter(
  Map<String, Map<String, dynamic>> antigosPorId,
  List<Map<String, dynamic>> novos,
) {
  final nomesNaPlanilha = novos.map((l) => _nomeNormalizado(l['nome'])).toSet();
  return {
    for (final e in antigosPorId.entries)
      if (kOrigensForaDaPlanilha.contains(e.value['origem']) &&
          !nomesNaPlanilha.contains(_nomeNormalizado(e.value['nome'])))
        e.key,
  };
}
