import 'dart:collection';

import 'package:material_ui/material_ui.dart';

/// Read-only review of an already validated CREATE payload.
///
/// No HTTP client, credentials or mutation callbacks are available.
class ActivityCreateReviewPage extends StatelessWidget {
  ActivityCreateReviewPage({
    super.key,
    required Map<String, dynamic> payload,
    this.accountName,
    this.showReadOnlyNotice = true,
    this.statusContent,
    this.bottomActions,
    this.showBackToEditor = true,
  }) : payload = UnmodifiableMapView(Map<String, dynamic>.of(payload));

  final Map<String, dynamic> payload;
  final String? accountName;
  final bool showReadOnlyNotice;
  final Widget? statusContent;
  final Widget? bottomActions;
  final bool showBackToEditor;

  @override
  Widget build(BuildContext context) {
    final accountId = payload['accountId'] as String?;
    final currency = payload['currency'] as String? ?? '';

    Widget item(String label, Object? value) {
      return ListTile(
        dense: true,
        title: Text(label),
        subtitle: Text(value?.toString() ?? 'Not specified'),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Review activity')),
      body: SafeArea(
        child: Column(
          children: [
            ?statusContent,
            Expanded(
              child: ListView(
                key: const ValueKey('activity-create-review'),
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Review the activity before saving',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  item('Activity type', payload['type']),
                  item('Date', payload['date']),
                  item('Instrument', payload['symbol']),
                  item('Data source', payload['dataSource']),
                  item('Currency', currency),
                  item('Quantity', payload['quantity']),
                  item('Unit price', payload['unitPrice']),
                  item('Fee', payload['fee']),
                  if (payload.containsKey('tax')) item('Tax', payload['tax']),
                  item(
                    'Account',
                    accountId == null
                        ? 'No account'
                        : accountName == null
                        ? accountId
                        : '$accountName ($accountId)',
                  ),
                  if (payload.containsKey('comment'))
                    item('Notes', payload['comment']),
                  item(
                    'Update account balance',
                    payload['updateAccountBalance'] == true ? 'Yes' : 'No',
                  ),
                  const Divider(),
                  const SizedBox(height: 12),
                  if (showReadOnlyNotice)
                    const Text(
                      'Preview only. No activity has been saved.',
                      key: ValueKey('activity-review-read-only'),
                    ),
                  const SizedBox(height: 16),
                  if (showBackToEditor)
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Back to editor'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: bottomActions == null
          ? null
          : SafeArea(top: false, child: bottomActions!),
    );
  }
}
