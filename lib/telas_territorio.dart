// Telas do território: o cadastro do morador (celular + CEP), o botão
// "Território" da tela inicial e da lista, e a folha de escolha.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'localizacao.dart';
import 'morador.dart';
import 'tela_cadastro_negocio.dart';
import 'territorio.dart';

// =====================================================================
// CADASTRO DO MORADOR
// =====================================================================

/// Abre o cadastro. Devolve a sugestão de território quando salvou (null se
/// o morador pulou ou não há território para o CEP dele).
Future<SugestaoTerritorio?> mostrarCadastroMorador(
  BuildContext context, {
  required bool obrigatorio,
  Morador? atual,
}) {
  return showDialog<SugestaoTerritorio?>(
    context: context,
    barrierDismissible: !obrigatorio,
    builder: (_) => _DialogoCadastro(obrigatorio: obrigatorio, atual: atual),
  );
}

class _DialogoCadastro extends StatefulWidget {
  final bool obrigatorio;
  final Morador? atual;

  const _DialogoCadastro({required this.obrigatorio, this.atual});

  @override
  State<_DialogoCadastro> createState() => _DialogoCadastroState();
}

class _DialogoCadastroState extends State<_DialogoCadastro> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _celular;
  late final TextEditingController _cep;
  bool _salvando = false;

  // Erro que só a consulta aos Correios descobre (CEP que não existe).
  String? _erroCep;

  @override
  void initState() {
    super.initState();
    final m = widget.atual;
    _celular = TextEditingController(
      text: m == null ? '' : formatarCelular(m.celular),
    );
    _cep = TextEditingController(text: m == null ? '' : formatarCep(m.cep));
  }

  @override
  void dispose() {
    _celular.dispose();
    _cep.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    setState(() => _erroCep = null);
    if (!_form.currentState!.validate()) return;
    setState(() => _salvando = true);

    final cep = cepValido(_cep.text)!;
    final consulta = await consultarCep(cep);
    if (!mounted) return;
    if (consulta.situacao == SituacaoCep.naoExiste) {
      setState(() {
        _salvando = false;
        _erroCep = 'CEP não encontrado nos Correios. Confira os números.';
      });
      _form.currentState!.validate();
      return;
    }

    // Sem internet o CEP fica salvo mesmo assim: o começo do CEP já basta
    // para achar o território.
    final morador = Morador(
      celular: celularComDdd(_celular.text)!,
      cep: cep,
      bairro: consulta.bairro,
      cidade: consulta.cidade,
      uf: consulta.uf,
    );
    final sugestao = sugerirTerritorio(
      TerritorioService.territorios.value,
      cep: morador.cep,
      bairro: morador.bairro,
      cidade: morador.cidade,
      uf: morador.uf,
    );
    await MoradorService.salvar(
      morador,
      territorio: sugestao?.territorio.id ?? '',
    );
    if (mounted) Navigator.pop(context, sugestao);
  }

  Future<void> _pular() async {
    await MoradorService.marcarQuePulou();
    if (mounted) Navigator.pop(context);
  }

  // O lojista cadastra o negócio por cima deste diálogo. Ao voltar, o
  // celular e o CEP que ele digitou lá já vêm preenchidos aqui.
  Future<void> _cadastrarNegocio() async {
    final enviado = await abrirCadastroNegocio(
      context,
      celular: celularComDdd(_celular.text) ?? '',
    );
    if (enviado == null || !mounted) return;
    setState(() {
      if (celularComDdd(_celular.text) == null) {
        _celular.text = formatarCelular(enviado.celular);
      }
      if (cepValido(_cep.text) == null) _cep.text = formatarCep(enviado.cep);
    });
  }

  @override
  Widget build(BuildContext context) {
    final editando = widget.atual != null;
    return PopScope(
      canPop: !widget.obrigatorio,
      child: AlertDialog(
        title: Text(editando ? 'Seu cadastro' : 'Bem-vindo ao ZapBairro!'),
        content: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Informe seu celular e o CEP de casa. Pelo CEP mostramos '
                  'o seu território no ZapBairro, mesmo com o GPS desligado.',
                  style: TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _celular,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [MascaraNumerica('(##) #####-####')],
                  decoration: const InputDecoration(
                    labelText: 'Celular com DDD',
                    hintText: '(91) 98555-4004',
                    hintStyle: TextStyle(color: Colors.black26),
                    prefixIcon: Icon(Icons.phone_android),
                  ),
                  validator: (v) => erroDoCelular(v ?? ''),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _cep,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [MascaraNumerica('#####-###')],
                  onFieldSubmitted: (_) => _salvando ? null : _salvar(),
                  decoration: const InputDecoration(
                    labelText: 'CEP',
                    hintText: '66823-110',
                    hintStyle: TextStyle(color: Colors.black26),
                    prefixIcon: Icon(Icons.markunread_mailbox_outlined),
                  ),
                  validator: (v) {
                    if (cepValido(v ?? '') == null) {
                      return 'Informe o CEP com 8 números';
                    }
                    return _erroCep;
                  },
                ),
                if (!editando) ...[
                  const SizedBox(height: 18),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  Text(
                    'Tem um comércio ou presta serviço no bairro?',
                    style: TextStyle(fontSize: 13.5, color: Colors.grey[800]),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.green[800],
                        side: BorderSide(color: Colors.green[700]!),
                      ),
                      onPressed: _salvando ? null : _cadastrarNegocio,
                      icon: const Icon(Icons.storefront),
                      label: const Text('Cadastrar meu negócio'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (!widget.obrigatorio)
            TextButton(
              onPressed: _salvando
                  ? null
                  : (editando ? () => Navigator.pop(context) : _pular),
              child: Text(editando ? 'Cancelar' : 'Agora não'),
            ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green[700],
              foregroundColor: Colors.white,
            ),
            onPressed: _salvando ? null : _salvar,
            child: _salvando
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(editando ? 'Salvar' : 'Começar'),
          ),
        ],
      ),
    );
  }
}

