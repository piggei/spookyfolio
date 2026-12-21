import 'l10n/generated/app_localizations.dart';
import 'activity_data_changes.dart';
import 'display_format.dart';
import 'financial_read_context.dart';
import 'balance_management_service.dart';
import 'account_balance_color.dart';

import 'package:material_ui/material_ui.dart';

import 'account_detail_page.dart';
import 'account_editor_page.dart';
import 'account_management_service.dart';
import 'account_write_models.dart';
import 'activity_session_lease.dart';
import 'portfolio_client.dart';
import 'cash_service.dart';

/// Account overview with session-authorized management. Values are supplied by Ghostfolio, never
/// synthesized by adding amounts denominated in different currencies.
class AccountsPage extends StatefulWidget {
  const AccountsPage({
    super.key,
    required this.serverUrl,
    required this.jwt,
    required this.baseCurrency,
    this.client,
    this.embedded = false,
    this.presentation = false,
    this.refreshRevision = 0,
    this.loadCatalog,
    this.sharedCatalog,
    this.profile,
    this.sessionLease,
    this.accountService,
    this.onAccountChanged,
    this.isGhostfolioNg = false,
    this.cashService,
    this.balanceService,
  });

  final bool isGhostfolioNg;
  final CashService? cashService;
  final BalanceManagementService? balanceService;
  final String serverUrl;
  final String jwt;
  final String baseCurrency;
  final PortfolioClient? client;
  final bool embedded;
  final bool presentation;
  final int refreshRevision;
  final Future<FinancialRead<PortfolioAccountsCatalog>> Function()? loadCatalog;
  final Future<FinancialRead<PortfolioAccountsCatalog>>? sharedCatalog;
  final GhostfolioProfile? profile;
  final ActivitySessionLease? sessionLease;
  final AccountManagementService? accountService;
  final void Function(AccountMutationResult)? onAccountChanged;

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage>
    with ActivityDataObserver<AccountsPage> {
  late Future<FinancialRead<PortfolioAccountsCatalog>> _catalog;
  int _contextRevision = 0;
  bool _opening = false;
  bool _writeError = false;

  bool _can(String op) =>
      !widget.presentation &&
      widget.sessionLease?.isValid == true &&
      widget.profile?.canWriteAccount(op) == true;
  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.sessionLease?.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    widget.sessionLease?.addListener(_sessionChanged);
    _catalog = widget.sharedCatalog ?? _newCatalog();
  }

