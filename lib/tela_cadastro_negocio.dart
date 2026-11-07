// "Cadastrar meu negócio": o lojista preenche e o pedido vai para a revisão
// da equipe ZapBairro (coleção 'cadastros_negocios'). Nada é publicado aqui.
//
// Ordem dos campos combinada na reunião de 2026-11-07: nome do negócio,
// endereço com CEP, descrição, dias/horário, entrega/visita/orçamento, nome,
// celular para notificações, e-mail e site.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'horario.dart';
import 'morador.dart';
import 'negocio.dart';
import 'telas_territorio.dart' show MascaraNumerica;

/// Abre o cadastro. Devolve o cadastro quando foi enviado (null se a pessoa
/// voltou sem enviar).
Future<CadastroNegocio?> abrirCadastroNegocio(
  BuildContext context, {
  String celular = '',
}) {
  return Navigator.of(context).push<CadastroNegocio>(
    MaterialPageRoute(
      builder: (_) => TelaCadastroNegocio(celularInicial: celular),
    ),
  );
}

class TelaCadastroNegocio extends StatefulWidget {
  /// Celular do cadastro do morador, para já vir preenchido.
  final String celularInicial;

  const TelaCadastroNegocio({super.key, this.celularInicial = ''});

  @override
  State<TelaCadastroNegocio> createState() => _TelaCadastroNegocioState();
}

class _TelaCadastroNegocioState extends State<TelaCadastroNegocio> {
  final _form = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _cep = TextEditingController();
  final _endereco = TextEditingController();
  final _descricao = TextEditingController();
  final _detalheAtendimento = TextEditingController();
  final _responsavel = TextEditingController();
  late final TextEditingController _celular;
  final _whatsapp = TextEditingController();
  final _email = TextEditingController();
  final _site = TextEditingController();

  List<List<Intervalo>> _dias = List.generate(7, (_) => <Intervalo>[]);
  bool _horaMarcada = false;
  final Set<String> _atendimento = {};
  bool _mesmoWhatsapp = true;
  bool _consentiu = false;

  ConsultaCep? _consultaCep;
  String _cepConsultado = '';
  bool _consultandoCep = false;

  bool _tentouEnviar = false;
  bool _enviando = false;
  CadastroNegocio? _enviado;
  bool _ficouNaFila = false;

  @override
  void initState() {
    super.initState();
    _celular = TextEditingController(
      text: widget.celularInicial.isEmpty
          ? ''
          : formatarCelular(widget.celularInicial),
    );
    _cep.addListener(_aoMudarCep);
  }

