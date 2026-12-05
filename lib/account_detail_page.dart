import 'account_balance_color.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_feed.dart';
import 'account_editor_page.dart';
import 'account_review_page.dart';
import 'account_management_service.dart';
import 'account_write_models.dart';
import 'activity_session_lease.dart';
import 'account_financial_summary.dart';
import 'portfolio_client.dart';
import 'cash_page.dart';
import 'cash_service.dart';

class AccountDetailPage extends StatefulWidget {
  const AccountDetailPage({
    super.key,
    required this.account,
    required this.baseCurrency,
    required this.serverUrl,
    required this.jwt,
    this.client,
    this.profile,
    this.sessionLease,
    this.accountService,
    this.isContextValid,
    this.isGhostfolioNg = false,
    this.cashService,
    this.onCashChanged,
  });

  final bool isGhostfolioNg;
  final CashService? cashService;
  final VoidCallback? onCashChanged;
  final PortfolioAccount account;
  final String baseCurrency;
  final String serverUrl;
  final String jwt;
  final PortfolioClient? client;
  final GhostfolioProfile? profile;
  final ActivitySessionLease? sessionLease;
  final AccountManagementService? accountService;
  final bool Function()? isContextValid;

  @override
  State<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends State<AccountDetailPage> {
  late final PageController _pages;
  final _activityKey = GlobalKey<ActivityFeedState>();
  var _cashKey = GlobalKey<CashPageState>();

  late Future<PortfolioAccount> _account;
  Future<PortfolioAccountBalances>? _balances;
  Future<AccountFinancialSummary>? _financialSummary;

  int _section = 0;
  bool _writeReady = false, _writeBusy = false;
  String? _writeError;
  int _contextRevision = 0;
  PortfolioAccount? _catalogAccount;
  Future<PortfolioAccount>? _pendingOverview;
  Future<PortfolioAccount>? _gestureOverview;
  Future<PortfolioAccountBalances>? _pendingBalances;
  Future<PortfolioAccountBalances>? _gestureBalances;

  PortfolioClient get _api => widget.client ?? PortfolioClient();

  @override
  void initState() {
    super.initState();
    _pages = PageController();
    _catalogAccount = widget.account;
    widget.sessionLease?.addListener(_sessionChanged);
    _loadAccount();
  }

  @override
  void didUpdateWidget(covariant AccountDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.sessionLease, widget.sessionLease)) {
      oldWidget.sessionLease?.removeListener(_sessionChanged);
      widget.sessionLease?.addListener(_sessionChanged);
    }

