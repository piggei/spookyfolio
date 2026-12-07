import 'account_balance_failure.dart';
import 'activity_write_models.dart';

final _accountIdPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

String validateAccountWriteId(String value) {
  if (!_accountIdPattern.hasMatch(value)) {
    throw const FormatException('Invalid account ID');
  }
  return value;
}

// Preserve derived units exactly: GBp is not GBP and ZAc is not ZAR.
bool _isAccountCurrencyCode(String value) =>
    RegExp(r'^[A-Z]{3}$').hasMatch(value) ||
    const {'GBp', 'ZAc'}.contains(value);

class EditableAccount {
  const EditableAccount({
    required this.id,
    required this.name,
    required this.currency,
    required this.platformId,
    required this.comment,
    required this.activitiesCount,
    this.platformName,
    this.balance,
    this.managedCash = false,
  });

  final String id, name, currency;
  final String? platformId, platformName, comment;
  final int? activitiesCount;
  final double? balance;
  final bool managedCash;

  factory EditableAccount.fromJson(Map<String, dynamic> json) {
    String requiredText(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Missing account $key');
      }
      return value;
    }

    String? nullableText(String key) {
      if (!json.containsKey(key) ||
          (json[key] != null && json[key] is! String)) {
        throw FormatException('Incomplete account $key');
      }
      return json[key] as String?;
    }

    final count = json['activitiesCount'];
    if (count != null && (count is! int || count < 0)) {
      throw const FormatException('Invalid account activity count');
    }
    final balance = json['balance'];
    if (balance != null && (balance is! num || !balance.isFinite)) {
      throw const FormatException('Invalid account balance');
    }
    final cashManagement = json['cashManagement'];
    if (cashManagement != null && cashManagement is! Map<String, dynamic>) {
      throw const FormatException('Invalid Cash management data');
    }
    final platformId = nullableText('platformId');
    if (platformId != null && platformId.trim().isEmpty) {
      throw const AccountBalanceFormatException(
        'Invalid account platform',
        AccountBalanceIssue.accountPlatformInvalid,
      );
    }
    final platform = json['platform'];
    return EditableAccount(
      id: validateAccountWriteId(requiredText('id')),
      name: requiredText('name'),
      currency: requiredText('currency'),
      platformId: platformId,
      comment: nullableText('comment'),
      activitiesCount: count as int?,
      managedCash: cashManagement != null,
      balance: balance == null ? null : (balance as num).toDouble(),
      platformName: platform is Map && platform['name'] is String
          ? platform['name'] as String
          : null,
    );
  }
}

class AccountPlatform {
  const AccountPlatform(this.id, this.name);
  final String id, name;
}

class AccountEditorOptions {
  const AccountEditorOptions(this.currencies, this.platforms);
  final List<String> currencies;
  final List<AccountPlatform> platforms;

  factory AccountEditorOptions.fromJson(
    Map<String, dynamic> info,
    Map<String, dynamic> catalog,
  ) {
    final currencies = info['currencies'];
    final platforms = catalog['platforms'];
    if (currencies is! List ||
        currencies.isEmpty ||
        currencies.any((v) => v is! String) ||
        platforms is! List) {
      throw const FormatException('Invalid account editor options');
    }
    final usableCurrencies =
        currencies.cast<String>().where(_isAccountCurrencyCode).toSet().toList()
          ..sort();
    if (usableCurrencies.isEmpty) {
      throw const FormatException('No supported account currencies returned');
    }
    final parsed = <AccountPlatform>[];
    final seen = <String>{};
    for (final item in platforms) {
      if (item is! Map ||
          item['id'] is! String ||
          (item['id'] as String).isEmpty ||
          item['name'] is! String ||
          (item['name'] as String).isEmpty ||
          !seen.add(item['id'] as String)) {
        throw const AccountBalanceFormatException(
          'Invalid account platform',
          AccountBalanceIssue.accountPlatformInvalid,
        );
      }
      parsed.add(AccountPlatform(item['id'] as String, item['name'] as String));
    }
    return AccountEditorOptions(
      List.unmodifiable(usableCurrencies),
      List.unmodifiable(parsed),
    );
  }
}

class AccountWriteRequest {
  const AccountWriteRequest({
    required this.name,
    required this.currency,
    required this.platformId,
    required this.comment,
    this.balance,
    this.cashSetup,
  });
  final AccountCashSetup? cashSetup;
  final String name, currency;
  final String? platformId, comment;
  // Omitted by default: EDIT must not create today's cash checkpoint implicitly.
  final String? balance;

  Map<String, dynamic> toJson({String? id}) {
    if (name.trim().isEmpty) {
      throw const AccountBalanceFormatException(
        'Account name is required',
        AccountBalanceIssue.accountNameRequired,
      );
    }
    if (!_isAccountCurrencyCode(currency)) {
      throw const AccountBalanceFormatException(
        'Select an account currency',
        AccountBalanceIssue.accountCurrencyRequired,
      );
    }
    if (comment != null && comment!.length > 2000) {
      throw const AccountBalanceFormatException(
        'Notes must contain at most 2000 characters',
        AccountBalanceIssue.accountNotesTooLong,
      );
    }
    if (platformId != null && platformId!.trim().isEmpty) {
      throw const AccountBalanceFormatException(
        'Invalid account platform',
        AccountBalanceIssue.accountPlatformInvalid,
      );
    }
    num? parsed;
    if (balance != null) {
      final input = balance!.trim();
      if (!RegExp(r'^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?$').hasMatch(input)) {
        throw const AccountBalanceFormatException(
          'Enter a decimal cash balance',
          AccountBalanceIssue.accountBalanceDecimal,
        );
      }
      parsed = num.tryParse(input);
      if (parsed == null || !parsed.isFinite) {
        throw const AccountBalanceFormatException(
          'Invalid cash balance',
          AccountBalanceIssue.accountBalanceInvalid,
        );
      }
      String canonical(String text) => text.contains('.')
          ? text
                .replaceFirst(RegExp(r'0+$'), '')
                .replaceFirst(RegExp(r'\.$'), '')
          : text;
      final digits = input
          .replaceAll(RegExp(r'[-.]'), '')
          .replaceFirst(RegExp(r'^0+'), '');
      if ((parsed == 0 && input.replaceAll(RegExp(r'[-.0]'), '').isNotEmpty) ||
          (digits.length > 15 &&
              canonical(formatActivityNumber(parsed.toDouble())) !=
                  canonical(input))) {
        throw const AccountBalanceFormatException(
          'Cash balance cannot be represented safely',
          AccountBalanceIssue.accountBalanceUnsafe,
        );
      }
    }
    return {
      if (id != null) 'id': validateAccountWriteId(id),
      'name': name.trim(),
      'currency': currency,
      'platformId': platformId,
      'comment': comment == null || comment!.trim().isEmpty
          ? null
          : comment!.trim(),
      'balance': ?parsed,
      // Omit tags: both controllers preserve existing tags when absent.
    };
  }
}

class AccountMutationResult {
  const AccountMutationResult(this.id, this.operation, {this.name});
  final String id, operation;
  final String? name;
}

class AccountCashSetup {
  const AccountCashSetup({
    required this.enabled,
    required this.defaultUpdateCash,
    required this.includeCashInPortfolio,
    this.revision,
    this.needsConfiguration = true,
  });
  final bool enabled, defaultUpdateCash, includeCashInPortfolio;
  final bool needsConfiguration;
  final int? revision;
}
