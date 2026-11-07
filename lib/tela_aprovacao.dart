// Área restrita: revisão dos negócios cadastrados pelos lojistas.
//
// Pendentes -> a equipe confere, completa categoria, especialidade,
// território e localização e aprova (nasce o comércio em 'comercios' e ele
// aparece no app) ou recusa (com o motivo). Depois de cada decisão o app
// oferece avisar o lojista no WhatsApp de notificações dele.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'coordenadas.dart';
import 'horario.dart';
import 'morador.dart';
import 'negocio.dart';
import 'servicos.dart';
import 'tela_cadastro_negocio.dart' show EditorHorario;
import 'territorio.dart';

CollectionReference<Map<String, dynamic>> get _cadastros =>
    FirebaseFirestore.instance.collection(kColecaoCadastros);

Stream<QuerySnapshot<Map<String, dynamic>>> _porStatus(StatusCadastro s) =>
    _cadastros.where('status', isEqualTo: s.name).snapshots();

void _abrirCadastros(BuildContext context) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const TelaCadastrosNegocios()),
  );
}

/// Ícone da barra do painel, com o número de pendentes.
class BotaoCadastrosNegocios extends StatelessWidget {
  const BotaoCadastrosNegocios({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _porStatus(StatusCadastro.pendente),
      builder: (context, snapshot) {
        final pendentes = snapshot.data?.docs.length ?? 0;
        return IconButton(
          tooltip: 'Cadastros de negócios',
          onPressed: () => _abrirCadastros(context),
          icon: Badge(
            isLabelVisible: pendentes > 0,
            label: Text('$pendentes'),
            child: const Icon(Icons.storefront, color: Colors.white),
          ),
        );
      },
    );
  }
}