  @override
  void dispose() {
    for (final c in [
      _nome,
      _cep,
      _endereco,
      _descricao,
      _detalheAtendimento,
      _responsavel,
      _celular,
      _whatsapp,
      _email,
      _site,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _preencheuAlgo =>
      _nome.text.trim().isNotEmpty ||
      _endereco.text.trim().isNotEmpty ||
      _descricao.text.trim().isNotEmpty ||
      _responsavel.text.trim().isNotEmpty;

  // ------------------------------------------------------------------
  // CEP: ao completar os 8 números, busca rua, bairro e cidade.
  // ------------------------------------------------------------------
  void _aoMudarCep() {
    final cep = cepValido(_cep.text);
    if (cep == null || cep == _cepConsultado) return;
    _buscarCep(cep);
  }

  Future<ConsultaCep> _buscarCep(String cep) async {
    _cepConsultado = cep;
    setState(() => _consultandoCep = true);
    final consulta = await consultarCep(cep);
    if (!mounted || _cepConsultado != cep) return consulta;
    setState(() {
      _consultandoCep = false;
      _consultaCep = consulta;
      if (consulta.situacao == SituacaoCep.encontrado &&
          _endereco.text.trim().isEmpty &&
          consulta.logradouro.isNotEmpty) {
        _endereco.text = '${consulta.logradouro}, ';
      }
    });
    if (_tentouEnviar) _form.currentState?.validate();
    return consulta;
  }

  String? _erroCep(String? v) {
    if (cepValido(v ?? '') == null) return 'Informe o CEP com 8 números';
    if (_consultaCep?.situacao == SituacaoCep.naoExiste &&
        _cepConsultado == cepValido(v ?? '')) {
      return 'CEP não encontrado nos Correios. Confira os números.';
    }
    return null;
  }

  // ------------------------------------------------------------------
  // Envio
  // ------------------------------------------------------------------
  String? get _erroHorario {
    if (_horaMarcada) return null;
    if (_dias.every((d) => d.isEmpty)) {
      return 'Marque os dias em que o negócio atende '
          '(ou "Atendo só com hora marcada")';
    }
    for (var i = 0; i < 7; i++) {
      final erro = erroDosTurnos(_dias[i]);
      if (erro != null) return '${kNomesDias[i]}: $erro';
    }
    return null;
  }

  String? get _erroAtendimento =>
      _atendimento.isEmpty ? 'Escolha ao menos uma opção' : null;

  Future<void> _enviar() async {
    FocusScope.of(context).unfocus();
    setState(() => _tentouEnviar = true);
    final formOk = _form.currentState!.validate();
    if (!formOk ||
        _erroHorario != null ||
        _erroAtendimento != null ||
        !_consentiu) {
      _avisar('Confira os campos marcados em vermelho.');
      return;
    }

    setState(() => _enviando = true);
    final cep = cepValido(_cep.text)!;
    var consulta = _consultaCep;
    if (consulta == null || _cepConsultado != cep) {
      consulta = await _buscarCep(cep);
    }
    if (!mounted) return;
    if (consulta.situacao == SituacaoCep.naoExiste) {
      setState(() => _enviando = false);
      _form.currentState!.validate();
      return;
    }

    final celular = celularComDdd(_celular.text)!;
    final cadastro = CadastroNegocio(
      nome: _nome.text,
      cep: cep,
      endereco: _endereco.text.trim().replaceAll(RegExp(r',\s*$'), ''),
      bairro: consulta.bairro,
      cidade: consulta.cidade,
      uf: consulta.uf,
      descricao: _descricao.text,
      dias: [for (final d in _dias) textoColunaDia(d)],
      horaMarcada: _horaMarcada,
      atendimento: kOpcoesAtendimento.where(_atendimento.contains).toList(),
      atendimentoDetalhe: _detalheAtendimento.text,
      responsavel: _responsavel.text,
      celular: celular,
      whatsapp: _mesmoWhatsapp ? celular : celularComDdd(_whatsapp.text)!,
      email: emailValido(_email.text)!,
      site: siteValido(_site.text)!,
    );

    var naFila = false;
    try {
      await FirebaseFirestore.instance
          .collection(kColecaoCadastros)
          .add({
            ...cadastro.paraMapa(),
            'status': StatusCadastro.pendente.name,
            'consentimento': true,
            'plataforma': defaultTargetPlatform.name,
            'celular_morador': MoradorService.cadastro.value?.celular ?? '',
            'criadoEm': FieldValue.serverTimestamp(),
          })
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      // Sem internet o Firestore guarda o pedido no aparelho e envia quando a
      // conexão voltar.
      naFila = true;
    } catch (e) {
      debugPrint('Não foi possível enviar o cadastro do negócio: $e');
      if (!mounted) return;
      setState(() => _enviando = false);
      _avisar(
        'Não foi possível enviar agora. Confira a internet e tente de novo.',
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _enviado = cadastro;
      _ficouNaFila = naFila;
    });
  }

  void _avisar(String texto) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<bool> _confirmarSaida() async {
    final sair = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sair sem enviar?'),
        content: const Text('O que você preencheu será perdido.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Continuar preenchendo'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    return sair ?? false;
  }

  // ------------------------------------------------------------------
  // Tela
  // ------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final enviado = _enviado;
    return PopScope(
      canPop: enviado == null && !_preencheuAlgo,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (enviado != null) {
          Navigator.pop(context, enviado);
          return;
        }
        if (await _confirmarSaida() && context.mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Cadastrar meu negócio',
            style: TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.green[700],
          iconTheme: const IconThemeData(color: Colors.white),
        ),
        body: enviado == null ? _formulario() : _confirmacao(enviado),
      ),
    );
  }

  Widget _formulario() {
    final consulta = _consultaCep;
    return Form(
      key: _form,
      autovalidateMode: _tentouEnviar
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: Colors.green[50],
              margin: EdgeInsets.zero,
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'Cadastre o seu negócio ou o de alguém do bairro (um parente '
                  'que não usa internet, por exemplo). Dá para cadastrar mais '
                  'de um. A equipe ZapBairro revisa os dados antes de o '
                  'negócio aparecer no app e avisa no celular informado.',
                  style: TextStyle(fontSize: 14, height: 1.35),
                ),
              ),
            ),

            _Secao('Nome do negócio'),
            TextFormField(
              controller: _nome,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 60,
              decoration: const InputDecoration(
                hintText: 'Ex.: Padaria Pão Quente',
                prefixIcon: Icon(Icons.storefront),
                counterText: '',
              ),
              validator: (v) => (v ?? '').trim().length < 2
                  ? 'Informe o nome do negócio'
                  : null,
            ),

            _Secao('Endereço do negócio com CEP'),
            TextFormField(
              controller: _cep,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [MascaraNumerica('#####-###')],
              decoration: InputDecoration(
                labelText: 'CEP',
                hintText: '66823-110',
                hintStyle: const TextStyle(color: Colors.black26),
                prefixIcon: const Icon(Icons.markunread_mailbox_outlined),
                suffixIcon: _consultandoCep
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
                helperText:
                    consulta != null &&
                        consulta.situacao == SituacaoCep.encontrado &&
                        _cepConsultado == cepValido(_cep.text)
                    ? [
                        consulta.bairro,
                        if (consulta.cidade.isNotEmpty)
                          '${consulta.cidade}/${consulta.uf}',
                      ].where((p) => p.isNotEmpty).join(' · ')
                    : null,
              ),
              validator: _erroCep,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _endereco,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Endereço',
                hintText: 'Rua, número e ponto de referência',
                prefixIcon: Icon(Icons.location_on_outlined),
                counterText: '',
              ),
              validator: (v) => (v ?? '').trim().replaceAll(',', '').length < 5
                  ? 'Informe a rua e o número'
                  : null,
            ),

