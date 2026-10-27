import 'package:flutter_test/flutter_test.dart';
import 'package:zapbairro/morador.dart';
import 'package:zapbairro/telas_territorio.dart';

void main() {
  group('celularComDdd', () {
    test('formatos comuns', () {
      expect(celularComDdd('(91) 98555-4004'), '91985554004');
      expect(celularComDdd('91985554004'), '91985554004');
      expect(celularComDdd('+55 91 98555-4004'), '91985554004');
      expect(celularComDdd('5591985554004'), '91985554004');
      expect(celularComDdd('091985554004'), '91985554004');
    });

    test('sem DDD, DDD inexistente, fixo ou curto', () {
      expect(celularComDdd('98555-4004'), isNull);
      expect(celularComDdd('(20) 98555-4004'), isNull);
      expect(celularComDdd('(91) 3255-4004'), isNull);
      expect(celularComDdd('(91) 88555-4004'), isNull);
      expect(celularComDdd(''), isNull);
    });

    test('mensagem de erro diz o que faltou', () {
      expect(erroDoCelular('(91) 98555-4004'), isNull);
      expect(erroDoCelular(''), 'Informe seu celular com DDD');
      expect(erroDoCelular('98555-4004'), 'Faltou o DDD (ex.: 91)');
      expect(erroDoCelular('(20) 98555-4004'), 'DDD inválido');
      expect(erroDoCelular('(91) 3255-4004'), startsWith('Celular inválido'));
    });
  });

  group('CEP', () {
    test('8 números, com ou sem traço', () {
      expect(cepValido('66823-110'), '66823110');
      expect(cepValido('66823110'), '66823110');
      expect(cepValido('6682311'), isNull);
      expect(cepValido('00000-000'), isNull);
    });

    test('formatação', () {
      expect(formatarCep('66823110'), '66823-110');
      expect(formatarCelular('91985554004'), '(91) 98555-4004');
    });

    test('resposta do ViaCEP', () {
      final ok = lerRespostaViaCep(
        '{"cep":"66823-110","bairro":"Coqueiro","localidade":"Belém",'
        '"uf":"PA"}',
      );
      expect(ok.situacao, SituacaoCep.encontrado);
      expect(ok.bairro, 'Coqueiro');
      expect(ok.cidade, 'Belém');
      expect(ok.uf, 'PA');

      expect(
        lerRespostaViaCep('{"erro": true}').situacao,
        SituacaoCep.naoExiste,
      );
      expect(
        lerRespostaViaCep('{"erro": "true"}').situacao,
        SituacaoCep.naoExiste,
      );
    });
  });

  group('MascaraNumerica', () {
    String digitar(String mascara, String texto) => MascaraNumerica(mascara)
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: texto))
        .text;

    test('celular e CEP', () {
      expect(digitar('(##) #####-####', '91985554004'), '(91) 98555-4004');
      expect(digitar('(##) #####-####', '919'), '(91) 9');
      expect(digitar('(##) #####-####', '9198555400499'), '(91) 98555-4004');
      expect(digitar('#####-###', '66823110'), '66823-110');
      expect(digitar('#####-###', '66823'), '66823');
      expect(digitar('#####-###', ''), '');
    });
  });
}