/// Faixa no topo do painel quando há negócio esperando revisão.
class FaixaCadastrosPendentes extends StatelessWidget {
  const FaixaCadastrosPendentes({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _porStatus(StatusCadastro.pendente),
      builder: (context, snapshot) {
        final pendentes = snapshot.data?.docs.length ?? 0;
        if (pendentes == 0) return const SizedBox.shrink();
        return Material(
          color: Colors.amber[100],
          child: InkWell(
            onTap: () => _abrirCadastros(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.storefront, color: Colors.amber[900]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      pendentes == 1
                          ? '1 negócio aguardando revisão'
                          : '$pendentes negócios aguardando revisão',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  Text(
                    'Revisar',
                    style: TextStyle(
                      color: Colors.amber[900],
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String _quando(Object? valor) {
  if (valor is! Timestamp) return 'agora há pouco';
  final d = valor.toDate();
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(d.day)}/${dois(d.month)}/${d.year} ${dois(d.hour)}:'
      '${dois(d.minute)}';
}

// =====================================================================
// LISTA: pendentes, aprovados e recusados
// =====================================================================
class TelaCadastrosNegocios extends StatelessWidget {
  const TelaCadastrosNegocios({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Cadastros de negócios',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.green[900],
          iconTheme: const IconThemeData(color: Colors.white),
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: 'Pendentes'),
              Tab(text: 'Aprovados'),
              Tab(text: 'Recusados'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final s in StatusCadastro.values) _ListaCadastros(status: s),
          ],
        ),
      ),
    );
  }
}

class _ListaCadastros extends StatelessWidget {
  final StatusCadastro status;
  const _ListaCadastros({required this.status});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _porStatus(status),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Não foi possível carregar.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        // Sem orderBy na consulta: where + orderBy em campos diferentes pede
        // índice composto no Firestore. A lista é pequena; ordena aqui.
        final docs = [...snapshot.data!.docs]
          ..sort((a, b) {
            final ta = a.data()['criadoEm'];
            final tb = b.data()['criadoEm'];
            if (ta is! Timestamp) return -1;
            if (tb is! Timestamp) return 1;
            return tb.compareTo(ta);
          });
        if (docs.isEmpty) {
          return Center(
            child: Text(
              status == StatusCadastro.pendente
                  ? 'Nenhum negócio esperando revisão.'
                  : 'Nada por aqui.',
              style: TextStyle(color: Colors.grey[600]),
            ),
          );
        }
        return ListView.separated(
          itemCount: docs.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final doc = docs[i];
            final d = doc.data();
            final c = CadastroNegocio.doMapa(d);
            return ListTile(
              isThreeLine: true,
              leading: CircleAvatar(
                backgroundColor: Colors.green[100],
                child: Icon(Icons.storefront, color: Colors.green[800]),
              ),
              title: Text(
                c.nome,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${c.responsavel} · ${formatarCelular(c.celular)}\n'
                '${c.enderecoCompleto}\n'
                'Enviado em ${_quando(d['criadoEm'])}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TelaRevisaoNegocio(id: doc.id, dados: d),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// =====================================================================
// REVISÃO DE UM CADASTRO
// =====================================================================
class TelaRevisaoNegocio extends StatefulWidget {
  final String id;
  final Map<String, dynamic> dados;

  const TelaRevisaoNegocio({super.key, required this.id, required this.dados});

  @override
  State<TelaRevisaoNegocio> createState() => _TelaRevisaoNegocioState();
}

class _TelaRevisaoNegocioState extends State<TelaRevisaoNegocio> {
  final _form = GlobalKey<FormState>();
  late final CadastroNegocio _c = CadastroNegocio.doMapa(widget.dados);
  late final StatusCadastro _status = statusDoTexto(widget.dados['status']);

  late final _nome = TextEditingController(text: _c.nome);
  late final _endereco = TextEditingController(
    text: (widget.dados['endereco_publicado'] ?? '').toString().isNotEmpty
        ? widget.dados['endereco_publicado'].toString()
        : _c.enderecoCompleto,
  );
  late final _descricao = TextEditingController(text: _c.descricao);
  late final _entrega = TextEditingController(text: _c.entrega);
  late final _whatsapp = TextEditingController(
    text: formatarCelular(_c.whatsapp),
  );
  late final _telefone2 = TextEditingController(
    text: formatarCelular(
      (widget.dados['telefone2'] ?? _c.whatsapp).toString(),
    ),
  );
  late final _email = TextEditingController(text: _c.email);
  late final _site = TextEditingController(text: _c.site);
  late final _subcategoria = TextEditingController(
    text: (widget.dados['subcategoria'] ?? '').toString(),
  );
  late final _localizacao = TextEditingController(
    text: (widget.dados['localizacao'] ?? '').toString(),
  );

  late List<List<Intervalo>> _dias = diasDoMapa(widget.dados);
  late bool _horaMarcada = _c.horaMarcada;
  late String? _categoria = kCategorias.contains(widget.dados['categoria'])
      ? widget.dados['categoria'] as String
      : null;
  String? _territorio;
  bool _salvando = false;
  Future<List<String>>? _especialidades;

  bool get _pendente => _status == StatusCadastro.pendente;

  @override
  void initState() {
    super.initState();
    final salvo = (widget.dados['territorio'] ?? '').toString();
    _territorio = salvo.isNotEmpty
        ? salvo
        : sugerirTerritorio(
            TerritorioService.territorios.value,
            cep: _c.cep,
            bairro: _c.bairro,
            cidade: _c.cidade,
            uf: _c.uf,
          )?.territorio.id;
    if (_categoria != null) _especialidades = _carregarEspecialidades();
  }

  @override
  void dispose() {
    for (final c in [
      _nome,
      _endereco,
      _descricao,
      _entrega,
      _whatsapp,
      _telefone2,
      _email,
      _site,
      _subcategoria,
      _localizacao,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Especialidades que já existem na categoria, para não nascer "Padaria"
  /// e "Padarias" lado a lado.
  Future<List<String>> _carregarEspecialidades() async {
    final snap = await FirebaseFirestore.instance
        .collection('comercios')
        .where('categoria', isEqualTo: _categoria)
        .get();
    final nomes =
        snap.docs
            .map((d) => (d.data()['subcategoria'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return nomes;
  }

  String get _horarioTexto =>
      _horaMarcada ? 'Com hora marcada' : resumoHorario(_dias);

  /// O cadastro como a equipe deixou na tela.
  Map<String, dynamic> _revisado() => {
    'nome': _nome.text.trim(),
    'endereco_publicado': _endereco.text.trim(),
    'descricao': _descricao.text.trim(),
    'entrega': _entrega.text.trim(),
    'whatsapp': celularComDdd(_whatsapp.text) ?? '',
    'telefone2': celularComDdd(_telefone2.text) ?? '',
    'email': emailValido(_email.text) ?? '',
    'site': siteValido(_site.text) ?? '',
    for (var i = 0; i < 7; i++)
      kChavesDias[i]: _horaMarcada ? '' : textoColunaDia(_dias[i]),
    'hora_marcada': _horaMarcada,
    'horario': _horarioTexto,
  };

  String? get _erroHorario {
    if (_horaMarcada) return null;
    for (var i = 0; i < 7; i++) {
      final erro = erroDosTurnos(_dias[i]);
      if (erro != null) return '${kNomesDias[i]}: $erro';
    }
    return null;
  }

  // ------------------------------------------------------------------
  // Ações
  // ------------------------------------------------------------------
  Future<void> _aprovar() async {
    final territorios = TerritorioService.territorios.value;
    if (!_form.currentState!.validate() || _erroHorario != null) {
      _avisar('Confira os campos marcados em vermelho.');
      return;
    }
    if (territorios.isNotEmpty && _territorio == null) {
      _avisar('Escolha o território do negócio.');
      return;
    }
    final semMapa = _localizacao.text.trim().isEmpty;
    final ok = await _confirmar(
      'Publicar no app?',
      '"${_nome.text.trim()}" vai aparecer em $_categoria › '
          '${_subcategoria.text.trim()}.'
          '${semMapa ? '\n\nSem localização: o negócio não aparece no mapa '
                    'nem no "perto de mim".' : ''}',
      'Publicar',
    );
    if (!ok) return;

    setState(() => _salvando = true);
    final revisado = _revisado();
    final db = FirebaseFirestore.instance;
    final comercio = db.collection('comercios').doc();
    final batch = db.batch()
      ..set(
        comercio,
        comercioDoCadastro(
          {...widget.dados, ...revisado},
          cadastroId: widget.id,
          categoria: _categoria!,
          subcategoria: _subcategoria.text,
          territorio: _territorio ?? '',
          localizacao: _localizacao.text,
        ),
      )
      ..update(_cadastros.doc(widget.id), {
        ...revisado,
        'categoria': _categoria,
        'subcategoria': _subcategoria.text.trim(),
        'territorio': _territorio ?? '',
        'localizacao': _localizacao.text.trim(),
        'status': StatusCadastro.aprovado.name,
        'comercioId': comercio.id,
        'motivo': FieldValue.delete(),
        'revisadoEm': FieldValue.serverTimestamp(),
      });
    try {
      await batch.commit();
    } catch (e) {
      _falhou(e);
      return;
    }
    if (!mounted) return;
    await _oferecerAviso(
      'Publicado!',
      'Olá, ${_primeiroNome()}! O ${_nome.text.trim()} foi aprovado e já '
          'aparece no app ZapBairro, em $_categoria › '
          '${_subcategoria.text.trim()}. Obrigado por fazer parte! '
          '— Equipe ZapBairro',
    );
  }

  Future<void> _recusar() async {
    final motivo = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogoMotivo(),
    );
    if (motivo == null) return;
    setState(() => _salvando = true);
    try {
      await _cadastros.doc(widget.id).update({
        'status': StatusCadastro.recusado.name,
        'motivo': motivo,
        'revisadoEm': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _falhou(e);
      return;
    }
    if (!mounted) return;
    await _oferecerAviso(
      'Cadastro recusado',
      'Olá, ${_primeiroNome()}! Revisamos o cadastro do ${_c.nome} no '
          'ZapBairro e não foi possível publicar agora'
          '${motivo.isEmpty ? '' : ': $motivo'}. Qualquer dúvida, fale com a '
          'gente por aqui. — Equipe ZapBairro',
    );
  }

  /// Tira o negócio do app e devolve o cadastro para os pendentes (para
  /// corrigir e publicar de novo).
  Future<void> _despublicar() async {
    final ok = await _confirmar(
      'Tirar do app?',
      '"${_c.nome}" deixa de aparecer no app e volta para os pendentes. '
          'As visitas dele são perdidas.',
      'Tirar do app',
    );
    if (!ok) return;
    setState(() => _salvando = true);
    final db = FirebaseFirestore.instance;
    final comercioId = (widget.dados['comercioId'] ?? '').toString();
    final batch = db.batch();
    if (comercioId.isNotEmpty) {
      batch.delete(db.collection('comercios').doc(comercioId));
    }
    batch.update(_cadastros.doc(widget.id), {
      'status': StatusCadastro.pendente.name,
      'comercioId': FieldValue.delete(),
      'revisadoEm': FieldValue.serverTimestamp(),
    });
    try {
      await batch.commit();
    } catch (e) {
      _falhou(e);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _voltarParaPendentes() async {
    setState(() => _salvando = true);
    try {
      await _cadastros.doc(widget.id).update({
        'status': StatusCadastro.pendente.name,
        'revisadoEm': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _falhou(e);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  String _primeiroNome() {
    final nome = _c.responsavel.trim();
    return nome.isEmpty ? 'tudo bem' : nome.split(RegExp(r'\s+')).first;
  }

  Future<void> _oferecerAviso(String titulo, String mensagem) async {
    final avisar = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Text(
          'Avisar ${_c.responsavel} no WhatsApp '
          '${formatarCelular(_c.celular)}?\n\n"$mensagem"',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Agora não'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(c, true),
            icon: const Icon(Icons.chat),
            label: const Text('Avisar'),
          ),
        ],
      ),
    );
    if (avisar == true) {
      await abrirWhatsAppNumeroCompleto(comDdi(_c.celular), mensagem: mensagem);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<bool> _confirmar(String titulo, String texto, String acao) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(acao),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  void _falhou(Object e) {
    debugPrint('Falha na revisão do cadastro: $e');
    if (!mounted) return;
    setState(() => _salvando = false);
    _avisar('Não foi possível salvar. Confira a internet e tente de novo.');
  }

  void _avisar(String texto) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _procurarNoMapa() async {
    final busca = [
      _endereco.text.trim(),
      if (_c.cidade.isNotEmpty) '${_c.cidade} ${_c.uf}',
    ].join(', ');
    await launchUrl(
      Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': busca,
      }),
      mode: LaunchMode.externalApplication,
    );
  }

  // ------------------------------------------------------------------
  // Tela
  // ------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final territorios = TerritorioService.territorios.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _pendente ? 'Revisar cadastro' : 'Cadastro',
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: Colors.green[900],
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: AbsorbPointer(
        absorbing: _salvando,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _situacao(),
                _titulo('Quem cadastrou (não aparece no app)'),
                Text(
                  '${_c.responsavel} · ${formatarCelular(_c.celular)}',
                  style: const TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  'Enviado em ${_quando(widget.dados['criadoEm'])}'
                  '${(widget.dados['plataforma'] ?? '').toString().isEmpty ? '' : ' pelo ${widget.dados['plataforma']}'}',
                  style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => abrirWhatsAppNumeroCompleto(
                      comDdi(_c.celular),
                      mensagem:
                          'Olá, ${_primeiroNome()}! Aqui é da equipe '
                          'ZapBairro, sobre o cadastro do ${_c.nome}.',
                    ),
                    icon: const Icon(Icons.chat),
                    label: const Text('Falar com o lojista'),
                  ),
                ),

                _titulo('Onde aparece no app'),
                DropdownButtonFormField<String>(
                  initialValue: _categoria,
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  items: [
                    for (final c in kCategorias)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: _pendente
                      ? (v) => setState(() {
                          _categoria = v;
                          _especialidades = _carregarEspecialidades();
                        })
                      : null,
                  validator: (v) => v == null ? 'Escolha a categoria' : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _subcategoria,
                  enabled: _pendente,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Especialidade (subcategoria)',
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? 'Informe a especialidade'
                      : null,
                ),
                if (_pendente && _especialidades != null)
                  FutureBuilder<List<String>>(
                    future: _especialidades,
                    builder: (context, snap) {
                      final nomes = snap.data ?? const <String>[];
                      if (nomes.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            for (final n in nomes)
                              ActionChip(
                                label: Text(n),
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _subcategoria.text = n),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                if (territorios.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: territorios.any((t) => t.id == _territorio)
                        ? _territorio
                        : null,
                    decoration: const InputDecoration(labelText: 'Território'),
                    items: [
                      for (final t in territorios)
                        DropdownMenuItem(value: t.id, child: Text(t.nome)),
                    ],
                    onChanged: _pendente
                        ? (v) => setState(() => _territorio = v)
                        : null,
                    validator: (v) => v == null ? 'Escolha o território' : null,
                  ),
                ],
                const SizedBox(height: 8),
                TextFormField(
                  controller: _localizacao,
                  enabled: _pendente,
                  decoration: const InputDecoration(
                    labelText: 'Localização (latitude, longitude)',
                    hintText: '-1.33186, -48.44317',
                    helperText:
                        'No Google Maps, toque e segure no ponto e '
                        'copie os números. Sem ela o negócio não aparece no mapa.',
                    helperMaxLines: 2,
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isNotEmpty && lerCoordenada(v) == null
                      ? 'Use o formato -1.33186, -48.44317'
                      : null,
                ),
                if (_pendente)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _procurarNoMapa,
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('Procurar o endereço no Google Maps'),
                    ),
                  ),

                _titulo('Dados do negócio (aparecem no app)'),
                _campo(_nome, 'Nome do negócio', obrigatorio: true),
                _campo(_endereco, 'Endereço', obrigatorio: true),
                _campo(_descricao, 'Descrição', obrigatorio: true, linhas: 4),
                _campo(_entrega, 'Entrega / visita / orçamento'),
                TextFormField(
                  controller: _whatsapp,
                  enabled: _pendente,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'WhatsApp do negócio ("Falar com a loja")',
                  ),
                  validator: (v) => erroDoCelular(v ?? ''),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _telefone2,
                  enabled: _pendente,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: '"Pedidos e suporte" (vazio = sem o botão)',
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? null : erroDoCelular(v ?? ''),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _email,
                  enabled: _pendente,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'E-mail'),
                  validator: (v) =>
                      emailValido(v ?? '') == null ? 'E-mail inválido' : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _site,
                  enabled: _pendente,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Site'),
                  validator: (v) =>
                      siteValido(v ?? '') == null ? 'Site inválido' : null,
                ),

                _titulo('Dias e horário'),
                IgnorePointer(
                  ignoring: !_pendente,
                  child: EditorHorario(
                    dias: _dias,
                    horaMarcada: _horaMarcada,
                    onChanged: (dias, horaMarcada) => setState(() {
                      _dias = dias;
                      _horaMarcada = horaMarcada;
                    }),
                  ),
                ),
                if (_erroHorario != null)
                  Text(
                    _erroHorario!,
                    style: TextStyle(color: Colors.red[700], fontSize: 12.5),
                  ),
                const SizedBox(height: 24),
                ..._acoes(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _situacao() {
    final (cor, texto) = switch (_status) {
      StatusCadastro.pendente => (
        Colors.amber[100]!,
        'Aguardando revisão. Confira os dados, complete o que falta e '
            'aprove ou recuse.',
      ),
      StatusCadastro.aprovado => (
        Colors.green[100]!,
        'Publicado no app em ${_quando(widget.dados['revisadoEm'])}.',
      ),
      StatusCadastro.recusado => (
        Colors.red[100]!,
        'Recusado em ${_quando(widget.dados['revisadoEm'])}'
            '${(widget.dados['motivo'] ?? '').toString().isEmpty ? '.' : ': ${widget.dados['motivo']}'}',
      ),
    };
    return Card(
      color: cor,
      margin: EdgeInsets.zero,
      child: Padding(padding: const EdgeInsets.all(12), child: Text(texto)),
    );
  }

  List<Widget> _acoes() {
    if (_salvando) {
      return [const Center(child: CircularProgressIndicator())];
    }
    switch (_status) {
      case StatusCadastro.pendente:
        return [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green[700],
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 50),
            ),
            onPressed: _aprovar,
            icon: const Icon(Icons.check),
            label: const Text('Aprovar e publicar'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red[700],
              side: BorderSide(color: Colors.red[700]!),
              minimumSize: const Size(double.infinity, 46),
            ),
            onPressed: _recusar,
            icon: const Icon(Icons.close),
            label: const Text('Recusar'),
          ),
        ];
      case StatusCadastro.aprovado:
        return [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red[700],
              minimumSize: const Size(double.infinity, 46),
            ),
            onPressed: _despublicar,
            icon: const Icon(Icons.visibility_off),
            label: const Text('Tirar do app (para corrigir)'),
          ),
        ];
      case StatusCadastro.recusado:
        return [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 46),
            ),
            onPressed: _voltarParaPendentes,
            icon: const Icon(Icons.undo),
            label: const Text('Voltar para os pendentes'),
          ),
        ];
    }
  }

  Widget _titulo(String texto) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 6),
    child: Text(
      texto,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: Colors.green[900],
      ),
    ),
  );

  Widget _campo(
    TextEditingController c,
    String rotulo, {
    bool obrigatorio = false,
    int linhas = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        controller: c,
        enabled: _pendente,
        minLines: 1,
        maxLines: linhas,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: rotulo),
        validator: obrigatorio
            ? (v) => (v ?? '').trim().isEmpty ? 'Obrigatório' : null
            : null,
      ),
    );
  }
}

class _DialogoMotivo extends StatefulWidget {
  const _DialogoMotivo();

  @override
  State<_DialogoMotivo> createState() => _DialogoMotivoState();
}

class _DialogoMotivoState extends State<_DialogoMotivo> {
  final _motivo = TextEditingController();

  static const _sugestoes = [
    'fora da área atendida pelo ZapBairro',
    'faltam dados do negócio',
    'o negócio já está cadastrado',
  ];

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Recusar cadastro'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _motivo,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Motivo (vai na mensagem ao lojista)',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final s in _sugestoes)
                  ActionChip(
                    label: Text(s),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _motivo.text = s),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _motivo.text.trim()),
          child: const Text('Recusar'),
        ),
      ],
    );
  }
}
