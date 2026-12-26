import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Consent Management Platform (CMP) Service
/// Handles user consent for personalized ads and data collection
/// Uses the integrated UMP SDK from google_mobile_ads package
class ConsentService {
  static final ConsentService _instance = ConsentService._internal();
  factory ConsentService() => _instance;
  ConsentService._internal();

  bool _isInitialized = false;

  // Completes when initialize() finishes (successfully or not). Ad requests
  // made before then wait for it instead of being refused, since the SDK is
  // now initialized after the first frame rather than before runApp.
  final Completer<void> _ready = Completer<void>();
  Future<void>? _initFuture;
  bool _canRequestAds = false;
  bool _isPrivacyOptionsRequired = false;

  // The UMP SDK does not keep "ads allowed" between launches for users
  // outside consent regions (measured: canRequestAds() is false at every
  // startup until the network refresh completes, 1.5-6 s). We remember the
  // last refreshed answer ourselves so ads can start loading immediately;
  // the refresh still runs and can revoke it.
  final _box = GetStorage();
  static const _rememberedKey = 'ads_consent_allowed';
  bool _consentInfoUpdated = false;

  /// Notifies listeners (e.g. banner widgets) when ads become allowed, for
  /// example after the user answers the consent form.
  final ValueNotifier<bool> canRequestAdsNotifier = ValueNotifier(false);

  void _setCanRequestAds(bool value) {
    _canRequestAds = value;
    canRequestAdsNotifier.value = value;
  }

  /// Getter for initialization status
  bool get isInitialized => _isInitialized;

  /// Getter for ads consent status
  bool get canRequestAds => _canRequestAds;

  /// Getter for privacy options requirement
  bool get isPrivacyOptionsRequired => _isPrivacyOptionsRequired;

  /// Initialize the consent service
  /// This should be called early in the app lifecycle
  Future<void> initialize() => _initFuture ??= _initialize();

  /// How long ad requests wait for mediation adapters (Unity, Meta) to
  /// finish initializing. AdMob itself serves immediately; an adapter that
  /// is not ready yet simply skips the first requests.
  static const _maxAdapterWait = Duration(milliseconds: 1500);

  Future<void> _initialize() async {
    try {
      debugPrint("🔒 ConsentService - Starting initialization...");

      // Consent stored from a previous session is available instantly.
      final fromSdk = await ConsentInformation.instance.canRequestAds();
      final remembered = _box.read<bool>(_rememberedKey) ?? false;
      _setCanRequestAds(fromSdk || remembered);
      debugPrint(
        "🔒 ConsentService - Ads allowed at startup: $_canRequestAds "
        "(sdk: $fromSdk, remembered: $remembered)",
      );

      // Start the SDK and the consent refresh IN PARALLEL (they used to run
      // one after the other).
      final sdkReady = MobileAds.instance.initialize();
      final consentUpdated = _requestConsentInfoUpdate().timeout(
        const Duration(seconds: 10),
        onTimeout: () =>
            debugPrint("🔒 ConsentService - Consent info update timed out"),
      );

      // Don't hold ads hostage to slow mediation adapters.
      await Future.any([
        sdkReady.then((_) {}),
        Future<void>.delayed(_maxAdapterWait),
      ]);

      if (_canRequestAds) {
        // Returning user with stored consent: ads may load right now.
        _markReady();
      }

      await consentUpdated;
      _markReady();
      debugPrint("🔒 ConsentService - Initialization completed");
    } catch (e) {
      debugPrint("🔒 ConsentService - Initialization failed: $e");
    } finally {
      if (!_ready.isCompleted) _ready.complete();
    }
  }

  void _markReady() {
    _isInitialized = true;
    if (!_ready.isCompleted) _ready.complete();
  }

  /// Completes as soon as ads may be requested (or initialization ended).
  Future<void> get ready => _ready.future;

  /// Request consent information update
  Future<void> _requestConsentInfoUpdate() async {
    try {
      debugPrint("🔒 ConsentService - Requesting consent info update...");

      // Create consent request parameters with debug settings for testing
      final params = _createConsentRequestParameters();

      final done = Completer<void>();

      // Request consent information update
      ConsentInformation.instance.requestConsentInfoUpdate(
        params,
        () async {
          debugPrint("🔒 ConsentService - Consent info updated successfully");
          _consentInfoUpdated = true;
          // Don't block on the consent form itself (the user may take a
          // while); banners listen to canRequestAdsNotifier instead.
          unawaited(_handleConsentInfoUpdate());
          await _refreshCanRequestAds();
          if (!done.isCompleted) done.complete();
        },
        (FormError error) {
          debugPrint(
            "🔒 ConsentService - Error updating consent info: ${error.message}",
          );
          _handleConsentError(error);
          if (!done.isCompleted) done.complete();
        },
      );
      await done.future;
    } catch (e) {
      debugPrint("🔒 ConsentService - Error updating consent info: $e");
      _handleConsentError(e);
    }
  }

  /// Create consent request parameters with optional debug settings
  ConsentRequestParameters _createConsentRequestParameters() {
    final params = ConsentRequestParameters();

    // Add debug settings for testing (only in debug mode)
    //   if (kDebugMode) {
    //     debugPrint("🔒 ConsentService - Adding debug settings for testing...");
    //     final debugSettings = ConsentDebugSettings(
    //       debugGeography: DebugGeography.debugGeographyRegulatedUsState,
    //       testIdentifiers: [
    //         '253128ab-6100-4b36-927f-71346f33fb6b',
    //       ],
    //     );
    //   params.consentDebugSettings = debugSettings;
    // }

    return params;
  }

