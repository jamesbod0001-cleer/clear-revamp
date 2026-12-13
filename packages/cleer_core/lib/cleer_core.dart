library;

export 'src/cleer_core_base.dart';

export 'config/app_config.dart';

// --- UTILS & HELPERS ---
export 'utils/validators/validators.dart';
export 'utils/constants.dart';
export 'utils/password_generator.dart';
export 'utils/identity_utils.dart';
export 'utils/fee_calculator.dart';
export 'config/cleer_rules.dart';
export 'config/pay_code_guard.dart';
export 'config/nigerian_networks.dart';
export 'config/order_terms.dart';
export 'config/trust_bands.dart';

// --- ENUMS ---
// (Add all the enums from your enums folder)
export 'enums/api_subscription_status.dart';
export 'enums/app_auth_status.dart';
export 'enums/app_connection_status.dart';
export 'enums/card_network.dart';
export 'enums/country_code.dart';
export 'enums/payment_method_type.dart';
export 'enums/virtual_account_type.dart';

// --- MODELS ---
// (CRITICAL: Export your data entities here so the App UI can read them)
export 'models/activity/activity.dart';
export 'models/activity/activity_enums.dart';
export 'models/agreement/agreement.dart';
export 'models/agreement/agreement_preview.dart';
export 'models/agreement/agreement_enums.dart';
export 'models/auth_identity/auth_identity.dart';
export 'models/bank/bank.dart';
export 'models/charge/charge.dart';
export 'models/charge/charge_enums.dart';
export 'models/delivery_details/delivery_details.dart';
export 'models/delivery_details/delivery_details_enums.dart';
export 'models/dispute/dispute.dart';
export 'models/dispute/dispute_enums.dart';
export 'models/milestone/milestone.dart';
export 'models/payout_destination/payout_destination.dart';
export 'models/physical_delivery_context/physical_delivery_context.dart';
export 'models/physical_delivery_context/physical_delivery_context_enums.dart';
export 'models/push/push_notification_message.dart';
export 'models/push/push_notification_enums.dart';
export 'models/status_history/status_history.dart';
export 'models/transaction/transaction.dart';
export 'models/user/user.dart';
export 'models/user/user_preview.dart';
export 'models/v5/v5_models.dart';
// Note: Add any other models from your models/ folder you need in the UI.

// --- FAILURES ---
export 'src/failures/auth_failures.dart';
export 'src/failures/data_failures.dart';
export 'src/failures/storage_failures.dart';

// --- REPOSITORIES (INTERFACES) ---
export 'src/repositories/api/activity/activity_repository.dart';
export 'src/repositories/api/agreement/agreement_repository.dart';
export 'src/repositories/api/dispute/dispute_repository.dart';
export 'src/repositories/api/flutterwave/flutterwave_repository.dart';
export 'src/repositories/api/milestone/milestone_repository.dart';
export 'src/repositories/api/payout_destination/payout_destination_repository.dart';
export 'src/repositories/api/subscription/subscription_repository.dart';
export 'src/repositories/api/transaction/transaction_repository.dart';
export 'src/repositories/api/user/user_repository.dart';
export 'src/repositories/auth/auth_repository.dart';
export 'src/repositories/media/media_repository.dart';
export 'src/repositories/network/network_repository.dart';
export 'src/repositories/storage/storage_repository.dart';
export 'src/repositories/push/push_notification_repository.dart';
export 'src/repositories/api/v5/v5_repositories.dart';

// --- PARAMS ---

export 'src/params/auth/confirm_reset_password_params.dart';
export 'src/params/auth/confirm_sign_up_params.dart';
export 'src/params/auth/sign_in_params.dart';
export 'src/params/auth/sign_up_params.dart';
export 'src/params/auth/update_password_params.dart';
export 'src/params/payout_destination/get_payout_destination_params.dart';
export 'src/params/flutterwave/create_charge_params.dart';
export 'src/params/flutterwave/update_charge_params.dart';
export 'src/params/flutterwave/create_customer_params.dart';
export 'src/params/flutterwave/create_payment_method_params.dart';
export 'src/params/flutterwave/create_virtual_account_params.dart';
export 'src/params/flutterwave/list_charges_params.dart';
export 'src/params/flutterwave/resolve_account_params.dart';
export 'src/params/storage/process_image_params.dart';
export 'src/params/storage/upload_file_params.dart';
export 'src/params/media/pick_files_params.dart';

export 'utils/sms_consent_context.dart';
export 'utils/otp_channel_context.dart';