/// Máscara só de números: cada '#' é um dígito, o resto é escrito sozinho.
/// O separador só aparece depois que o dígito seguinte é digitado, então o
/// apagar funciona sem travar no traço ou no parêntese.
class MascaraNumerica extends TextInputFormatter {
  final String mascara;
  MascaraNumerica(this.mascara);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final maximo = '#'.allMatches(mascara).length;
    var digitos = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitos.length > maximo) digitos = digitos.substring(0, maximo);

    final texto = StringBuffer();
    var i = 0;
    for (final c in mascara.split('')) {
      if (i >= digitos.length) break;
      texto.write(c == '#' ? digitos[i++] : c);
    }
    final resultado = texto.toString();
    return TextEditingValue(
      text: resultado,
      selection: TextSelection.collapsed(offset: resultado.length),
    );
  }
}

/// Avisa o território que o cadastro achou e oferece filtrar por ele.
void avisarTerritorioSugerido(BuildContext context, SugestaoTerritorio s) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(
        'Seu território: ${s.territorio.nome}. O app mostra todos os '
        'negócios; toque em Território para ver só os dele.',
      ),
      action: SnackBarAction(
        label: 'Ver só ele',
        onPressed: () => TerritorioService.escolher(
          FiltroTerritorio.doTerritorio(
            s.territorio,
            TerritorioService.territorios.value,
          ),
        ),
      ),
    ),
  );
}

// =====================================================================
// BOTÃO TERRITÓRIO
// =====================================================================
final Listenable _estadoTerritorio = Listenable.merge([
  TerritorioService.territorios,
  TerritorioService.filtro,
]);

