import 'package:colmenis/shared/theme/colmenis_icons.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Unarchive uses restoration instead of crossed-out archiving', () {
    expect(ColmenisIcons.archiveRestore.codePoint, 0xfafd);
    expect(ColmenisIcons.archiveRestore, isNot(ColmenisIcons.archive));
    expect(ColmenisIcons.archiveRestore.codePoint, isNot(0xf0ad));
  });

  test('temporary channels use an hourglass distinct from running status', () {
    expect(ColmenisIcons.clockFading.codePoint, 0xef93);
    expect(ColmenisIcons.clockFading, isNot(ColmenisIcons.clock3));
  });
}
