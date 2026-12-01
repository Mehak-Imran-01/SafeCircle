import 'package:flutter/material.dart';

import '../models/trusted_contact.dart';
import '../services/auth_service.dart';
import '../services/contacts_service.dart';
import '../services/token_storage.dart';

/// Interactive UI widget displaying the user's trusted contacts list
/// with Add, Edit, and Delete functionality.
class TrustedContactsCard extends StatefulWidget {
  final ContactsService contactsService;
  final TokenStorage tokenStorage;
  final ValueChanged<int>? onCountChanged;

  const TrustedContactsCard({
    super.key,
    required this.contactsService,
    required this.tokenStorage,
    this.onCountChanged,
  });

  @override
  State<TrustedContactsCard> createState() => _TrustedContactsCardState();
}

class _TrustedContactsCardState extends State<TrustedContactsCard> {
  List<TrustedContact> _contacts = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _fetchContacts();
  }

  Future<void> _fetchContacts() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await widget.tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Session expired. Please log in again.');
      }

      final list = await widget.contactsService.listContacts(token);
      if (!mounted) return;
      setState(() {
        _contacts = list;
        _isLoading = false;
      });
      widget.onCountChanged?.call(list.length);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load contacts: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _showContactDialog({TrustedContact? contactToEdit}) async {
    final messenger = ScaffoldMessenger.of(context);
    final isEditing = contactToEdit != null;
    final nameController = TextEditingController(text: contactToEdit?.name ?? '');
    final phoneController =
        TextEditingController(text: contactToEdit?.phoneNumber ?? '');
    final relationController =
        TextEditingController(text: contactToEdit?.relationship ?? '');
    final formKey = GlobalKey<FormState>();

    bool isSubmitting = false;
    String? dialogError;

    await showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogInnerCtx, setDialogState) {
          return AlertDialog(
            title: Text(isEditing ? 'Edit Trusted Contact' : 'Add Trusted Contact'),
            content: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (dialogError != null) ...[
                      Container(
                        padding: const EdgeInsets.all(8),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text(
                          dialogError!,
                          style: TextStyle(color: Colors.red.shade800, fontSize: 13),
                        ),
                      ),
                    ],
                    TextFormField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Full Name *',
                        hintText: 'e.g. Sarah Smith',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter contact name';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone Number *',
                        hintText: 'e.g. +12025550101',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter phone number';
                        }
                        if (value.trim().length < 3) {
                          return 'Phone number is too short';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: relationController,
                      decoration: const InputDecoration(
                        labelText: 'Relationship (Optional)',
                        hintText: 'e.g. Mother, Sister, Friend',
                        prefixIcon: Icon(Icons.people_outline),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() {
                          isSubmitting = true;
                          dialogError = null;
                        });

                        try {
                          final token = await widget.tokenStorage.getToken();
                          if (token == null || token.isEmpty) {
                            throw const ApiException('Session expired.');
                          }

                          if (isEditing) {
                            final updated = await widget.contactsService.updateContact(
                              token: token,
                              contactId: contactToEdit.id,
                              name: nameController.text.trim(),
                              phoneNumber: phoneController.text.trim(),
                              relationship: relationController.text.trim(),
                            );
                            if (!mounted) return;
                            setState(() {
                              final index = _contacts.indexWhere(
                                  (c) => c.id == contactToEdit.id);
                              if (index != -1) {
                                _contacts[index] = updated;
                              }
                            });
                          } else {
                            final created = await widget.contactsService.createContact(
                              token: token,
                              name: nameController.text.trim(),
                              phoneNumber: phoneController.text.trim(),
                              relationship: relationController.text.trim(),
                            );
                            if (!mounted) return;
                            setState(() {
                              _contacts.insert(0, created);
                            });
                            widget.onCountChanged?.call(_contacts.length);
                          }

                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }

                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                isEditing
                                    ? 'Contact updated successfully.'
                                    : 'Contact added to your Trusted Circle.',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        } on ApiException catch (e) {
                          setDialogState(() {
                            isSubmitting = false;
                            dialogError = e.message;
                          });
                        } catch (e) {
                          setDialogState(() {
                            isSubmitting = false;
                            dialogError = 'An error occurred: $e';
                          });
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isEditing ? 'Save Changes' : 'Add Contact'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleDeleteContact(TrustedContact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Contact'),
        content: Text(
          'Are you sure you want to remove ${contact.name} from your trusted circle? '
          'They will no longer receive emergency alerts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final token = await widget.tokenStorage.getToken();
      if (token == null || token.isEmpty) {
        throw const ApiException('Session expired.');
      }

      await widget.contactsService.deleteContact(
        token: token,
        contactId: contact.id,
      );

      if (!mounted) return;
      setState(() {
        _contacts.removeWhere((c) => c.id == contact.id);
      });
      widget.onCountChanged?.call(_contacts.length);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${contact.name} removed from your Trusted Circle.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete contact: $e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colorScheme.outlineVariant.withAlpha(80)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header Row: Icon + Title + Count Badge + Add Button
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.people_alt,
                    color: colorScheme.onPrimaryContainer,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Trusted Circle',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (!_isLoading && _errorMessage == null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: colorScheme.primary.withAlpha(30),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${_contacts.length}',
                                style: TextStyle(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Contacts alerted when you trigger SOS',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  icon: const Icon(Icons.person_add, size: 20),
                  tooltip: 'Add Trusted Contact',
                  onPressed: () => _showContactDialog(),
                ),
              ],
            ),
            const Divider(height: 28),

            // Content: Loading, Error, Empty, or Contact List
            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24.0),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_errorMessage != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer.withAlpha(120),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      _errorMessage!,
                      style: TextStyle(color: colorScheme.onErrorContainer),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _fetchContacts,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (_contacts.isEmpty)
              _buildEmptyState(colorScheme, theme)
            else
              _buildContactsList(colorScheme, theme),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme, ThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withAlpha(100),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(
            Icons.contacts_outlined,
            size: 40,
            color: colorScheme.primary.withAlpha(160),
          ),
          const SizedBox(height: 10),
          Text(
            'No trusted contacts added yet',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Add friends or family members who will immediately receive push notifications with your location when SOS is activated.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => _showContactDialog(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add First Contact'),
          ),
        ],
      ),
    );
  }

  Widget _buildContactsList(ColorScheme colorScheme, ThemeData theme) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _contacts.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final contact = _contacts[index];
        final initial =
            contact.name.isNotEmpty ? contact.name[0].toUpperCase() : '?';

        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withAlpha(70),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colorScheme.outlineVariant.withAlpha(50)),
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            leading: CircleAvatar(
              backgroundColor: colorScheme.primaryContainer,
              foregroundColor: colorScheme.onPrimaryContainer,
              child: Text(
                initial,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    contact.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (contact.relationship != null &&
                    contact.relationship!.isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      contact.relationship!,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
            subtitle: Text(
              contact.phoneNumber,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: 'Edit',
                  onPressed: () => _showContactDialog(contactToEdit: contact),
                ),
                IconButton(
                  icon: Icon(Icons.delete_outline,
                      size: 20, color: colorScheme.error),
                  tooltip: 'Delete',
                  onPressed: () => _handleDeleteContact(contact),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
