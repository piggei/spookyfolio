import 'activity_data_changes.dart';
import 'display_format.dart';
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
    this.refreshRevision = 0,
    this.loadCatalog,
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
  final int refreshRevision;
  final Future<PortfolioAccountsCatalog> Function()? loadCatalog;
  final GhostfolioProfile? profile;
  final ActivitySessionLease? sessionLease;
  final AccountManagementService? accountService;
  final void Function(AccountMutationResult)? onAccountChanged;

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage>
    with ActivityDataObserver<AccountsPage> {
  late Future<PortfolioAccountsCatalog> _catalog;
  int _contextRevision = 0;
  bool _opening = false;
  String? _writeError;

  bool _can(String op) =>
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
    _reload();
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
      _writeError = null;
    }

    if (oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        !identical(oldWidget.sessionLease, widget.sessionLease) ||
        oldWidget.profile?.id != widget.profile?.id ||
        oldWidget.refreshRevision != widget.refreshRevision) {
      _reload();
    }
  }

  @override
  void activityDataInvalidated() => _reload();

  void _reload() {
    _catalog =
        widget.loadCatalog?.call() ??
        (widget.client ?? PortfolioClient()).getAccountsCatalog(
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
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

  Future<void> _openEditor() async {
    if (!_can('create') || _opening) return;
    final revision = _contextRevision;
    final lease = widget.sessionLease!;
    final server = widget.serverUrl, jwt = widget.jwt;
    final service =
        widget.accountService ??
        AccountManagementService(reader: widget.client);
    setState(() {
      _opening = true;
      _writeError = null;
    });
    try {
      final result = await Navigator.of(context).push<AccountMutationResult>(
        MaterialPageRoute(
          builder: (_) => AccountEditorPage(
            serverUrl: server,
            jwt: jwt,
            sessionLease: lease,
            service: service,
            client: widget.client,
            baseCurrency: widget.baseCurrency,
            isGhostfolioNg: widget.isGhostfolioNg,
            canConfigureCash:
                widget.profile?.canWriteAccount('update') == true &&
                widget.profile!.scopes.contains('portfolio:read:values'),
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
        setState(() => _writeError = 'Could not open the account editor.');
      }
    } finally {
      if (mounted && revision == _contextRevision) {
        setState(() => _opening = false);
      }
    }
  }

  Future<void> _openAccount(PortfolioAccount account) async {
    final revision = _contextRevision;
    final lease = widget.sessionLease;
    final server = widget.serverUrl, jwt = widget.jwt;
    final result = await Navigator.of(context).push<AccountMutationResult>(
      MaterialPageRoute(
        builder: (_) => AccountDetailPage(
          account: account,
          baseCurrency: widget.baseCurrency,
          serverUrl: server,
          jwt: jwt,
          client: widget.client,
          profile: widget.profile,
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
      title: const Text('Accounts'),
      actions: [
        IconButton(
          tooltip: 'Refresh accounts',
          onPressed: () => setState(_reload),
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
    final body = SafeArea(
      child: FutureBuilder<PortfolioAccountsCatalog>(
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
                      const Text('Could not load accounts.'),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => setState(_reload),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return const Center(child: CircularProgressIndicator());
          }
          final accounts = snapshot.requireData.accounts;
          final list = ListView(
            key: const ValueKey('accounts-overview-page'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Accounts (${accounts.length})',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (_can('create'))
                    IconButton(
                      key: const ValueKey('account-create'),
                      tooltip: 'Add account',
                      onPressed: _opening ? null : _openEditor,
                      icon: const Icon(Icons.add),
                    ),
                ],
              ),
              if (_writeError != null) Text(_writeError!),
              const SizedBox(height: 8),
              const Text('Amounts are reported in their indicated currencies.'),
              const SizedBox(height: 12),
              if (accounts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No accounts found.'),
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
                          onTap: () => _openAccount(account),
                        ),
                        const Divider(height: 1),
                        if (account.balance != null)
                          _metric(
                            'Cash balance',
                            _amount(context, account.balance, account.currency),
                            color: accountBalanceColor(
                              context,
                              account.balance,
                            ),
                          ),
                        if (account.value != null)
                          _metric(
                            'Holdings value',
                            _amount(
                              context,
                              account.value,
                              widget.baseCurrency,
                            ),
                          ),
                        if (account.allocation != null)
                          _metric(
                            'Portfolio allocation',
                            _allocation(context, account.allocation),
                          ),
                        if (account.activitiesCount != null)
                          _metric(
                            'Transactions',
                            account.activitiesCount.toString(),
                          ),
                        if (account.dividends != null)
                          _metric(
                            'Dividends',
                            _amount(
                              context,
                              account.dividends,
                              widget.baseCurrency,
                            ),
                          ),
                        if (account.interest != null)
                          _metric(
                            'Interest',
                            _amount(
                              context,
                              account.interest,
                              widget.baseCurrency,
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