            _Secao('Descrição do negócio'),
            TextFormField(
              controller: _descricao,
              textCapitalization: TextCapitalization.sentences,
              minLines: 3,
              maxLines: 6,
              maxLength: 400,
              decoration: const InputDecoration(
                hintText:
                    'O que você vende ou faz. Ex.: pães, bolos e salgados '
                    'feitos na hora; encomendas para festas.',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v ?? '').trim().length < 10
                  ? 'Conte em poucas palavras o que o negócio oferece'
                  : null,
            ),

            _Secao('Dias e horário de atendimento'),
            EditorHorario(
              dias: _dias,
              horaMarcada: _horaMarcada,
              onChanged: (dias, horaMarcada) => setState(() {
                _dias = dias;
                _horaMarcada = horaMarcada;
              }),
            ),
            if (_tentouEnviar && _erroHorario != null) _Erro(_erroHorario!),

            _Secao('Faz entrega, visita ou orçamento grátis?'),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final opcao in kOpcoesAtendimento)
                  FilterChip(
                    label: Text(opcao),
                    selected: _atendimento.contains(opcao),
                    selectedColor: Colors.green[100],
                    onSelected: (marcado) => setState(() {
                      marcado
                          ? _atendimento.add(opcao)
                          : _atendimento.remove(opcao);
                    }),
                  ),
              ],
            ),
            if (_tentouEnviar && _erroAtendimento != null)
              _Erro(_erroAtendimento!),
            const SizedBox(height: 8),
            TextFormField(
              controller: _detalheAtendimento,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: 'Detalhes (opcional)',
                hintText: 'Ex.: taxa de R\$ 5, pedido mínimo, regiões',
                counterText: '',
              ),
            ),

            // "Nome" da reunião de 2026-11-07. Quem cadastra pode ser outra
            // pessoa (o filho cadastra o negócio da mãe): vale o responsável.
            _Secao('Nome do responsável'),
            TextFormField(
              controller: _responsavel,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 60,
              decoration: const InputDecoration(
                hintText: 'Quem responde pelo negócio',
                prefixIcon: Icon(Icons.person_outline),
                counterText: '',
              ),
              validator: (v) => (v ?? '').trim().length < 2
                  ? 'Informe o nome do responsável'
                  : null,
            ),

            _Secao('Celular para receber as notificações'),
            TextFormField(
              controller: _celular,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              inputFormatters: [MascaraNumerica('(##) #####-####')],
              decoration: const InputDecoration(
                hintText: '(91) 98555-4004',
                hintStyle: TextStyle(color: Colors.black26),
                prefixIcon: Icon(Icons.phone_android),
                helperText:
                    'O ZapBairro avisa por aqui quando o cadastro for '
                    'revisado.',
              ),
              validator: (v) => erroDoCelular(v ?? ''),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _mesmoWhatsapp,
              onChanged: (v) => setState(() => _mesmoWhatsapp = v ?? true),
              title: const Text(
                'É também o WhatsApp do negócio (os clientes falam com você '
                'por ele)',
                style: TextStyle(fontSize: 14),
              ),
            ),
            if (!_mesmoWhatsapp)
              TextFormField(
                controller: _whatsapp,
                keyboardType: TextInputType.phone,
                inputFormatters: [MascaraNumerica('(##) #####-####')],
                decoration: const InputDecoration(
                  labelText: 'WhatsApp do negócio',
                  hintText: '(91) 98555-4004',
                  hintStyle: TextStyle(color: Colors.black26),
                  prefixIcon: Icon(Icons.chat_outlined),
                ),
                validator: (v) => erroDoCelular(v ?? ''),
              ),

            _Secao('E-mail (opcional)'),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: 'contato@seunegocio.com.br',
                hintStyle: TextStyle(color: Colors.black26),
                prefixIcon: Icon(Icons.alternate_email),
              ),
              validator: (v) =>
                  emailValido(v ?? '') == null ? 'E-mail inválido' : null,
            ),

            _Secao('Site (opcional)'),
            TextFormField(
              controller: _site,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: 'www.seunegocio.com.br ou @instagram',
                hintStyle: TextStyle(color: Colors.black26),
                prefixIcon: Icon(Icons.language),
              ),
              validator: (v) => siteValido(v ?? '') == null
                  ? 'Endereço do site inválido'
                  : null,
            ),

            const SizedBox(height: 16),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _consentiu,
              onChanged: (v) => setState(() => _consentiu = v ?? false),
              title: const Text(
                'Autorizo o ZapBairro a publicar no app os dados do negócio '
                '(nome, endereço, descrição, horário, WhatsApp, e-mail e site) '
                'depois da revisão. O nome do responsável e o celular de '
                'notificações não são publicados.',
                style: TextStyle(fontSize: 13.5),
              ),
              subtitle: _tentouEnviar && !_consentiu
                  ? Text(
                      'Marque para enviar',
                      style: TextStyle(color: Colors.red[700]),
                    )
                  : null,
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[700],
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _enviando ? null : _enviar,
              icon: _enviando
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send),
              label: const Text(
                'Enviar para revisão',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _confirmacao(CadastroNegocio c) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        Icon(Icons.check_circle, color: Colors.green[700], size: 80),
        const SizedBox(height: 16),
        const Text(
          'Cadastro enviado!',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(
          'A equipe ZapBairro vai revisar os dados de "${c.nome.trim()}". '
          'Quando for aprovado, o negócio aparece no app e você recebe um '
          'aviso no ${formatarCelular(c.celular)}.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, height: 1.4),
        ),
        if (_ficouNaFila) ...[
          const SizedBox(height: 12),
          Text(
            'Sem internet agora: o cadastro fica guardado no celular e é '
            'enviado assim que a conexão voltar, com o app aberto.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.orange[900]),
          ),
        ],
        const SizedBox(height: 32),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green[700],
            foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 50),
          ),
          onPressed: () => Navigator.pop(context, c),
          child: const Text('Voltar ao ZapBairro'),
        ),
        const SizedBox(height: 12),
        // Mais de um negócio, ou o negócio de outra pessoa: formulário novo,
        // com o mesmo celular de notificações já preenchido.
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.green[800],
            side: BorderSide(color: Colors.green[700]!),
            minimumSize: const Size(double.infinity, 48),
          ),
          onPressed: () => Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => TelaCadastroNegocio(celularInicial: c.celular),
            ),
            result: c,
          ),
          icon: const Icon(Icons.add_business),
          label: const Text('Cadastrar outro negócio'),
        ),
      ],
    );
  }
}

