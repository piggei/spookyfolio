import 'financial_read_context.dart';
import 'portfolio_client.dart';
import 'portfolio_targets_calculator.dart';
import 'portfolio_targets_models.dart';

enum PortfolioTargetsReadStatus {
  ready,
  restricted,
  notConfigured,
  invalidConfiguration,
  unsupportedVersion,
  valuationError,
}

class PortfolioTargetsData {
  const PortfolioTargetsData({
    required this.status,
    this.target,
    this.result,
    this.accountId,
    this.accounts = const [],
  });

  final PortfolioTargetsReadStatus status;
  final PortfolioTargetProfile? target;
  final TargetAllocationResult? result;
  final String? accountId;
  final List<PortfolioAccount> accounts;
}

bool sameTargetsContext(GhostfolioProfile first, GhostfolioProfile second) =>
    first.canReadTargetValues == second.canReadTargetValues &&
    first.canReadTargetAccounts == second.canReadTargetAccounts &&
    first.portfolioTargets.sameConfiguration(second.portfolioTargets);

class PortfolioTargetsService {
  const PortfolioTargetsService(this.client);

  final PortfolioClient client;

  Future<FinancialRead<PortfolioTargetsData>> load({
    required String serverUrl,
    required String jwt,
    String? accountId,
    void Function()? ensureCurrent,
    void Function(GhostfolioProfile profile)? onProfileObserved,
  }) => readFinancialContext(
    readProfile: () async {
      ensureCurrent?.call();
      final profile = await client.getProfile(serverUrl: serverUrl, jwt: jwt);
      ensureCurrent?.call();
      return profile;
    },
    sameAdditionalContext: sameTargetsContext,
    onProfileObserved: onProfileObserved,
    readData: (profile) async {
      ensureCurrent?.call();

      if (!profile.canReadTargetValues) {
        return const PortfolioTargetsData(
          status: PortfolioTargetsReadStatus.restricted,
        );
      }

      final settings = profile.portfolioTargets;

      switch (settings.status) {
        case PortfolioTargetsStatus.notConfigured:
          return const PortfolioTargetsData(
            status: PortfolioTargetsReadStatus.notConfigured,
          );
        case PortfolioTargetsStatus.invalid:
          return const PortfolioTargetsData(
            status: PortfolioTargetsReadStatus.invalidConfiguration,
          );
        case PortfolioTargetsStatus.unsupportedVersion:
          return const PortfolioTargetsData(
            status: PortfolioTargetsReadStatus.unsupportedVersion,
          );
        case PortfolioTargetsStatus.configured:
          break;
      }

      final target = settings.activeProfile!;

      final accounts = profile.canReadTargetAccounts
          ? List<PortfolioAccount>.unmodifiable(
              (await client.getAccountsCatalog(
                serverUrl: serverUrl,
                jwt: jwt,
              )).accounts.where((account) => !account.excludedFromAnalysis),
            )
          : const <PortfolioAccount>[];

      ensureCurrent?.call();

      final selectedAccount = accounts.any((account) => account.id == accountId)
          ? accountId
          : null;

      final snapshot = selectedAccount == null
          ? await client.getDetails(serverUrl: serverUrl, jwt: jwt)
          : await client.getDetailsForAccount(
              serverUrl: serverUrl,
              jwt: jwt,
              accountId: selectedAccount,
            );

      ensureCurrent?.call();

      final result = calculatePortfolioTargets(
        details: snapshot,
        targets: target.allocations,
        tolerance: target.tolerance,
      );

      if (snapshot.hasError &&
          result.status != TargetAllocationStatus.unsupported) {
        return PortfolioTargetsData(
          status: PortfolioTargetsReadStatus.valuationError,
          target: target,
          accountId: selectedAccount,
          accounts: accounts,
        );
      }

      return PortfolioTargetsData(
        status: PortfolioTargetsReadStatus.ready,
        target: target,
        result: result,
        accountId: selectedAccount,
        accounts: accounts,
      );
    },
  );
}