    if (oldWidget.account.id != widget.account.id ||
        oldWidget.serverUrl != widget.serverUrl ||
        oldWidget.jwt != widget.jwt ||
        !identical(oldWidget.sessionLease, widget.sessionLease) ||
        oldWidget.profile?.id != widget.profile?.id) {
      _contextRevision++;
      _cashKey = GlobalKey<CashPageState>();
      _writeBusy = false;
      _writeError = null;
      _catalogAccount = widget.account;
      _pendingOverview = null;
      _gestureOverview = null;
      _pendingBalances = null;
      _gestureBalances = null;
      _loadAccount();
      _balances = null;
      _financialSummary = null;
      _section = 0;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) {
          _pages.jumpToPage(0);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.sessionLease?.removeListener(_sessionChanged);
    _pages.dispose();
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  bool _can(String operation) =>
      _writeReady &&
      widget.sessionLease?.isValid == true &&
      widget.profile?.canWriteAccount(operation) == true &&
      (widget.isContextValid?.call() ?? true);

  void _watchAccount(Future<PortfolioAccount> request) {
    final revision = _contextRevision;
    request.then<void>((value) {
      if (mounted &&
          revision == _contextRevision &&
          identical(_account, request) &&
          value.id == widget.account.id) {
        setState(() => _writeReady = true);
      }
    }, onError: (Object error, StackTrace stack) {});
  }

  Future<void> _openWrite({required bool delete}) async {
    final operation = delete ? 'delete' : 'update';
    if (!_can(operation) || _writeBusy) return;
    final lease = widget.sessionLease!;
    final revision = _contextRevision;
    final server = widget.serverUrl, jwt = widget.jwt, id = widget.account.id;
    bool current() =>
        mounted &&
        revision == _contextRevision &&
        lease.isValid &&
        identical(lease, widget.sessionLease) &&
        server == widget.serverUrl &&
        jwt == widget.jwt &&
        id == widget.account.id &&
        (widget.isContextValid?.call() ?? true);
    final service =
        widget.accountService ??
        AccountManagementService(reader: widget.client);
    setState(() {
      _writeBusy = true;
      _writeError = null;
    });
    try {
      final original = await service.load(
        serverUrl: server,
        jwt: jwt,
        accountId: id,
      );
      if (!mounted || !current() || !_can(operation)) return;
      final reviewKey = GlobalKey<AccountReviewPageState>();
      final result = await Navigator.of(context).push<AccountMutationResult>(
        AccountReviewRoute(
          result: () => reviewKey.currentState?.navigationResult,
          builder: (_) => delete
              ? AccountReviewPage(
                  key: reviewKey,
                  operation: 'delete',
                  serverUrl: server,
                  jwt: jwt,
                  sessionLease: lease,
                  service: service,
                  original: original,
                  isContextValid: current,
                  platformName:
                      original.platformName ??
                      (original.platformId == null
                          ? 'None'
                          : 'Existing platform'),
                )
              : AccountEditorPage(
                  serverUrl: server,
                  jwt: jwt,
                  sessionLease: lease,
                  service: service,
                  client: widget.client,
                  original: original,
                  baseCurrency: widget.baseCurrency,
                  isGhostfolioNg: widget.isGhostfolioNg,
                  canConfigureCash:
                      widget.profile?.canWriteAccount('update') == true &&
                      widget.profile!.scopes.contains('portfolio:read:values'),
                  cashService: widget.cashService,
                  isContextValid: current,
                ),
        ),
      );
      if (mounted && current() && result != null) {
        Navigator.of(context).pop(result);
      }
    } catch (_) {
      if (current()) {
        setState(
          () => _writeError =
              'Could not load the current account. Refresh and try again.',
        );
      }
    } finally {
      if (mounted && revision == _contextRevision) {
        setState(() => _writeBusy = false);
      }
    }
  }

  void _loadAccount() {
    _writeReady = false;
    _financialSummary = null;
    _account = _api.getAccountById(
      serverUrl: widget.serverUrl,
      jwt: widget.jwt,
      accountId: widget.account.id,
    );
    _watchAccount(_account);
  }

  void _loadBalances() {
    _balances = _api.getAccountBalances(
      serverUrl: widget.serverUrl,
      jwt: widget.jwt,
      accountId: widget.account.id,
    );
    // PageView can preload this future while another section is visible.
    // Keep an error listener without replacing the future used by its builder.
    _balances!.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
  }

  Future<void> _refreshOverview({bool gesture = false}) async {
    if (!mounted) return;
    var request = _pendingOverview;
    if (request == null) {
      final revision = _contextRevision;
      final api = _api;
      final server = widget.serverUrl;
      final jwt = widget.jwt;
      final id = widget.account.id;
      late Future<PortfolioAccount> next;
      next = () async {
        final values = await Future.wait<Object>([
          api.getAccountById(serverUrl: server, jwt: jwt, accountId: id),
          api.getAccountsCatalog(serverUrl: server, jwt: jwt),
          loadAccountFinancialSummary(
            client: api,
            serverUrl: server,
            jwt: jwt,
            accountId: id,
          ),
        ]);
        final account = values[0] as PortfolioAccount;
        if (account.id != id) {
          throw const FormatException('Account identity mismatch');
        }
        final catalog = values[1] as PortfolioAccountsCatalog;
        final matches = catalog.accounts.where((account) => account.id == id);
        if (matches.length != 1) {
          throw const FormatException('Account missing from catalog');
        }
        if (mounted &&
            revision == _contextRevision &&
            identical(_account, next)) {
          _catalogAccount = matches.single;
          _financialSummary = Future.value(
            values[2] as AccountFinancialSummary,
          );
        }
        return account;
      }();
      request = next;
      setState(() {
        _account = next;
        _writeReady = false;
        _watchAccount(next);
        _pendingOverview = next;
        _gestureOverview = gesture ? next : null;
      });
    }
    try {
      await request;
    } catch (_) {
      // The FutureBuilder displays errors; never publish partial enrichment.
    } finally {
      if (mounted && identical(_pendingOverview, request)) {
        setState(() {
          _pendingOverview = null;
          _gestureOverview = null;
        });
      }
    }
  }

  Future<void> _refreshBalances({bool gesture = false}) async {
    if (!mounted) return;
    var request = _pendingBalances;
    if (request == null) {
      setState(() {
        _loadBalances();
        request = _balances!;
        _pendingBalances = request;
        _gestureBalances = gesture ? request : null;
      });
    }
    try {
      await request;
    } catch (_) {
      // The FutureBuilder displays the request error.
    } finally {
      if (mounted && identical(_pendingBalances, request)) {
        setState(() {
          _pendingBalances = null;
          _gestureBalances = null;
        });
      }
    }
  }

  void _refresh() {
    if (_section == 0) {
      _refreshOverview();
    } else if (_section == 1) {
      _refreshBalances();
    } else if (_section == 3) {
      _cashKey.currentState?.refresh();
    } else {
      _activityKey.currentState?.refresh();
    }
  }

  void _selectSection(int index) {
    if (!_pages.hasClients) return;
    _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  void _onPageChanged(int index) {
    if (index == 1 && _balances == null) {
      _loadBalances();
    }
    setState(() => _section = index);
  }

  String _money(double? value, String currency) {
    if (value == null) return 'Not available';
    return '${value.toStringAsFixed(2)}'
        '${currency.isEmpty ? '' : ' $currency'}';
  }

  String _percent(double? value) {
    if (value == null) return 'Not available';
    return '${(value * 100).toStringAsFixed(2)}%';
  }

  String _date(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Widget _metric(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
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

  Widget _overview() {
    return FutureBuilder<PortfolioAccount>(
      future: _account,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            !(identical(_gestureOverview, _account) && snapshot.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return _errorPage(
            'Could not load account details.',
            () => _refreshOverview(),
          );
        }

        final account = snapshot.requireData;

        if (account.id != widget.account.id) {
          return _errorPage(
            'Account details do not match the selected account.',
            () => _refreshOverview(),
          );
        }

        _financialSummary ??= loadAccountFinancialSummary(
          client: _api,
          serverUrl: widget.serverUrl,
          jwt: widget.jwt,
          accountId: account.id,
        );
        return RefreshIndicator(
          key: const ValueKey('account-overview-pull-refresh'),
          onRefresh: () => _refreshOverview(gesture: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            key: const ValueKey('account-detail-overview'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(
                account.name,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (account.platformName != null) Text(account.platformName!),
              const SizedBox(height: 16),
              Text(
                'Account details',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              _metric('Currency', account.currency),
              if (account.balance != null)
                _metric(
                  'Cash balance',
                  _money(account.balance, account.currency),
                  color: accountBalanceColor(context, account.balance),
                ),
              if (account.value != null)
                _metric(
                  'Holdings value',
                  _money(account.value, widget.baseCurrency),
                ),
              if ((_catalogAccount?.allocation ?? account.allocation) != null)
                _metric(
                  'Portfolio allocation',
                  _percent(_catalogAccount?.allocation ?? account.allocation),
                ),
              if (account.activitiesCount != null)
                _metric('Transactions', account.activitiesCount.toString()),
              FutureBuilder<AccountFinancialSummary>(
                future: _financialSummary,
                builder: (context, summarySnapshot) {
                  final summary = summarySnapshot.data;
                  final taxesReconciled =
                      account.dividends != null &&
                      summary?.dividendTaxes != null &&
                      summary?.dividendGross != null &&
                      dividendsReconcile(
                        account.dividends!,
                        summary!.dividendGross!,
                      );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (summary?.tradingFees != null) ...[
                        const Divider(height: 24),
                        Text(
                          'Fees paid',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _metric(
                          'Trading fees',
                          _money(summary!.tradingFees, widget.baseCurrency),
                        ),
                      ],
                      if (account.interest != null) ...[
                        const Divider(height: 24),
                        Text(
                          'Interest',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _metric(
                          'Interest received',
                          _money(account.interest, widget.baseCurrency),
                        ),
                      ],
                      if (account.dividends != null) ...[
                        const Divider(height: 24),
                        Text(
                          'Dividends',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _metric(
                          'Gross dividends',
                          _money(account.dividends, widget.baseCurrency),
                        ),
                        if (taxesReconciled) ...[
                          _metric(
                            'Of which taxes',
                            _money(summary.dividendTaxes, widget.baseCurrency),
                          ),
                          _metric(
                            'Net dividends',
                            _money(
                              account.dividends! - summary.dividendTaxes!,
                              widget.baseCurrency,
                            ),
                          ),
                        ],
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'Cash balance is shown in the account currency. '
                'Holdings value and dividends are shown in the '
                'portfolio base currency.',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _balancesPage() {
    final future = _balances;

    if (future == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return FutureBuilder<PortfolioAccountBalances>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            !(identical(_gestureBalances, _balances) && snapshot.hasData)) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return _errorPage(
            'Could not load account balance history.',
            () => _refreshBalances(),
          );
        }

        final balances = [...snapshot.requireData.balances]
          ..sort((a, b) => b.date.compareTo(a.date));

        return RefreshIndicator(
          key: const ValueKey('account-balances-pull-refresh'),
          onRefresh: () => _refreshBalances(gesture: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            key: const ValueKey('account-detail-balances'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(
                'Daily Balances (${balances.length})',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                (_catalogAccount?.cashManagement ??
                            widget.account.cashManagement) !=
                        null
                    ? 'Daily projections generated by Cash Movements. Change a balance through a reviewed reconciliation.'
                    : 'Recorded daily account balances, not individual cash movements. Missing dates are not filled in by the client.',
              ),
              const SizedBox(height: 12),
              if (balances.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No recorded balances.'),
                ),
              for (final balance in balances)
                Card(
                  key: ValueKey('balance-${balance.id}'),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _date(balance.date),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        _metric(
                          'Balance',
                          _money(balance.value, widget.account.currency),
                          color: accountBalanceColor(context, balance.value),
                        ),
                        if (widget.baseCurrency.isNotEmpty)
                          _metric(
                            'Base currency value',
                            _money(
                              balance.valueInBaseCurrency,
                              widget.baseCurrency,
                            ),
                            color: accountBalanceColor(
                              context,
                              balance.valueInBaseCurrency,
                            ),
                          ),
                        if (balance.comment != null &&
                            balance.comment!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(balance.comment!),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _errorPage(String message, VoidCallback retry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 40),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: retry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.account.name),
        actions: [
          if (_section == 0 && _can('update'))
            IconButton(
              key: const ValueKey('account-detail-edit'),
              tooltip: 'Edit account',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _writeBusy ? null : () => _openWrite(delete: false),
            ),
          if (_section == 0 && _can('delete'))
            IconButton(
              key: const ValueKey('account-detail-delete'),
              tooltip: 'Delete account',
              icon: const Icon(Icons.delete_outline),
              onPressed: _writeBusy ? null : () => _openWrite(delete: true),
            ),
          IconButton(
            tooltip: 'Refresh account section',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_writeBusy) const LinearProgressIndicator(),
            if (_writeError != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_writeError!),
              ),
            Expanded(
              child: PageView(
                key: const ValueKey('account-detail-pages'),
                controller: _pages,
                onPageChanged: _onPageChanged,
                children: [
                  _overview(),
                  _balancesPage(),
                  _AccountActivityKeepAlive(
                    child: ActivityFeed(
                      key: _activityKey,
                      baseCurrency: widget.baseCurrency,
                      serverUrl: widget.serverUrl,
                      jwt: widget.jwt,
                      accountId: widget.account.id,
                      active: _section == 2,
                      client: widget.client,
                    ),
                  ),
                  if (widget.isGhostfolioNg &&
                      widget.sessionLease != null &&
                      widget.profile != null)
                    CashPage(
                      key: _cashKey,
                      serverUrl: widget.serverUrl,
                      jwt: widget.jwt,
                      accountId: widget.account.id,
                      baseCurrency: widget.baseCurrency,
                      lease: widget.sessionLease!,
                      profile: widget.profile!,
                      service:
                          widget.cashService ??
                          CashService(reader: widget.client),
                      isContextValid: () =>
                          mounted && (widget.isContextValid?.call() ?? true),
                      onChanged: () {
                        if (mounted) {
                          setState(() {
                            _contextRevision++;
                            _pendingOverview = null;
                            _gestureOverview = null;
                            _pendingBalances = null;
                            _gestureBalances = null;
                            _balances = null;
                            _financialSummary = null;
                          });
                          _refreshOverview();
                          widget.onCashChanged?.call();
                        }
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: _selectSection,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            label: 'Overview',
          ),
          const NavigationDestination(
            icon: Icon(Icons.history),
            label: 'Balances',
          ),
          const NavigationDestination(
            icon: Icon(Icons.swap_horiz),
            label: 'Activity',
          ),
          if (widget.isGhostfolioNg &&
              widget.sessionLease != null &&
              widget.profile != null)
            const NavigationDestination(
              icon: Icon(Icons.account_balance_outlined),
              label: 'Cash',
            ),
        ],
      ),
    );
  }
}

class _AccountActivityKeepAlive extends StatefulWidget {
  const _AccountActivityKeepAlive({required this.child});

  final Widget child;

  @override
  State<_AccountActivityKeepAlive> createState() =>
      _AccountActivityKeepAliveState();
}

class _AccountActivityKeepAliveState extends State<_AccountActivityKeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