class _Secao extends StatelessWidget {
  final String titulo;
  const _Secao(this.titulo);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 6),
      child: Text(
        titulo,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Colors.green[900],
        ),
      ),
    );
  }
}

class _Erro extends StatelessWidget {
  final String texto;
  const _Erro(this.texto);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        texto,
        style: TextStyle(color: Colors.red[700], fontSize: 12.5),
      ),
    );
  }
}

// =====================================================================
// EDITOR DE HORÁRIO: um interruptor por dia, até dois turnos por dia.
// Usado no cadastro do lojista e na revisão da equipe.
// =====================================================================
const Intervalo _turnoPadrao = Intervalo(8 * 60, 18 * 60);

class EditorHorario extends StatelessWidget {
  final List<List<Intervalo>> dias;
  final bool horaMarcada;
  final void Function(List<List<Intervalo>> dias, bool horaMarcada) onChanged;

  const EditorHorario({
    super.key,
    required this.dias,
    required this.horaMarcada,
    required this.onChanged,
  });

  List<List<Intervalo>> _copia() => [
    for (final d in dias) [...d],
  ];

  void _ligar(int dia, bool aberto) {
    final novo = _copia();
    if (!aberto) {
      novo[dia] = [];
    } else {
      // Repete o dia aberto mais próximo antes deste: marcar segunda e depois
      // ligar terça a sexta já sai com o mesmo horário.
      List<Intervalo>? modelo;
      for (var i = dia - 1; i >= 0 && modelo == null; i--) {
        if (novo[i].isNotEmpty) modelo = novo[i];
      }
      for (var i = dia + 1; i < 7 && modelo == null; i++) {
        if (novo[i].isNotEmpty) modelo = novo[i];
      }
      novo[dia] = [
        ...(modelo ?? const [_turnoPadrao]),
      ];
    }
    onChanged(novo, horaMarcada);
  }