  @override
  void didUpdateWidget(covariant AccountsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.sessionLease, widget.sessionLease)) {
      oldWidget.sessionLease?.removeListener(_sessionChanged);
      widget.sessionLease?.addListener(_sessionChanged);
    }
    if (oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        !identical(oldWidget.sessionLease, widget.sessionLease) ||
        oldWidget.profile?.id != widget.profile?.id) {
      _contextRevision++;
      _opening = false;
      _writeError = false;
    }

    if (oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        !identical(oldWidget.sessionLease, widget.sessionLease) ||
        oldWidget.profile?.id != widget.profile?.id ||
        oldWidget.refreshRevision != widget.refreshRevision) {
      _catalog = widget.sharedCatalog ?? _newCatalog();
    }
  }

  @override
  void activityDataInvalidated() => _reload();

  void _reload() {
    _catalog = _newCatalog();
  }

  Future<FinancialRead<PortfolioAccountsCatalog>> _newCatalog() {
    final api = widget.client ?? PortfolioClient();
    final server = widget.serverUrl;
    final jwt = widget.jwt;

    return widget.loadCatalog?.call() ??
        readFinancialContext(
          readProfile: () => api.getProfile(serverUrl: server, jwt: jwt),
          readData: (_) => api.getAccountsCatalog(serverUrl: server, jwt: jwt),
        );
  }

  Future<void> _refresh() async {
    setState(_reload);
    final request = _catalog;

    try {
      await request;
    } catch (_) {
      // The FutureBuilder displays the request error.
    }
  }

  bool _current(
    int revision,
    ActivitySessionLease lease,
    String server,
    String jwt,
  ) =>
      mounted &&
      revision == _contextRevision &&
      lease.isValid &&
      identical(lease, widget.sessionLease) &&
      server == widget.serverUrl &&
      jwt == widget.jwt;

  Future<void> _openEditor(GhostfolioProfile profile) async {
    if (!_can('create') || !profile.canWriteAccount('create') || _opening) {
      return;
    }
    final revision = _contextRevision;
    final lease = widget.sessionLease!;
    final server = widget.serverUrl, jwt = widget.jwt;
    final service =
        widget.accountService ??
        AccountManagementService(reader: widget.client);
    setState(() {
      _opening = true;
      _writeError = false;
    });
    try {
      profile = await (widget.client ?? PortfolioClient()).getProfile(
        serverUrl: server,
        jwt: jwt,
      );
      if (!mounted ||
          !_current(revision, lease, server, jwt) ||
          !profile.canWriteAccount('create')) {
        return;
      }
      final result = await Navigator.of(context).push<AccountMutationResult>(
        MaterialPageRoute(
          builder: (_) => AccountEditorPage(
            serverUrl: server,
            jwt: jwt,
            sessionLease: lease,
            service: service,
            client: widget.client,
            baseCurrency: profile.baseCurrency!,
            isGhostfolioNg: widget.isGhostfolioNg,
            canConfigureCash:
                widget.profile?.canWriteAccount('update') == true &&
                profile.canWriteAccount('update') &&
                profile.scopes.contains('portfolio:read:values'),
            cashService: widget.cashService,
            isContextValid: () => _current(revision, lease, server, jwt),
          ),
        ),
      );
      if (_current(revision, lease, server, jwt) && result != null) {
        setState(_reload);
        widget.onAccountChanged?.call(result);
      }
    } catch (_) {
      if (_current(revision, lease, server, jwt)) {
        setState(() => _writeError = true);
      }
    } finally {
      if (mounted && revision == _contextRevision) {
        setState(() => _opening = false);
      }
    }
  }

  Future<void> _openAccount(
    PortfolioAccount account,
    GhostfolioProfile profile,
  ) async {
    final revision = _contextRevision;
    final lease = widget.sessionLease;
    final server = widget.serverUrl, jwt = widget.jwt;
    final result = await Navigator.of(context).push<AccountMutationResult>(
      MaterialPageRoute(
        builder: (_) => AccountDetailPage(
          account: account,
          baseCurrency: profile.baseCurrency!,
          serverUrl: server,
          jwt: jwt,
          client: widget.client,
          profile: profile,
          sessionLease: lease,
          accountService: widget.accountService,
          isGhostfolioNg: widget.isGhostfolioNg,
          cashService: widget.cashService,
          balanceService: widget.balanceService,
          onCashChanged: () {
            if (mounted && revision == _contextRevision) {
              setState(_reload);
              widget.onAccountChanged?.call(
                AccountMutationResult(account.id, 'cash'),
              );
            }
          },
          isContextValid: () =>
              mounted &&
              revision == _contextRevision &&
              server == widget.serverUrl &&
              jwt == widget.jwt &&
              identical(lease, widget.sessionLease),
        ),
      ),
    );
    if (mounted &&
        revision == _contextRevision &&
        server == widget.serverUrl &&
        jwt == widget.jwt &&
        lease?.isValid == true &&
        identical(lease, widget.sessionLease) &&
        result != null) {
      setState(_reload);
      widget.onAccountChanged?.call(result);
    }
  }

  String _amount(BuildContext context, double? value, String? currency) =>
      DisplayFormat.of(context).money(value, currency);

  String _allocation(BuildContext context, double? value) =>
      DisplayFormat.of(context).percent(value);

  @override
  Widget build(BuildContext context) {
    final header = AppBar(
      title: Text(AppLocalizations.of(context)!.navigationAccounts),
      actions: [
        IconButton(
          tooltip: AppLocalizations.of(context)!.accountRefresh,
          onPressed: () => setState(_reload),
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
    final body = SafeArea(
      child: FutureBuilder<FinancialRead<PortfolioAccountsCatalog>>(
        future: _catalog,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(AppLocalizations.of(context)!.accountLoadFailed),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => setState(_reload),
                        child: Text(AppLocalizations.of(context)!.commonRetry),
                      ),
                    ],
                  ),
                ),
              );
            }
            return const Center(child: CircularProgressIndicator());
          }
          final read = snapshot.requireData;
          final restricted =
              widget.presentation ||
              read.profile.isRestrictedView ||
              widget.profile?.isRestrictedView == true;
          final accounts = read.data.accounts;
          final baseCurrency = read.baseCurrency!;
          final ready = snapshot.connectionState == ConnectionState.done;
          final list = ListView(
            key: const ValueKey('accounts-overview-page'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context)!
                          .accountCount(accounts.length),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (_can('create') && read.profile.canWriteAccount('create'))
                    IconButton(
                      key: const ValueKey('account-create'),
                      tooltip: AppLocalizations.of(context)!.accountAdd,
                      onPressed: _opening || !ready
                          ? null
                          : () => _openEditor(read.profile),
                      icon: const Icon(Icons.add),
                    ),
                ],
              ),
              if (_writeError)
                Text(AppLocalizations.of(context)!.accountOpenEditorFailed),
              const SizedBox(height: 8),
              Text(AppLocalizations.of(context)!.accountCurrencyNotice),
              const SizedBox(height: 12),
              if (accounts.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(AppLocalizations.of(context)!.accountEmpty),
                ),
              for (final account in accounts)
                Card(
                  key: ValueKey('account-${account.id}'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        ListTile(
                          title: Text(account.name),
                          subtitle: Text(
                            [
                              if (account.platformName != null)
                                account.platformName!,
                              account.currency,
                            ].join(' · '),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: !ready
                              ? null
                              : restricted
                              ? () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (context) {
                                      final l10n = AppLocalizations.of(
                                        context,
                                      )!;
                                      return Scaffold(
                                        appBar: AppBar(
                                          title: Text(account.name),
                                        ),
                                        body: ListView(
                                          key: const ValueKey(
                                            'presentation-account-detail',
                                          ),
                                          padding: const EdgeInsets.all(16),
                                          children: [
                                            Text(account.currency),
                                            if (account.platformName != null)
                                              Text(account.platformName!),
                                            if (account.allocation != null)
                                              ListTile(
                                                title: Text(
                                                  l10n.accountPortfolioAllocation,
                                                ),
                                                trailing: Text(
                                                  _allocation(
                                                    context,
                                                    account.allocation,
                                                  ),
                                                ),
                                              ),
                                            for (final label in [
                                              l10n.accountCashBalance,
                                              l10n.accountHoldingsValue,
                                              l10n.financialDividends,
                                              l10n.financialInterest,
                                            ])
                                              ListTile(
                                                title: Text(label),
                                                trailing: const Text('••••••'),
                                              ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                )
                              : () => _openAccount(account, read.profile),
                        ),
                        const Divider(height: 1),
                        if (account.balance != null)
                          _metric(
                            AppLocalizations.of(context)!.accountCashBalance,
                            restricted
                                ? '••••••'
                                : _amount(
                                    context,
                                    account.balance,
                                    account.currency,
                                  ),
                            color: restricted
                                ? null
                                : accountBalanceColor(context, account.balance),
                          ),
                        if (account.value != null)
                          _metric(
                            AppLocalizations.of(context)!.accountHoldingsValue,
                            restricted
                                ? '••••••'
                                : _amount(context, account.value, baseCurrency),
                          ),
                        if (account.allocation != null)
                          _metric(
                            AppLocalizations.of(context)!
                                .accountPortfolioAllocation,
                            _allocation(context, account.allocation),
                          ),
                        if (account.activitiesCount != null)
                          _metric(
                            AppLocalizations.of(context)!.financialTransactions,
                            account.activitiesCount.toString(),
                          ),
                        if (account.dividends != null)
                          _metric(
                            AppLocalizations.of(context)!.financialDividends,
                            restricted
                                ? '••••••'
                                : _amount(
                                    context,
                                    account.dividends,
                                    baseCurrency,
                                  ),
                          ),
                        if (account.interest != null)
                          _metric(
                            AppLocalizations.of(context)!.financialInterest,
                            restricted
                                ? '••••••'
                                : _amount(
                                    context,
                                    account.interest,
                                    baseCurrency,
                                  ),
                          ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ),
            ],
          );

          return RefreshIndicator(
            key: const ValueKey('accounts-pull-refresh'),
            onRefresh: _refresh,
            child: list,
          );
        },
      ),
    );
    if (widget.embedded) {
      return body;
    }
    return Scaffold(appBar: header, body: body);
  }

  Widget _metric(String label, String value, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );
}
