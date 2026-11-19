// Categorias da tela inicial. Até a 1.3 eram 12 fixas no código; desde a 1.4
// a lista vem do painel do site (GET /api/v1/categorias, tarefas 4328 e 4342
// do Spacelist), na ordem do painel.
//
// - As 12 de sempre continuam sempre na tela, com o ícone e a cor de antes.
// - Categoria criada no painel entra com ícone padrão e cor própria, mas só
//   quando tem loja no território escolhido (sem loja, o quadrinho abriria
//   vazio).
// - Sem internet e sem nada guardado no aparelho, ficam as 12.
import 'package:flutter/material.dart';

import 'api.dart';
import 'negocio.dart';

/// Um quadrinho da tela inicial.
class CategoriaTela {
  final String nome;
  final IconData icone;
  final Color cor;

  const CategoriaTela(this.nome, this.icone, this.cor);
}

/// Ícone e cor das 12 categorias de sempre (as mesmas de [kCategorias]).
const Map<String, (IconData, Color)> kVisualCategorias = {
  'Alimentação': (Icons.fastfood, Colors.orange),
  'Serviços': (Icons.build, Colors.blue),
  'Beleza & Estética': (Icons.content_cut, Colors.pink),
  'Comércio': (Icons.shopping_bag, Colors.purple),
  'Saúde & Bem-estar': (Icons.local_hospital, Colors.red),
  'Educação': (Icons.school, Colors.teal),
  'Pet Shop': (Icons.pets, Colors.brown),
  'Automotivo': (Icons.directions_car, Colors.amber),
  'Moda & Acessórios': (Icons.checkroom, Colors.deepOrange),
  'Construção': (Icons.home, Colors.blueGrey),
  'Lazer & Eventos': (Icons.celebration, Colors.indigo),
  'Imobiliárias': (Icons.apartment, Colors.green),
};

/// Ícone das categorias criadas no painel.
const IconData kIconeCategoriaNova = Icons.storefront;

/// Cores das categorias novas (fora as que as 12 já usam). A cor sai do nome,
/// então a mesma categoria tem sempre a mesma cor.
const List<Color> kCoresCategoriaNova = [
  Colors.cyan,
  Colors.deepPurple,
  Colors.lightGreen,
  Colors.lightBlue,
  Colors.pinkAccent,
  Colors.orangeAccent,
];

Color corDaCategoriaNova(String nome) {
  final soma = nome.codeUnits.fold<int>(0, (a, b) => a + b);
  return kCoresCategoriaNova[soma % kCoresCategoriaNova.length];
}

CategoriaTela _paraTela(String nome) {
  final visual = kVisualCategorias[nome];
  return visual != null
      ? CategoriaTela(nome, visual.$1, visual.$2)
      : CategoriaTela(nome, kIconeCategoriaNova, corDaCategoriaNova(nome));
}

/// Os quadrinhos da tela inicial.
///
/// [daApi]: lista de /api/v1/categorias (null = ainda não chegou).
/// [comercios]: base de lojas da API (null = ainda não chegou); com ela, a
/// categoria nova só aparece se tiver loja [visivel] no território escolhido.
/// Sem ela, vale a contagem da API.
List<CategoriaTela> categoriasDaTela({
  List<Map<String, dynamic>>? daApi,
  List<DocApi>? comercios,
  required bool Function(Map<String, dynamic> dados) visivel,
}) {
  final nomes = <String>[];
  for (final c in daApi ?? const <Map<String, dynamic>>[]) {
    final nome = (c['nome'] ?? '').toString().trim();
    if (nome.isEmpty || nomes.contains(nome)) continue;
    if (!kVisualCategorias.containsKey(nome)) {
      final temLoja = comercios != null
          ? comercios.any((d) {
              final dados = d.data();
              return dados['categoria'] == nome && visivel(dados);
            })
          : ((c['comercios'] as num?) ?? 0) > 0;
      if (!temLoja) continue;
    }
    nomes.add(nome);
  }
  // As 12 de sempre nunca somem, mesmo que a API não mande alguma.
  for (final nome in kCategorias) {
    if (!nomes.contains(nome)) nomes.add(nome);
  }
  return [for (final nome in nomes) _paraTela(nome)];
}