  Future<void> _editarTurno(BuildContext context, int dia, int indice) async {
    final Intervalo atual;
    if (indice < dias[dia].length) {
      atual = dias[dia][indice];
    } else if (dias[dia].isEmpty) {
      atual = _turnoPadrao;
    } else {
      // Segundo turno: sugere uma hora depois do fim do primeiro, por 4 horas.
      final fimAnterior = dias[dia].last.fim;
      final fim = (fimAnterior + 300) % 1440;
      atual = Intervalo((fimAnterior + 60) % 1440, fim == 0 ? 1440 : fim);
    }
    final escolhido = await showDialog<Intervalo>(
      context: context,
      builder: (_) => _DialogoTurno(dia: dia, inicial: atual),
    );
    if (escolhido == null) return;
    final novo = _copia();
    if (escolhido.diaInteiro) {
      novo[dia] = [escolhido];
    } else if (indice < novo[dia].length) {
      novo[dia][indice] = escolhido;
    } else {
      novo[dia].add(escolhido);
    }
    onChanged(novo, horaMarcada);
  }

  void _removerTurno(int dia, int indice) {
    final novo = _copia();
    novo[dia].removeAt(indice);
    onChanged(novo, horaMarcada);
  }

  String _rotulo(Intervalo t) => t.diaInteiro
      ? '24 horas'
      : '${formatarHora(t.inicio)} às ${formatarHora(t.fim)}';

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: horaMarcada,
          onChanged: (v) => onChanged(_copia(), v ?? false),
          title: const Text(
            'Atendo só com hora marcada',
            style: TextStyle(fontSize: 14),
          ),
        ),
        if (!horaMarcada)
          for (var dia = 0; dia < 7; dia++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 74,
                    child: Text(
                      kNomesDias[dia],
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Switch(
                    value: dias[dia].isNotEmpty,
                    activeTrackColor: Colors.green[600],
                    onChanged: (v) => _ligar(dia, v),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: dias[dia].isEmpty
                        ? Text(
                            'Fechado',
                            style: TextStyle(color: Colors.grey[600]),
                          )
                        : Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            children: [
                              for (var i = 0; i < dias[dia].length; i++)
                                InputChip(
                                  label: Text(_rotulo(dias[dia][i])),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      _editarTurno(context, dia, i),
                                  onDeleted: i == 0
                                      ? null
                                      : () => _removerTurno(dia, i),
                                ),
                              if (dias[dia].length < 2 &&
                                  !dias[dia].first.diaInteiro)
                                ActionChip(
                                  avatar: const Icon(Icons.add, size: 16),
                                  label: const Text('turno'),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _editarTurno(
                                    context,
                                    dia,
                                    dias[dia].length,
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
        if (!horaMarcada)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Toque no horário para mudar. "+ turno" serve para quem fecha '
              'no almoço.',
              style: TextStyle(fontSize: 12.5, color: Colors.grey[700]),
            ),
          ),
      ],
    );
  }
}