  /// Handle consent information update
  Future<void> _handleConsentInfoUpdate() async {
    try {
      // Check if we can request ads
      await _refreshCanRequestAds();
      debugPrint("🔒 ConsentService - Can request ads: $_canRequestAds");

      // Check if privacy options are required
      final privacyOptionsStatus = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      _isPrivacyOptionsRequired =
          privacyOptionsStatus == PrivacyOptionsRequirementStatus.required;
      debugPrint(
        "🔒 ConsentService - Privacy options required: $_isPrivacyOptionsRequired",
      );

      // Load and show consent form if required
      await _loadAndShowConsentForm();
    } catch (e) {
      debugPrint("🔒 ConsentService - Error handling consent update: $e");
    }
  }

  /// Load and show consent form if required
  Future<void> _loadAndShowConsentForm() async {
    try {
      await ConsentForm.loadAndShowConsentFormIfRequired((loadAndShowError) {
        if (loadAndShowError != null) {
          debugPrint(
            "🔒 ConsentService - Consent gathering failed: ${loadAndShowError.message}",
          );
          _handleConsentError(loadAndShowError);
        } else {
          debugPrint("🔒 ConsentService - Consent gathering completed");
          _updateConsentStatus();
        }
      });
    } catch (e) {
      debugPrint("🔒 ConsentService - Error loading consent form: $e");
    }
  }

  /// Update consent status after form completion
  Future<void> _updateConsentStatus() async {
    try {
      await _refreshCanRequestAds();
      final privacyOptionsStatus = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      _isPrivacyOptionsRequired =
          privacyOptionsStatus == PrivacyOptionsRequirementStatus.required;

      debugPrint(
        "🔒 ConsentService - Updated status - Can request ads: $_canRequestAds, Privacy options required: $_isPrivacyOptionsRequired",
      );
    } catch (e) {
      debugPrint("🔒 ConsentService - Error updating consent status: $e");
    }
  }

  Future<void> _refreshCanRequestAds() async {
    // Before this session's refresh the SDK answers "no" even for users who
    // are allowed; keep the remembered startup value until then.
    if (!_consentInfoUpdated) return;
    try {
      final allowed = await ConsentInformation.instance.canRequestAds();
      _setCanRequestAds(allowed);
      _box.write(_rememberedKey, allowed);
    } catch (e) {
      debugPrint("🔒 ConsentService - Error reading canRequestAds: $e");
    }
  }

  /// Handle consent errors
  void _handleConsentError(dynamic error) {
    debugPrint("🔒 ConsentService - Consent error: $error");
    // Keep whatever the SDK has stored (consent from a previous session
    // still allows ads); only an explicit "no" blocks them.
    _refreshCanRequestAds();
  }

  /// Show privacy options form
  /// Call this when user wants to modify their privacy settings
  Future<void> showPrivacyOptionsForm() async {
    if (!_isInitialized) {
      debugPrint(
        "🔒 ConsentService - Not initialized, cannot show privacy options",
      );
      return;
    }

    try {
      await ConsentForm.showPrivacyOptionsForm((formError) {
        if (formError != null) {
          debugPrint(
            "🔒 ConsentService - Privacy options form error: ${formError.message}",
          );
        } else {
          debugPrint("🔒 ConsentService - Privacy options form completed");
          _updateConsentStatus();
        }
      });
    } catch (e) {
      debugPrint("🔒 ConsentService - Error showing privacy options: $e");
    }
  }

  /// Check if ads can be requested
  /// This should be called before showing any ads
  Future<bool> checkCanRequestAds() async {
    if (!_isInitialized) {
      // Wait for startup initialization rather than refusing outright.
      await _ready.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () {},
      );
    }
    if (!_isInitialized) {
      debugPrint("🔒 ConsentService - Not initialized, cannot request ads");
      return false;
    }

    try {
      await _refreshCanRequestAds();
      debugPrint("🔒 ConsentService - Can request ads check: $_canRequestAds");
      return _canRequestAds;
    } catch (e) {
      debugPrint("🔒 ConsentService - Error checking ads consent: $e");
      return false;
    }
  }

  /// Reset consent state (for testing only)
  /// ⚠️ WARNING: This should only be used for testing purposes
  Future<void> resetConsentState() async {
    // if (kDebugMode) {
    //   try {
    //     await ConsentInformation.instance.reset();
    //     _canRequestAds = false;
    //     _isPrivacyOptionsRequired = false;
    //     debugPrint("🔒 ConsentService - Consent state reset (DEBUG MODE ONLY)");
    //   } catch (e) {
    //     debugPrint("🔒 ConsentService - Error resetting consent: $e");
    //   }
    // } else {
    //   debugPrint("🔒 ConsentService - Reset not allowed in production");
    // }
  }

  /// Get consent status for debugging
  Map<String, dynamic> getConsentStatus() {
    return {
      'isInitialized': _isInitialized,
      'canRequestAds': _canRequestAds,
      'isPrivacyOptionsRequired': _isPrivacyOptionsRequired,
    };
  }

  /// Get detailed consent information from UMP SDK
  Future<Map<String, dynamic>> getDetailedConsentInfo() async {
    try {
      final canRequestAds = await ConsentInformation.instance.canRequestAds();
      final privacyOptionsStatus = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();

      return {
        'canRequestAds': canRequestAds,
        'privacyOptionsRequired':
            privacyOptionsStatus == PrivacyOptionsRequirementStatus.required,
        'privacyOptionsStatus': privacyOptionsStatus.toString(),
        'isInitialized': _isInitialized,
      };
    } catch (e) {
      debugPrint("🔒 ConsentService - Error getting detailed consent info: $e");
      return {'error': e.toString(), 'isInitialized': _isInitialized};
    }
  }
}
