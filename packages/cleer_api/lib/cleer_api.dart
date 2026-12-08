library;

// Export the Repository Providers (The App needs these for ref.watch)
export 'src/repositories/api/activity/activity_repository_provider.dart';
export 'src/repositories/api/agreement/agreement_repository_provider.dart';
export 'src/repositories/api/dispute/dispute_repository_provider.dart';
export 'src/repositories/api/flutterwave/flutterwave_repository_provider.dart';
export 'src/repositories/api/milestone/milestone_repository_provider.dart';
export 'src/repositories/api/payout_destination/payout_destination_repository_provider.dart';
export 'src/repositories/api/subscription/subscription_repository_provider.dart';
export 'src/repositories/api/transaction/transaction_repository_provider.dart';
export 'src/repositories/api/user/user_repository_provider.dart';

export 'src/repositories/auth/auth_repository_provider.dart';
export 'src/repositories/media/media_repository_provider.dart';
export 'src/repositories/network/network_repository_provider.dart';
export 'src/repositories/storage/storage_repository_provider.dart';
export 'src/repositories/push/push_notification_repository_provider.dart';
export 'src/repositories/api/v5/amplify_v5_repositories_impl.dart' show kycRepositoryProvider, deliveryRepositoryProvider, disputeCaseRepositoryProvider, storefrontRepositoryProvider, chatRepositoryProvider, growthRepositoryProvider, Box;

// Export the Service Clients / Providers
export 'src/services/amplify_providers.dart';
export 'src/services/api/client_write.dart' show sendClientWriteForResult, sendIdentityProof;
export 'src/services/local/secure_storage_service.dart';

// Export Logging (For main.dart)
export 'src/services/logging/cleer_sentry_observer.dart';

// Export the Amplify Model Provider (Needed for Amplify initialization in the App)
// export 'src/models/ModelProvider.dart';
export 'src/sync/live_refresh.dart';
export 'src/sync/live_changes.dart';