/// Botão largo da tela inicial. Some enquanto não há território cadastrado.
class BotaoTerritorio extends StatelessWidget {
  const BotaoTerritorio({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _estadoTerritorio,
      builder: (context, _) {
        if (TerritorioService.territorios.value.isEmpty) {
          return const SizedBox.shrink();
        }
        final filtro = TerritorioService.filtro.value;
        final ativo = filtro != null;
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Material(
            color: ativo ? Colors.green[700] : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(30),
              side: BorderSide(color: Colors.green[700]!, width: 1.2),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(30),
              onTap: () => escolherTerritorio(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_on,
                      size: 20,
                      color: ativo ? Colors.white : Colors.green[800],
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(
                              text: 'Território: ',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            TextSpan(
                              text: filtro?.rotulo ?? 'Todos (base completa)',
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: ativo ? Colors.white : Colors.black87,
                        ),
                      ),
                    ),
                    Text(
                      'Trocar',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ativo ? Colors.white : Colors.green[800],
                      ),
                    ),
                    Icon(
                      Icons.arrow_drop_down,
                      color: ativo ? Colors.white : Colors.green[800],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Chip da barra de filtros da lista de comércios.
class ChipTerritorio extends StatelessWidget {
  const ChipTerritorio({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _estadoTerritorio,
      builder: (context, _) {
        if (TerritorioService.territorios.value.isEmpty) {
          return const SizedBox.shrink();
        }
        final filtro = TerritorioService.filtro.value;
        final ativo = filtro != null;
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilterChip(
            avatar: Icon(
              Icons.location_on,
              size: 18,
              color: ativo ? Colors.white : Colors.green[800],
            ),
            showCheckmark: false,
            label: Text(filtro?.rotulo ?? 'Todos os territórios'),
            labelStyle: TextStyle(
              color: ativo ? Colors.white : Colors.black87,
              fontWeight: FontWeight.w600,
            ),
            selected: ativo,
            selectedColor: Colors.green[700],
            onSelected: (_) => escolherTerritorio(context),
          ),
        );
      },
    );
  }
}

// =====================================================================
// FOLHA DE ESCOLHA
// =====================================================================
Future<void> escolherTerritorio(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _FolhaTerritorio(),
  );
}

class _FolhaTerritorio extends StatefulWidget {
  const _FolhaTerritorio();

  @override
  State<_FolhaTerritorio> createState() => _FolhaTerritorioState();
}

class _FolhaTerritorioState extends State<_FolhaTerritorio> {
  @override
  void initState() {
    super.initState();
    // Lê o cadastro do disco na primeira vez (no iOS ele pode nem existir).
    if (MoradorService.cadastro.value == null) MoradorService.atual();
  }

  void _escolher(FiltroTerritorio? filtro) {
    TerritorioService.escolher(filtro);
    Navigator.pop(context);
  }

  Future<void> _editarCadastro() async {
    final sugestao = await mostrarCadastroMorador(
      context,
      obrigatorio: false,
      atual: MoradorService.cadastro.value,
    );
    if (sugestao != null && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _estadoTerritorio,
        MoradorService.cadastro,
      ]),
      builder: (context, _) {
        final todos = TerritorioService.territorios.value;
        final atual = TerritorioService.filtro.value;
        final morador = MoradorService.cadastro.value;
        final sugestao = sugerirTerritorio(
          todos,
          cep: morador?.cep ?? '',
          bairro: morador?.bairro ?? '',
          cidade: morador?.cidade ?? '',
          uf: morador?.uf ?? '',
          posicao: LocalizacaoService.ultima,
        );

        final opcoes = <Widget>[
          _opcao(
            icone: Icons.public,
            titulo: 'Todos os territórios',
            subtitulo: 'A base completa do ZapBairro',
            selecionada: atual == null,
            onTap: () => _escolher(null),
          ),
        ];
        for (final grupo in agruparPorCidade(todos)) {
          final daCidade = grupo.value;
          final locais = daCidade.where((t) => !t.cidadeInteira).toList();
          final cidades = daCidade.where((t) => t.cidadeInteira).toList();
          final cidade = daCidade.first.cidade;
          final uf = daCidade.first.uf;

          if (cidade.isNotEmpty && (locais.length > 1 || cidades.isNotEmpty)) {
            final filtro = cidades.isNotEmpty
                ? FiltroTerritorio.doTerritorio(cidades.first, todos)
                : FiltroTerritorio.daCidade(cidade, uf, todos);
            opcoes.add(
              _opcao(
                icone: Icons.location_city,
                titulo: filtro.rotulo,
                subtitulo: 'Todos os bairros de $cidade',
                selecionada: atual == filtro,
                onTap: () => _escolher(filtro),
              ),
            );
          }
          for (final t in locais) {
            final filtro = FiltroTerritorio.doTerritorio(t, todos);
            opcoes.add(
              _opcao(
                icone: Icons.place,
                titulo: t.nome,
                subtitulo: [
                  if (t.cidade.isNotEmpty) t.cidade,
                  if (t.parceiro.isNotEmpty) 'Parceiro: ${t.parceiro}',
                ].join(' · '),
                selecionada: atual == filtro,
                recuo: cidade.isNotEmpty && locais.length > 1,
                onTap: () => _escolher(filtro),
              ),
            );
          }
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                const Text(
                  'Território',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'Escolha um território para ver só os negócios dele. Não '
                  'achou o que procura? Volte para "Todos".',
                  style: TextStyle(fontSize: 13.5, color: Colors.grey[700]),
                ),
                if (sugestao != null) ...[
                  const SizedBox(height: 12),
                  _cartaoSugestao(sugestao, todos),
                ],
                const SizedBox(height: 8),
                ...opcoes,
                const Divider(height: 24),
                _rodapeCadastro(morador),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _cartaoSugestao(SugestaoTerritorio s, List<Territorio> todos) {
    final origem = s.origem == OrigemSugestao.cep
        ? 'pelo seu CEP'
        : 'pela sua localização';
    return Card(
      color: Colors.green[50],
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.green[700]!),
      ),
      child: ListTile(
        leading: Icon(Icons.home_work, color: Colors.green[800]),
        title: Text(
          s.territorio.nome,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text('Seu território ($origem)'),
        trailing: Text(
          'Ver só ele',
          style: TextStyle(
            color: Colors.green[800],
            fontWeight: FontWeight.bold,
          ),
        ),
        onTap: () =>
            _escolher(FiltroTerritorio.doTerritorio(s.territorio, todos)),
      ),
    );
  }

  Widget _opcao({
    required IconData icone,
    required String titulo,
    required String subtitulo,
    required bool selecionada,
    required VoidCallback onTap,
    bool recuo = false,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.only(left: recuo ? 28 : 0, right: 0),
      leading: Icon(
        icone,
        color: selecionada ? Colors.green[800] : Colors.grey[700],
      ),
      title: Text(
        titulo,
        style: TextStyle(
          fontWeight: selecionada ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: subtitulo.isEmpty ? null : Text(subtitulo),
      trailing: selecionada
          ? Icon(Icons.check_circle, color: Colors.green[700])
          : null,
      onTap: onTap,
    );
  }

  Widget _rodapeCadastro(Morador? morador) {
    return Row(
      children: [
        Icon(Icons.markunread_mailbox_outlined, color: Colors.grey[700]),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            morador == null
                ? 'Informe seu CEP para o app sugerir o seu território.'
                : 'Seu CEP: ${formatarCep(morador.cep)}'
                      '${morador.bairro.isEmpty ? '' : ' (${morador.bairro})'}',
            style: TextStyle(fontSize: 13.5, color: Colors.grey[800]),
          ),
        ),
        TextButton(
          onPressed: _editarCadastro,
          child: Text(morador == null ? 'Informar' : 'Alterar'),
        ),
      ],
    );
  }
}
