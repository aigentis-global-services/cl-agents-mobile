import 'package:flutter/material.dart';

import '../../shared/l10n/l10n.dart';

import 'package:flutter_hooks/flutter_hooks.dart';

import '../../shared/hosted/hosted_join_policy.dart';
import '../../shared/theme/grid.dart';
import '../../shared/widgets/onboarding_step_page.dart';

/// Consent is explicit and scoped to the policy version shown on this screen.
class HostedJoinPolicyView extends HookWidget {
  const HostedJoinPolicyView({
    super.key,
    required this.policy,
    required this.onAccept,
    this.fullScreen = false,
    this.onBack,
  });
  final HostedJoinPolicy policy;
  final VoidCallback onAccept;
  final bool fullScreen;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final ageConfirmed = useState(false);
    final l10n = context.l10n;
    final children = <Widget>[
      if (policy.terms != null)
        ExpansionTile(
          tilePadding: fullScreen ? EdgeInsets.zero : null,
          expandedCrossAxisAlignment: fullScreen
              ? CrossAxisAlignment.stretch
              : null,
          title: Text(l10n.onboardingPolicyTermsTitle),
          children: [
            Padding(
              padding: fullScreen
                  ? const EdgeInsets.symmetric(vertical: Grid.sm)
                  : const EdgeInsets.all(Grid.sm),
              child: SelectableText(policy.terms!),
            ),
          ],
        ),
      if (policy.privacy != null)
        ExpansionTile(
          tilePadding: fullScreen ? EdgeInsets.zero : null,
          expandedCrossAxisAlignment: fullScreen
              ? CrossAxisAlignment.stretch
              : null,
          title: Text(l10n.onboardingPolicyPrivacyTitle),
          children: [
            Padding(
              padding: fullScreen
                  ? const EdgeInsets.symmetric(vertical: Grid.sm)
                  : const EdgeInsets.all(Grid.sm),
              child: SelectableText(policy.privacy!),
            ),
          ],
        ),
      if (policy.ageRequired)
        CheckboxListTile(
          contentPadding: fullScreen ? EdgeInsets.zero : null,
          value: ageConfirmed.value,
          onChanged: (value) => ageConfirmed.value = value ?? false,
          title: Text(l10n.onboardingPolicyAgeConfirm),
        ),
      const SizedBox(height: Grid.sm),
      FilledButton(
        onPressed: !policy.ageRequired || ageConfirmed.value ? onAccept : null,
        child: Text(l10n.onboardingPolicyAccept),
      ),
    ];
    if (fullScreen) {
      return OnboardingStepPage(
        title: l10n.onboardingPolicyJoinTitle,
        subtitle: policy.terms != null && policy.privacy != null
            ? l10n.onboardingPolicyReviewBoth
            : policy.terms != null
            ? l10n.onboardingPolicyReviewTerms
            : policy.privacy != null
            ? l10n.onboardingPolicyReviewPrivacy
            : null,
        onBack: onBack ?? () {},
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children.sublist(0, children.length - 1),
        ),
        actions: [children.last],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}
