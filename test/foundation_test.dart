import 'package:flutter_test/flutter_test.dart';
import 'package:zero9pos/core/security/local_credentials.dart';
import 'package:zero9pos/core/text/humanize.dart';

void main() {
  test('credentials are hashed with the documented PBKDF2 envelope', () async {
    final encoded = await LocalCredentials.hashSecret('correct horse');
    expect(encoded, startsWith(r'pbkdf2_sha256$120000$'));

    final parts = encoded.split(r'$');
    expect(parts, hasLength(4));
    expect(parts.first, 'pbkdf2_sha256');
    expect(int.parse(parts[1]), greaterThanOrEqualTo(100000));

    expect(
      await LocalCredentials.verifySecret('correct horse', encoded),
      isTrue,
    );
    expect(
      await LocalCredentials.verifySecret('wrong horse', encoded),
      isFalse,
    );
  });

  test('the same secret hashes differently because of the random salt', () async {
    final first = await LocalCredentials.hashSecret('1234');
    final second = await LocalCredentials.hashSecret('1234');
    expect(first, isNot(second));
    expect(await LocalCredentials.verifySecret('1234', first), isTrue);
    expect(await LocalCredentials.verifySecret('1234', second), isTrue);
  });

  test('a malformed stored hash never verifies', () async {
    expect(await LocalCredentials.verifySecret('1234', 'not-a-hash'), isFalse);
    expect(await LocalCredentials.verifySecret('1234', 'a\$b\$c'), isFalse);
  });

  test('validation patterns cover Ugandan input forms', () {
    expect(LocalCredentials.pinPattern.hasMatch('1234'), isTrue);
    expect(LocalCredentials.pinPattern.hasMatch('123456'), isTrue);
    expect(LocalCredentials.pinPattern.hasMatch('12'), isFalse);
    expect(LocalCredentials.pinPattern.hasMatch('12a4'), isFalse);

    expect(LocalCredentials.emailPattern.hasMatch('owner@shop.ug'), isTrue);
    expect(LocalCredentials.emailPattern.hasMatch('owner@shop'), isFalse);

    expect(LocalCredentials.phonePattern.hasMatch('+256 772 123 456'), isTrue);
    expect(LocalCredentials.phonePattern.hasMatch('0772123456'), isTrue);
    expect(LocalCredentials.phonePattern.hasMatch('call me'), isFalse);
  });

  test('humanizeToken turns configuration keys into readable labels', () {
    expect(humanizeToken('unit_space'), 'Unit space');
    expect(humanizeToken('order_item'), 'Order item');
    expect(humanizeToken(''), '');
    expect(titleCase('wholesale'), 'Wholesale');
  });
}
