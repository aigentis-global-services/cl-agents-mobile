import 'package:colmenis/features/channels/organization_switcher.dart';
import 'package:colmenis/shared/hosted/organization_directory.dart';
import 'package:colmenis/shared/theme/colmenis_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/widget_helpers.dart';

void main() {
  const acme = OrganizationSummary(
    id: 'org-acme',
    slug: 'acme',
    name: 'Acme',
    status: 'active',
    role: 'owner',
  );
  const globex = OrganizationSummary(
    id: 'org-globex',
    slug: 'globex',
    name: 'Globex',
    status: 'active',
    role: 'member',
  );
  const initech = OrganizationSummary(
    id: 'org-initech',
    slug: 'initech',
    name: 'Initech',
    status: 'suspended',
    role: 'member',
  );

  testWidgets('marks the active organization and selects an active one', (
    tester,
  ) async {
    final chosen = <String>[];
    await tester.pumpWidget(
      WidgetHelpers.testable(
        child: OrganizationChoices(
          organizations: const [acme, globex, initech],
          activeId: acme.id,
          onSelect: (organization) => chosen.add(organization.id),
        ),
      ),
    );

    expect(
      find.descendant(
        of: find.byKey(const Key('organization-row-org-acme')),
        matching: find.byIcon(ColmenisIcons.check),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(ColmenisIcons.check), findsOneWidget);

    await tester.tap(find.byKey(const Key('organization-row-org-globex')));
    await tester.pump();
    expect(chosen, ['org-globex']);
  });

  testWidgets('a suspended organization is listed but cannot be chosen', (
    tester,
  ) async {
    final chosen = <String>[];
    await tester.pumpWidget(
      WidgetHelpers.testable(
        child: OrganizationChoices(
          organizations: const [acme, initech],
          activeId: acme.id,
          onSelect: (organization) => chosen.add(organization.id),
        ),
      ),
    );

    expect(find.text('initech · suspended'), findsOneWidget);
    await tester.tap(find.byKey(const Key('organization-row-org-initech')));
    await tester.pump();
    expect(chosen, isEmpty);
  });

  test('a choice exists only for several organizations', () {
    expect(hasOrganizationChoice(null), isFalse);
    expect(hasOrganizationChoice(const OrganizationDirectory()), isFalse);
    expect(
      hasOrganizationChoice(const OrganizationDirectory(organizations: [acme])),
      isFalse,
    );
    expect(
      hasOrganizationChoice(
        const OrganizationDirectory(organizations: [acme, globex]),
      ),
      isTrue,
    );
  });
}
