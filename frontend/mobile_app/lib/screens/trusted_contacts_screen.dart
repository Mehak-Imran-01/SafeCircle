import 'package:flutter/material.dart';

import '../services/contacts_service.dart';
import '../services/token_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/trusted_contacts_card.dart';

/// Dedicated Trusted Contacts screen supporting list, add, edit, and delete
/// operations via [TrustedContactsCard]. Can be rendered either standalone
/// or embedded inside the bottom navigation shell.
class TrustedContactsScreen extends StatelessWidget {
  final ContactsService contactsService;
  final TokenStorage tokenStorage;
  final ValueChanged<int>? onContactsCountChanged;
  final bool embedded;

  const TrustedContactsScreen({
    super.key,
    required this.contactsService,
    required this.tokenStorage,
    this.onContactsCountChanged,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final content = SafeArea(
      top: !embedded,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: SafeCircleTheme.softBlush.withAlpha(140),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: SafeCircleTheme.rosePink.withAlpha(70),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.notifications_active_outlined,
                    color: SafeCircleTheme.deepPlum,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'People in your Trusted Circle receive real-time push notifications when you trigger SOS, cancel an alert, or start/miss a Safe Journey.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: SafeCircleTheme.darkText,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TrustedContactsCard(
              contactsService: contactsService,
              tokenStorage: tokenStorage,
              onCountChanged: onContactsCountChanged,
            ),
          ],
        ),
      ),
    );

    if (embedded) {
      return Column(
        children: [
          AppBar(
            automaticallyImplyLeading: false,
            title: const Text('Trusted Contacts'),
          ),
          Expanded(child: content),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Trusted Contacts')),
      body: content,
    );
  }
}
