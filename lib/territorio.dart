// TERRITORIOS: cada base do ZapBairro, com um parceiro por localidade
// (ex.: Maguari/Tenoné é uma base, Icoaraci será outra). Um território é um
// local (um ou mais bairros) ou uma cidade inteira.
//
// O app abre com a base completa. O morador escolhe um território no botão
// "Território" quando quiser ver só o bairro dele, e volta para "Todos"
// quando não achar o que procura ali.
//
// Funciona com ou sem GPS: o filtro usa o campo 'territorio' de cada loja, e
// a sugestão do território do morador vem do CEP do cadastro (prefixo do CEP
// ou bairro/cidade dos Correios) e, só se o GPS estiver ligado, da distância
// até o centro do território.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'coordenadas.dart';
import 'main.dart' show normalizarTexto;

/// Raio padrão do território para a sugestão pelo GPS.
const double kRaioPadraoTerritorioKm = 3;

class Territorio {
  final String id;
  final String nome;

  /// true = o território é a cidade inteira (tipo "cidade" no JSON).
  final bool cidadeInteira;
  final String cidade;
  final String uf;

  /// Bairros dos Correios que pertencem ao território, já normalizados.
  final List<String> bairros;

  /// Começos de CEP do território, só dígitos (ex.: "66823").
  final List<String> ceps;

  final Coordenada? centro;
  final double raioMetros;
  final String parceiro;
  final int ordem;

  const Territorio({
    required this.id,
    required this.nome,
    this.cidadeInteira = false,
    this.cidade = '',
    this.uf = '',
    this.bairros = const [],
    this.ceps = const [],
    this.centro,
    this.raioMetros = kRaioPadraoTerritorioKm * 1000,
    this.parceiro = '',
    this.ordem = 9999,
  });

  factory Territorio.doMapa(Map<String, dynamic> dados) {
    final raioKm =
        double.tryParse(
          (dados['raio_km'] ?? '').toString().replaceAll(',', '.'),
        ) ??
        kRaioPadraoTerritorioKm;
    final tipo = normalizarTexto((dados['tipo'] ?? '').toString().trim());
    return Territorio(
      id: (dados['id'] ?? '').toString().trim(),
      nome: (dados['nome'] ?? '').toString().trim(),
      cidadeInteira: tipo == 'cidade',
      cidade: (dados['cidade'] ?? '').toString().trim(),
      uf: (dados['uf'] ?? '').toString().trim().toUpperCase(),
      bairros: _listaDeTexto(dados['bairros']).map(normalizarTexto).toList(),
      ceps: _listaDeTexto(dados['ceps'])
          .map((c) => c.replaceAll(RegExp(r'[^0-9]'), ''))
          .where((c) => c.isNotEmpty)
          .toList(),
      centro: lerCoordenada(dados['localizacao']),
      raioMetros: raioKm * 1000,
      parceiro: (dados['parceiro'] ?? '').toString().trim(),
      ordem: (dados['ordem'] as num?)?.toInt() ?? 9999,
    );
  }

  bool get valido => id.isNotEmpty && nome.isNotEmpty;

  bool mesmaCidade(String outraCidade, [String outraUf = '']) {
    if (cidade.isEmpty) return false;
    if (normalizarTexto(cidade) != normalizarTexto(outraCidade.trim())) {
      return false;
    }
    return uf.isEmpty || outraUf.isEmpty || uf == outraUf.trim().toUpperCase();
  }

  bool atendeCep(String cepDigitos) =>
      cepDigitos.isNotEmpty && ceps.any(cepDigitos.startsWith);

  bool atendeBairro(String bairro, String outraCidade, [String outraUf = '']) {
    if (!mesmaCidade(outraCidade, outraUf)) return false;
    final b = normalizarTexto(bairro.trim());
    // Os Correios às vezes escrevem o distrito junto: "Parque Guajará
    // (Icoaraci)". Vale o nome inteiro ou só a parte antes do parêntese.
    final semDistrito = b.split('(').first.trim();
    return bairros.contains(b) || bairros.contains(semDistrito);
  }

  bool contem(Coordenada posicao) {
    final c = centro;
    return c != null && distanciaMetros(posicao, c) <= raioMetros;
  }
}

/// "Coqueiro, Tenoné" ou ["Coqueiro", "Tenoné"] viram uma lista.
List<String> _listaDeTexto(Object? valor) {
  final partes = valor is List
      ? valor.map((v) => v.toString())
      : (valor ?? '').toString().split(RegExp(r'[,;\n]'));
  return partes.map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
}

/// Territórios de uma loja: o campo 'territorio' aceita um id ou vários
/// separados por vírgula (a loja que atende mais de uma base).
Set<String> territoriosDaLoja(Object? campo) => _listaDeTexto(campo).toSet();

/// O que o morador escolheu no botão Território.
class FiltroTerritorio {
  final String rotulo;

  /// Territórios que entram na lista. Loja sem território nenhum só aparece
  /// em "Todos".
  final Set<String> ids;

  const FiltroTerritorio(this.rotulo, this.ids);

  /// Um território local inclui também os territórios "cidade inteira" da
  /// mesma cidade: a loja que atende a cidade toda aparece em todo bairro.
  factory FiltroTerritorio.doTerritorio(Territorio t, List<Territorio> todos) {
    if (t.cidadeInteira) {
      return FiltroTerritorio.daCidade(t.cidade, t.uf, todos, rotulo: t.nome);
    }
    return FiltroTerritorio(t.nome, {
      t.id,
      for (final outro in todos)
        if (outro.cidadeInteira && outro.mesmaCidade(t.cidade, t.uf)) outro.id,
    });
  }

