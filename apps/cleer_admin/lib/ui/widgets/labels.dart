// Plain words for the codes the backend uses. Staff should never have to read `refund.issue` or `AWAITING_INFO`.

/// What a permission lets someone do: (name, one sentence).
const permissionWords = <String, (String, String)>{
  'customers.read': ('See customers', 'Open customer profiles, deals and history.'),
  'account.access': ('Fix sign-in', 'Send a password reset, sign a customer out everywhere, and ask to clear two-step sign-in.'),
  'support.reply': ('Answer support', 'Reply to customer messages and handle support cases.'),
  'account.actions': ('Restrict accounts', 'Freeze, suspend or restore a customer account.'),
  'kyc.review': ('Review ID and business checks', 'Approve or reject ID and CAC checks and unlock ID verification.'),
  'dispute.decide': ('Decide disputes', 'Rule on a dispute and move the money.'),
  'refund.issue': ('Issue refunds', 'Refund a buyer and approve cancellations.'),
  'payout.retry': ('Retry payouts', 'Send a failed seller payout again or change where it goes.'),
  'risk.manage': ('Manage risk', 'Label risky accounts, review fraud signals and linked accounts.'),
  'delivery.manage': ('Manage deliveries', 'Add delivery notes, confirm park handovers and fix shipments.'),
  'team.manage': ('Manage the team', 'Invite staff and change their shifts, skills and limits.'),
  'role.change': ('Change roles', 'Change a staff member’s role or individual permissions.'),
  'data.export': ('Export data', 'Download customer or transaction data.'),
  'pii.reveal': ('See hidden personal details', 'Reveal full phone numbers, emails and ID documents. Every reveal is logged.'),
  'audit.read': ('Read the audit log', 'See what every staff member did and when.'),
  'access.request': ('Ask for temporary access', 'Request a permission for a short time.'),
};
String permissionName(Object? code) => permissionWords['$code']?.$1 ?? codeWords(code);
String permissionHelp(Object? code) => permissionWords['$code']?.$2 ?? '';

/// What a staff action was, as a short phrase for approvals and the audit log.
const _actions = <String, String>{
  'access.clearMfa': 'Clear a customer’s two-step sign-in',
  'access.grant': 'Give temporary access',
  'access.request': 'Ask for temporary access',
  'access.resetPassword': 'Send a password reset',
  'access.revoke': 'End temporary access',
  'approval.decide': 'Approve or reject a request',
  'approval.execute': 'Carry out an approved request',
  'cancel.approve': 'Approve a cancellation',
  'cancel.reject': 'Reject a cancellation',
  'data.export': 'Export data',
  'dataExport.fulfil': 'Send a customer their data',
  'dataExport.close': 'Close a customer’s data request',
  'delivery.charge': 'Record a courier charge',
  'payCode.decide': 'Approve, re-check or reject a pay code',
  'delivery.note': 'Add a delivery note',
  'nonDeliveryDay.add': 'Add a day couriers are not moving',
  'nonDeliveryDay.remove': 'Remove a day couriers are not moving',
  'notice.post': 'Post a service notice to customers',
  'notice.end': 'End a service notice',
  'delivery.parkConfirm': 'Confirm a park handover',
  'delivery.close': 'Close a courier booking',
  'dispute.assign': 'Assign a dispute',
  'dispute.decide': 'Decide a dispute',
  'dispute.requestInfo': 'Ask for more dispute evidence',
  'exception.update': 'Update an exception',
  'fee.waive': 'Waive a fee',
  'debt.writeOff': 'Write off an old seller debt',
  'file.view': 'Open a stored file',
  'identity.revoke': 'Remove a verified identity',
  'identity.unlock': 'Unlock ID verification',
  'identity.allowRetry': 'Allow another ID try',
  'kyb.approve': 'Approve a business check',
  'kyb.reject': 'Reject a business check',
  'kyb.revoke': 'Remove a business verification',
  'kyc.approve': 'Approve an ID check',
  'kyc.reject': 'Reject an ID check',
  'payout.changeDestination': 'Change a payout bank account',
  'payout.acceptName': 'Accept a bank account name for a seller',
  'payout.releaseNewBankHold': 'End a new bank account’s payout wait early',
  'delivery.insurancePayout': 'Pay a seller the courier’s insurance for a lost parcel',
  'payout.retry': 'Retry a payout',
  'pii.reveal': 'Reveal personal details',
  'question.hide': 'Hide a public question',
  'refund.issue': 'Issue a refund',
  'release.unblock': 'Unblock a release of funds',
  'risk.assess': 'Run a risk assessment',
  'risk.label': 'Label an account’s risk',
  'risk.reviewLabel': 'Review a risk label',
  'scamReport.remove': 'Remove a scam report',
  'security.configure': 'Change the security rules',
  'session.elevate': 'Confirm identity for sensitive work',
  'session.registerDevice': 'Register a staff device',
  'staff.deactivate': 'Deactivate a staff member',
  'staff.invite': 'Invite a staff member',
  'staff.linkCustomer': 'Link a staff member to their customer account',
  'staff.permission.override': 'Change one permission for a staff member',
  'staff.role.change': 'Change a staff member’s role',
  'staff.suspend': 'Suspend or reinstate a staff member',
  'staff.update': 'Update a staff member’s details',
  'store.restore': 'Restore a store',
  'store.suspend': 'Suspend a store',
  'support.createCase': 'Open a support case',
  'support.reply': 'Reply to a customer',
  'support.resolve': 'Close a support case',
  'user.changeName': 'Change a customer’s name',
  'user.freeze': 'Freeze a customer account',
  'user.signOutAll': 'Sign a customer out everywhere',
  'user.suspend': 'Suspend a customer account',
  'user.unfreeze': 'Unfreeze a customer account',
};
String actionName(Object? code) => _actions['$code'] ?? codeWords(code);

