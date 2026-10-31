// v6 · fallback list when the live Flutterwave bank list (growthAction 'banks') is unavailable.
class NgBank {
  const NgBank(this.short, this.name, this.type, [this.code]);
  final String short, name, type;
  final String? code;
}

const popularBankShorts = ['GTBank', 'Access', 'Zenith', 'UBA', 'First Bank', 'Kuda', 'OPay', 'Moniepoint'];

const fallbackNigerianBanks = <NgBank>[
  NgBank('GTBank', 'Guaranty Trust Bank (GTBank)', 'Commercial'),
  NgBank('Access', 'Access Bank', 'Commercial'),
  NgBank('Zenith', 'Zenith Bank', 'Commercial'),
  NgBank('UBA', 'United Bank for Africa (UBA)', 'Commercial'),
  NgBank('First Bank', 'First Bank of Nigeria', 'Commercial'),
  NgBank('FCMB', 'First City Monument Bank (FCMB)', 'Commercial'),
  NgBank('Fidelity', 'Fidelity Bank', 'Commercial'),
  NgBank('Ecobank', 'Ecobank Nigeria', 'Commercial'),
  NgBank('Stanbic IBTC', 'Stanbic IBTC Bank', 'Commercial'),
  NgBank('Sterling', 'Sterling Bank', 'Commercial'),
  NgBank('Union Bank', 'Union Bank of Nigeria', 'Commercial'),
  NgBank('Wema', 'Wema Bank (incl. ALAT)', 'Commercial'),
  NgBank('Polaris', 'Polaris Bank', 'Commercial'),
  NgBank('Keystone', 'Keystone Bank', 'Commercial'),
  NgBank('Unity', 'Unity Bank', 'Commercial'),
  NgBank('Providus', 'Providus Bank', 'Commercial'),
  NgBank('Globus', 'Globus Bank', 'Commercial'),
  NgBank('Titan Trust', 'Titan Trust Bank', 'Commercial'),
  NgBank('Parallex', 'Parallex Bank', 'Commercial'),
  NgBank('PremiumTrust', 'PremiumTrust Bank', 'Commercial'),
  NgBank('Optimus', 'Optimus Bank', 'Commercial'),
  NgBank('Signature', 'Signature Bank', 'Commercial'),
  NgBank('SunTrust', 'SunTrust Bank', 'Commercial'),
  NgBank('Nova', 'Nova Bank', 'Commercial'),
  NgBank('Citibank', 'Citibank Nigeria', 'Commercial'),
  NgBank('Standard Chartered', 'Standard Chartered Bank', 'Commercial'),
  NgBank('Jaiz', 'Jaiz Bank', 'Non-interest'),
  NgBank('Taj', 'TAJBank', 'Non-interest'),
  NgBank('Lotus', 'Lotus Bank', 'Non-interest'),
  NgBank('Coronation', 'Coronation Merchant Bank', 'Merchant'),
  NgBank('FSDH', 'FSDH Merchant Bank', 'Merchant'),
  NgBank('Rand', 'Rand Merchant Bank', 'Merchant'),
  NgBank('Greenwich', 'Greenwich Merchant Bank', 'Merchant'),
  NgBank('Kuda', 'Kuda Microfinance Bank', 'Digital'),
  NgBank('OPay', 'OPay', 'Digital'),
  NgBank('Moniepoint', 'Moniepoint Microfinance Bank', 'Digital'),
  NgBank('PalmPay', 'PalmPay', 'Digital'),
  NgBank('FairMoney', 'FairMoney Microfinance Bank', 'Digital'),
  NgBank('VFD', 'VFD Microfinance Bank (V Bank)', 'Digital'),
  NgBank('Carbon', 'Carbon Microfinance Bank', 'Digital'),
  NgBank('Sparkle', 'Sparkle Microfinance Bank', 'Digital'),
  NgBank('Rubies', 'Rubies Microfinance Bank', 'Digital'),
  NgBank('Mint', 'Mint Microfinance Bank', 'Digital'),
  NgBank('Paga', 'Paga', 'Digital'),
  NgBank('9PSB', '9 Payment Service Bank', 'Payment service bank'),
  NgBank('MoMo PSB', 'MoMo Payment Service Bank', 'Payment service bank'),
  NgBank('Hope PSB', 'HopePSBank', 'Payment service bank'),
  NgBank('SmartCash', 'SmartCash Payment Service Bank', 'Payment service bank'),
  NgBank('LAPO', 'LAPO Microfinance Bank', 'Microfinance'),
  NgBank('AB MFB', 'AB Microfinance Bank', 'Microfinance'),
  NgBank('Accion', 'Accion Microfinance Bank', 'Microfinance'),
  NgBank('Baobab', 'Baobab Microfinance Bank', 'Microfinance'),
  NgBank('Fina Trust', 'Fina Trust Microfinance Bank', 'Microfinance'),
  NgBank('NIRSAL', 'NIRSAL Microfinance Bank', 'Microfinance'),
];

List<NgBank> searchBanks(List<NgBank> all, String q) {
  final s = q.trim().toLowerCase();
  if (s.isEmpty) return all;
  return all.where((b) => '${b.short} ${b.name} ${b.type}'.toLowerCase().contains(s)).toList();
}