  /// Todos os territórios de uma cidade.
  factory FiltroTerritorio.daCidade(
    String cidade,
    String uf,
    List<Territorio> todos, {
    String? rotulo,
  }) {
    return FiltroTerritorio(rotulo ?? '$cidade (cidade inteira)', {
      for (final t in todos)
        if (t.mesmaCidade(cidade, uf)) t.id,
    });
  }

  bool incluiLoja(Object? campoTerritorio) =>
      territoriosDaLoja(campoTerritorio).any(ids.contains);

  @override
  bool operator ==(Object other) =>
      other is FiltroTerritorio &&
      other.rotulo == rotulo &&
      setEquals(other.ids, ids);

  @override
  int get hashCode => Object.hash(rotulo, Object.hashAllUnordered(ids));
}

/// De onde veio a sugestão do território do morador.
enum OrigemSugestao { cep, gps }

class SugestaoTerritorio {
  final Territorio territorio;
  final OrigemSugestao origem;
  const SugestaoTerritorio(this.territorio, this.origem);
}

/// Território provável do morador. Ordem: CEP (começo do CEP, depois bairro
/// dos Correios), GPS dentro do raio, e por último a cidade do CEP.
SugestaoTerritorio? sugerirTerritorio(
  List<Territorio> territorios, {
  String cep = '',
  String bairro = '',
  String cidade = '',
  String uf = '',
  Coordenada? posicao,
}) {
  final cepDigitos = cep.replaceAll(RegExp(r'[^0-9]'), '');
  final locais = territorios.where((t) => !t.cidadeInteira).toList();

  for (final t in locais) {
    if (t.atendeCep(cepDigitos)) {
      return SugestaoTerritorio(t, OrigemSugestao.cep);
    }
  }
  if (bairro.isNotEmpty) {
    for (final t in locais) {
      if (t.atendeBairro(bairro, cidade, uf)) {
        return SugestaoTerritorio(t, OrigemSugestao.cep);
      }
    }
  }
  if (posicao != null) {
    Territorio? maisPerto;
    double? menor;
    for (final t in locais.where((t) => t.contem(posicao))) {
      final d = distanciaMetros(posicao, t.centro!);
      if (menor == null || d < menor) {
        menor = d;
        maisPerto = t;
      }
    }
    if (maisPerto != null) {
      return SugestaoTerritorio(maisPerto, OrigemSugestao.gps);
    }
  }
  if (cidade.isNotEmpty) {
    for (final t in territorios.where((t) => t.cidadeInteira)) {
      if (t.mesmaCidade(cidade, uf)) {
        return SugestaoTerritorio(t, OrigemSugestao.cep);
      }
    }
  }
  return null;
}

/// Territórios agrupados por cidade, na ordem do JSON, para a lista de
/// escolha do morador.
List<MapEntry<String, List<Territorio>>> agruparPorCidade(
  List<Territorio> territorios,
) {
  final grupos = <String, List<Territorio>>{};
  for (final t in territorios) {
    final chave = t.cidade.isEmpty
        ? ''
        : '${normalizarTexto(t.cidade)}|${t.uf}';
    grupos.putIfAbsent(chave, () => []).add(t);
  }
  return grupos.entries.toList();
}

// =====================================================================
// Estado do app: a lista de territórios (do Firestore) e a escolha do
// morador. A escolha vale enquanto o app está aberto; toda vez que ele abre,
// começa em "Todos" (a base completa), como o ZapBairro pediu.
// =====================================================================
class TerritorioService {
  static final ValueNotifier<List<Territorio>> territorios = ValueNotifier(
    const [],
  );

  /// null = todos os territórios.
  static final ValueNotifier<FiltroTerritorio?> filtro = ValueNotifier(null);

  static bool _iniciado = false;

  /// Começa a ouvir a coleção 'territorios'. Chamado uma vez no main().
  static void iniciar() {
    if (_iniciado) return;
    _iniciado = true;
    FirebaseFirestore.instance.collection('territorios').snapshots().listen(
      (snapshot) {
        final lista =
            snapshot.docs
                .map((d) => Territorio.doMapa(d.data()))
                .where((t) => t.valido)
                .toList()
              ..sort((a, b) {
                if (a.ordem != b.ordem) return a.ordem.compareTo(b.ordem);
                return normalizarTexto(
                  a.nome,
                ).compareTo(normalizarTexto(b.nome));
              });
        territorios.value = lista;
      },
      onError: (Object e) =>
          debugPrint('Não foi possível ler os territórios: $e'),
    );
  }

  static void escolher(FiltroTerritorio? novo) => filtro.value = novo;

  /// A loja entra na lista atual? Sem filtro, toda loja entra.
  static bool lojaVisivel(Map<String, dynamic> dados) {
    final f = filtro.value;
    return f == null || f.incluiLoja(dados['territorio']);
  }

  /// Avisos e telefones de emergência: os sem território valem para todos.
  static bool itemVisivel(Map<String, dynamic> dados) {
    final f = filtro.value;
    if (f == null) return true;
    final dele = territoriosDaLoja(dados['territorio']);
    return dele.isEmpty || dele.any(f.ids.contains);
  }
}