/// Escolha de "abre" e "fecha" de meia em meia hora (ou 24 horas).
class _DialogoTurno extends StatefulWidget {
  final int dia;
  final Intervalo inicial;

  const _DialogoTurno({required this.dia, required this.inicial});

  @override
  State<_DialogoTurno> createState() => _DialogoTurnoState();
}

class _DialogoTurnoState extends State<_DialogoTurno> {
  late int _abre = widget.inicial.diaInteiro ? 8 * 60 : widget.inicial.inicio;
  late int _fecha = widget.inicial.diaInteiro ? 18 * 60 : widget.inicial.fim;
  late bool _diaInteiro = widget.inicial.diaInteiro;

  List<DropdownMenuItem<int>> _opcoes(int atual, {required bool fechamento}) {
    final valores = <int>{
      for (
        var m = fechamento ? 30 : 0;
        m <= (fechamento ? 1440 : 1410);
        m += 30
      )
        m,
      atual,
    }.toList()..sort();
    return [
      for (final m in valores)
        DropdownMenuItem(
          value: m,
          child: Text(m == 1440 ? '24:00 (meia-noite)' : formatarHora(m)),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final viraODia = !_diaInteiro && _fecha <= _abre;
    return AlertDialog(
      title: Text(kNomesDias[widget.dia]),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _diaInteiro,
            onChanged: (v) => setState(() => _diaInteiro = v ?? false),
            title: const Text('Aberto 24 horas'),
          ),
          if (!_diaInteiro) ...[
            DropdownButtonFormField<int>(
              initialValue: _abre,
              decoration: const InputDecoration(labelText: 'Abre às'),
              menuMaxHeight: 320,
              items: _opcoes(_abre, fechamento: false),
              onChanged: (v) => setState(() => _abre = v ?? _abre),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _fecha,
              decoration: const InputDecoration(labelText: 'Fecha às'),
              menuMaxHeight: 320,
              items: _opcoes(_fecha, fechamento: true),
              onChanged: (v) => setState(() => _fecha = v ?? _fecha),
            ),
            if (viraODia)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Fecha no dia seguinte (depois da meia-noite).',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey[700]),
                ),
              ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _abre == _fecha && !_diaInteiro
              ? null
              : () => Navigator.pop(
                  context,
                  _diaInteiro
                      ? const Intervalo(0, 24 * 60)
                      : Intervalo(_abre, _fecha),
                ),
          child: const Text('OK'),
        ),
      ],
    );
  }
}
