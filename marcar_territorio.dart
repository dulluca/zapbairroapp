// Grava o campo 'territorio' nas lojas que já estão no Firestore, sem apagar
// nem regravar a coleção (os ids das lojas, as visitas e os favoritos dos
// moradores ficam como estão).
//
// Uso: marca todas as lojas SEM território com o id dado:
//   dart run marcar_territorio.dart maguari-tenone
//
// Para ver o que vai acontecer sem gravar nada:
//   dart run marcar_territorio.dart maguari-tenone --simular
//
// Serve também para depois de uma importação feita com uma planilha sem a
// coluna 'territorio': as lojas voltam para a base sem perder mais nada.
import 'dart:convert';
import 'dart:io';

import 'package:firedart/firedart.dart';

void main(List<String> argumentos) async {
  final simular = argumentos.contains('--simular');
  final ids = argumentos.where((a) => !a.startsWith('--')).toList();
  if (ids.length != 1) {
    print(
      'Use: dart run marcar_territorio.dart <id-do-territorio> [--simular]',
    );
    exit(1);
  }
  final territorio = ids.single.trim();

  final chave = jsonDecode(await File('chave-firebase.json').readAsString());
  Firestore.initialize(chave['project_id'] as String);

  final existe = await Firestore.instance
      .collection('territorios')
      .where('id', isEqualTo: territorio)
      .get();
  if (existe.isEmpty) {
    print(
      '❌ O território "$territorio" não está na coleção "territorios". '
      'Rode antes: dart run importar.dart territorios',
    );
    exit(1);
  }

  final lojas = await Firestore.instance.collection('comercios').get();
  final semTerritorio = lojas
      .where((d) => (d.map['territorio'] ?? '').toString().trim().isEmpty)
      .toList();
  print(
    '🏘️ ${lojas.length} loja(s) no Firestore, ${semTerritorio.length} sem '
    'território.',
  );

  for (final doc in semTerritorio) {
    if (simular) {
      print('🔎 iria marcar: ${doc.map['nome']}');
      continue;
    }
    await Firestore.instance.collection('comercios').document(doc.id).update({
      'territorio': territorio,
    });
    print('✅ ${doc.map['nome']}');
  }
  print(simular ? '🔎 Simulação concluída.' : '🎉 Lojas marcadas.');
  exit(0);
}