const _roles = {'SUPER_ADMIN': 'Super admin', 'SUPERVISOR': 'Supervisor', 'SUPPORT_AGENT': 'Support agent', 'RISK_ANALYST': 'Risk analyst', 'FINANCE_OPS': 'Finance ops'};
String roleName(Object? code) => _roles['$code'] ?? codeWords(code);

/// Statuses that need better words than the code read aloud.
const _statuses = <String, String>{
  'AWAITING_RECIPIENT': 'Waiting for the other person to accept',
  'AWAITING_FUNDS': 'Waiting for payment',
  'FUNDED': 'Paid, not started',
  'IN_PROGRESS': 'In progress',
  'READY_FOR_RELEASE': 'Ready to release',
  'PROCESSING_RELEASE': 'Paying out',
  'RELEASED': 'Paid out',
  'DISPUTED': 'In dispute',
  'AWAITING_RESPONSE': 'Waiting for the other side',
  'AWAITING_INFO': 'Waiting for more evidence',
  'UNDER_REVIEW': 'Being reviewed',
  'MANUAL_REVIEW': 'Waiting for a reviewer',
  'WAITING_HUMAN': 'Waiting for staff',
  'WAITING_CUSTOMER': 'Waiting for the customer',
  'AT_PARK': 'At the bus park',
  'IN_TRANSIT': 'On the way',
  'OUT_FOR_DELIVERY': 'Out for delivery',
  'PICKED_UP': 'Picked up',
  'PENDING': 'Waiting',
  'APPROVED': 'Approved',
  'REJECTED': 'Rejected',
  'EXPIRED': 'Expired',
  'EXECUTED': 'Done',
};
String statusWords(Object? code) => _statuses['$code'] ?? codeWords(code);

/// Last resort for a code with no entry: `SOME_CODE` or `some.code` becomes "Some code".
String codeWords(Object? code) {
  final t = '${code ?? ''}'.replaceAll(RegExp(r'[_.]'), ' ').replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').toLowerCase().trim();
  return t.isEmpty ? '—' : t[0].toUpperCase() + t.substring(1);
}
