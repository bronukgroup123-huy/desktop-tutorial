import 'json.dart';

/// Наступний крок онбордингу — вирішує сервер (`GET /v1-me` → onboarding.next_step).
enum OnboardingStep {
  selectRegion('select_region'),
  acceptTerms('accept_terms'),

  /// Після входу через Google / Apple — ім'я й нік (ADR-021 §21.2.1).
  profile('profile'),
  done('done'),

  /// Невідомий новий крок із сервера — клієнт показує онбординг, а не пропускає його.
  unknown('');

  const OnboardingStep(this.wire);
  final String wire;

  static OnboardingStep parse(String value) =>
      values.firstWhere((s) => s.wire == value && s != unknown, orElse: () => unknown);
}

class HomeRegion {
  const HomeRegion({required this.id, required this.slug, required this.name});

  factory HomeRegion.fromJson(Map<String, dynamic> json) => HomeRegion(
        id: req<int>(json, 'id'),
        slug: req<String>(json, 'slug'),
        name: req<String>(json, 'name'),
      );

  /// Лише для локального кешу. На сервер завжди відправляємо [slug].
  final int id;
  final String slug;
  final String name;
}

class Onboarding {
  const Onboarding({
    required this.regionDone,
    required this.termsDone,
    required this.termsVersion,
    required this.nextStep,
    required this.nextStepLabel,
  });

  factory Onboarding.fromJson(Map<String, dynamic> json) => Onboarding(
        regionDone: req<bool>(json, 'region_done'),
        termsDone: req<bool>(json, 'terms_done'),
        termsVersion: req<String>(json, 'terms_version'),
        nextStep: OnboardingStep.parse(req<String>(json, 'next_step')),
        nextStepLabel: req<String>(json, 'next_step_label'),
      );

  final bool regionDone;
  final bool termsDone;

  /// Версію умов відправляємо назад у `PATCH /v1-me { accept_terms_version }`.
  final String termsVersion;
  final OnboardingStep nextStep;
  final String nextStepLabel;

  bool get isComplete => nextStep == OnboardingStep.done;
}

/// Аватар (ADR-021 §21.7, PO 2026-11-21): готова картинка зі списку (`kind: preset`, [id]),
/// `assets/avatars/<id>.webp`. Старі значення (наліпки, стандартні гриби) — перший «Мандрівник».
class Avatar {
  const Avatar({this.kind = 'preset', this.id = defaultId});

  static const defaultId = 'traveler_01';

  factory Avatar.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    return json['kind'] == 'preset' && id is String && id != 'default' ? Avatar(id: id) : const Avatar();
  }

  final String kind;
  final String id;

  String get asset => 'assets/avatars/$id.webp';

  Map<String, dynamic> toJson() => {'kind': kind, 'id': id};
}

/// Рівень за рейтингом (ADR-013) — підписи з сервера.
class Level {
  const Level({required this.id, required this.label, required this.from, required this.to, required this.nextLabel, required this.progressLabel});

  factory Level.fromJson(Map<String, dynamic> json) => Level(
        id: req<String>(json, 'id'),
        label: req<String>(json, 'label'),
        from: req<num>(json, 'from').toInt(),
        to: opt<num>(json, 'to')?.toInt(),
        nextLabel: opt<String>(json, 'next_label'),
        progressLabel: req<String>(json, 'progress_label'),
      );

  final String id;
  final String label;
  final int from;
  final int? to;
  final String? nextLabel;
  final String progressLabel;

  /// Частка шляху до наступного рівня, 0…1.
  double progress(int rating) => to == null ? 1 : ((rating - from) / (to! + 1 - from)).clamp(0.0, 1.0);
}

class RegionChange {
  const RegionChange({required this.allowed, required this.reasonLabel});

  factory RegionChange.fromJson(Map<String, dynamic> json) => RegionChange(
        allowed: req<bool>(json, 'allowed'),
        reasonLabel: req<String>(json, 'reason_label'),
      );

  final bool allowed;
  final String reasonLabel;
}

/// Профіль із `GET/PATCH /v1-me`.
class Me {
  const Me({
    required this.id,
    required this.name,
    this.handle,
    this.avatar = const Avatar(),
    this.level,
    this.handleChange,
    required this.rating,
    required this.totalVerifiedPicks,
    required this.homeRegion,
    this.extraRegion,
    this.extraRegionActive = false,
    required this.createdAt,
    required this.isGuest,
    this.isPro = false,
    this.fromCache = false,
    this.features = const [],
    required this.onboarding,
    required this.regionChange,
    this.picks,
    this.equipped = const {},
  });

