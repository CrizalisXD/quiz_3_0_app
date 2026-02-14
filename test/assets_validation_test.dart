import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/validation/asset_validation.dart';

void main() {
  test('Assets validation', () async {
    TestWidgetsFlutterBinding.ensureInitialized();

    final validator = AssetValidator();
    final report = await validator.validateAll(
      levelAssetPaths: const [
        'assets/content/question_bank/japan.json',
        // TODO: добавить когда файлы появятся
      ],
      skillTreePath: 'assets/skill_tree/role_skill_tree.json',
    );

    expect(
      report.ok,
      true,
      reason: report.toPrettyString(),
    );
  });
}
