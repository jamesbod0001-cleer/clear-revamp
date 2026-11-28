# SES production access — draft for review

This is a draft only. No request has been submitted.

Region: eu-west-1
Verified domain: mail.testing.cleerpayments.com
Mail type: Transactional
Website: https://cleerpayments.com

Cleer Limited provides agreement-based escrow technology. We send transactional account verification, password recovery, agreement updates and opted-in statements to customers who register directly with Cleer. We do not use purchased contact lists or send unsolicited marketing. Verification codes and temporary passwords appear only in message bodies. Support is available at admin@cleerpayments.com.

Before submission, confirm expected daily email volume, bounce/complaint monitoring and suppression handling, and the applicable privacy/terms URLs. Do not guess those operational details. After AWS approves production access, validate the sender configuration and delivery before enabling CLEER_AUTH_EMAIL_MODE=DEVELOPER on testing. Do not change main.