  factory Me.fromJson(Map<String, dynamic> json, {bool fromCache = false}) {
    final region = opt<Map<String, dynamic>>(json, 'home_region');
    final extra = opt<Map<String, dynamic>>(json, 'extra_region');
    final guest = req<bool>(json, 'is_guest');
    // Older API responses/cache have neither field. They never imply a Pro grant.
    final pro = !guest && (opt<bool>(json, 'is_pro') ?? false);
    final serverFeatures = opt<List<dynamic>>(json, 'features');
    return Me(
      id: req<String>(json, 'id'),
      name: opt<String>(json, 'name'),
      handle: opt<String>(json, 'handle'),
      avatar: opt<Map<String, dynamic>>(json, 'avatar') == null ? const Avatar() : Avatar.fromJson(opt<Map<String, dynamic>>(json, 'avatar')!),
      level: opt<Map<String, dynamic>>(json, 'level') == null ? null : Level.fromJson(opt<Map<String, dynamic>>(json, 'level')!),
      handleChange: opt<Map<String, dynamic>>(json, 'handle_change') == null ? null : RegionChange.fromJson(opt<Map<String, dynamic>>(json, 'handle_change')!),
      rating: req<num>(json, 'rating').toInt(),
      totalVerifiedPicks: req<num>(json, 'total_verified_picks').toInt(),
      homeRegion: region == null ? null : HomeRegion.fromJson(region),
      extraRegion: extra == null ? null : HomeRegion.fromJson(extra),
      extraRegionActive: pro && (opt<bool>(json, 'extra_region_active') ?? false),
      createdAt: DateTime.parse(req<String>(json, 'created_at')),
      isGuest: guest,
      isPro: pro,
      fromCache: fromCache,
      features: pro
          ? List<String>.unmodifiable((serverFeatures ?? const []).whereType<String>())
          : const [],
      onboarding: Onboarding.fromJson(req<Map<String, dynamic>>(json, 'onboarding')),
      regionChange: RegionChange.fromJson(req<Map<String, dynamic>>(json, 'region_change')),
      picks: opt<Map<String, dynamic>>(json, 'picks') == null ? null : PickPermissions.fromJson(opt<Map<String, dynamic>>(json, 'picks')!),
      equipped: {
        for (final e in (opt<Map<String, dynamic>>(json, 'equipped') ?? const {}).entries)
          if (e.value is String) e.key: e.value as String,
      },
    );
  }

  final String id;
  final String? name;

  /// Нік без «@» (`Олена_лісова`); у гостя — немає.
  final String? handle;
  final Avatar avatar;
  final Level? level;

  /// Чи можна змінити нік зараз (раз на 30 днів).
  final RegionChange? handleChange;
  final int rating;
  final int totalVerifiedPicks;
  final HomeRegion? homeRegion;
  final HomeRegion? extraRegion;
  final bool extraRegionActive;

  String? slugForRegion(int? id) {
    if (id == null || homeRegion?.id == id) return homeRegion?.slug;
    return extraRegion?.id == id ? extraRegion?.slug : null;
  }
  Set<String> get retainedRegionSlugs => {if (homeRegion != null) homeRegion!.slug, if (extraRegion != null) extraRegion!.slug};
  final DateTime createdAt;

  /// Гість (ADR-001, Anonymous Sign-In).
  final bool isGuest;

  /// Server-provided display state; never authorizes a server operation.
  final bool isPro;

  /// Local provenance, not a wire field. A saved profile is not fresh proof of Pro.
  final bool fromCache;
  bool get showProBadge => !isGuest && isPro && !fromCache && features.contains('badge_premium');
  final List<String> features;
  final Onboarding onboarding;
  final RegionChange regionChange;

  /// Чи можна зараз створити точку — вирішує сервер (PROD-001b); `null` — невідомо (тоді вирішить
  /// відповідь на створення).
  final PickPermissions? picks;

  /// Вибране в магазині (B9.6): `profile_bg`, `trophy_shelf`, `pick_marker`, `share_card` → id товару.
  final Map<String, String> equipped;
}

/// Дозволи на тук-тук із сервера (ADR-019 §19.10, ADR-018 §18.2): клієнт лише показує.
class PickPermissions {
  const PickPermissions({required this.publicAllowed, this.publicHint, required this.privateAllowed, this.privateHint});

  factory PickPermissions.fromJson(Map<String, dynamic> json) => PickPermissions(
        publicAllowed: opt<bool>(json, 'public_allowed') ?? false,
        publicHint: opt<String>(json, 'public_hint_label'),
        privateAllowed: opt<bool>(json, 'private_allowed') ?? true,
        privateHint: opt<String>(json, 'private_hint_label'),
      );

  final bool publicAllowed;
  final String? publicHint;
  final bool privateAllowed;
  final String? privateHint;
}
