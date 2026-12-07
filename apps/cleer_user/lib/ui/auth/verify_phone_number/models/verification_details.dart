import 'package:cleer_core/utils/constants.dart';

class VerificationDetails {
  final String username;
  final String destination;
  final String deliveryMedium;
  final bool isLoginConfirmation;

  const VerificationDetails({
    required this.username,
    required this.destination,
    required this.deliveryMedium,
    this.isLoginConfirmation = false,
  });

  factory VerificationDetails.empty() {
    return const VerificationDetails(
      username: kEmpty,
      destination: kEmpty,
      deliveryMedium: kEmpty,
    );
  }
}
