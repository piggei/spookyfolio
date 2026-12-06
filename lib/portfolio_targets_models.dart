enum PortfolioTargetsStatus {
  notConfigured,
  configured,
  invalid,
  unsupportedVersion,
}

class PortfolioTargetProfile {
  PortfolioTargetProfile({
    required this.id,
    required this.name,
    required this.tolerance,
    required Map<String, double> allocations,
    this.presetId,
  }) : allocations = Map.unmodifiable(allocations);

  final String id;
  final String name;
  final String? presetId;
  final double tolerance;
  final Map<String, double> allocations;

  factory PortfolioTargetProfile.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final presetId = json['presetId'];
    final tolerance = json['tolerance'];
    final allocations = json['allocations'];

    if (id is! String ||
        id.trim().isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        (presetId != null && presetId is! String) ||
        tolerance is! num ||
        !tolerance.isFinite ||
        tolerance < 0 ||
        tolerance > 1 ||
        allocations is! Map<String, dynamic>) {
      throw const FormatException('Invalid portfolio target');
    }

    const classes = {
      'ALTERNATIVE_INVESTMENT',
      'COMMODITY',
      'EQUITY',
      'FIXED_INCOME',
      'LIQUIDITY',
      'REAL_ESTATE',
    };

    final values = <String, double>{};

    for (final entry in allocations.entries) {
      final value = entry.value;

      if (!classes.contains(entry.key) ||
          value is! num ||
          !value.isFinite ||
          value < 0 ||
          value > 1) {
        throw const FormatException('Invalid target allocation');
      }

      values[entry.key] = value.toDouble();
    }

    final total = classes.fold<double>(
      0,
      (sum, key) => sum + (values[key] ?? 0),
    );

    if ((total - 1).abs() >= 1e-8) {
      throw const FormatException('Invalid target allocation total');
    }

    return PortfolioTargetProfile(
      id: id,
      name: name,
      presetId: presetId as String?,
      tolerance: tolerance.toDouble(),
      allocations: values,
    );
  }

  bool sameConfiguration(PortfolioTargetProfile other) =>
      id == other.id &&
      name == other.name &&
      presetId == other.presetId &&
      tolerance == other.tolerance &&
      allocations.length == other.allocations.length &&
      allocations.entries.every(
        (entry) => other.allocations[entry.key] == entry.value,
      );
}

class PortfolioTargetsSettings {
  const PortfolioTargetsSettings._(this.status, {this.activeProfile});

  const PortfolioTargetsSettings.notConfigured()
    : this._(PortfolioTargetsStatus.notConfigured);

  final PortfolioTargetsStatus status;
  final PortfolioTargetProfile? activeProfile;

  factory PortfolioTargetsSettings.fromJson(Object? raw) {
    if (raw == null) {
      return const PortfolioTargetsSettings.notConfigured();
    }

    const invalid = PortfolioTargetsSettings._(PortfolioTargetsStatus.invalid);

    if (raw is! Map<String, dynamic>) return invalid;

    final version = raw['version'];

    if (version is! int) return invalid;

    if (version != 1) {
      return const PortfolioTargetsSettings._(
        PortfolioTargetsStatus.unsupportedVersion,
      );
    }

    final activeId = raw['activeProfileId'];
    final profiles = raw['profiles'];

    if (profiles is! List) return invalid;

    if (profiles.isEmpty && (activeId == null || activeId == '')) {
      return const PortfolioTargetsSettings.notConfigured();
    }

    if (activeId is! String || activeId.isEmpty) return invalid;

    final ids = <String>{};
    PortfolioTargetProfile? active;

    try {
      for (final item in profiles) {
        if (item is! Map<String, dynamic>) return invalid;

        final profile = PortfolioTargetProfile.fromJson(item);

        if (!ids.add(profile.id)) return invalid;

        if (profile.id == activeId) active = profile;
      }
    } on FormatException {
      return invalid;
    }

    if (active == null) return invalid;

    return PortfolioTargetsSettings._(
      PortfolioTargetsStatus.configured,
      activeProfile: active,
    );
  }

  bool sameConfiguration(PortfolioTargetsSettings other) {
    if (status != other.status) return false;

    final first = activeProfile;
    final second = other.activeProfile;

    if (first == null || second == null) {
      return first == null && second == null;
    }

    return first.sameConfiguration(second);
  }
}
