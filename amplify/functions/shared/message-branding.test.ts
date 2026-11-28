import test from 'node:test';
import assert from 'node:assert/strict';
import { verificationTemplate, brandedSubject, cleerFromAddress, cleerNotificationBody, cleerSmsBody } from './message-branding';
test('verification code exists only in the message body', () => {
 assert.equal(verificationTemplate.emailSubject, 'Cleer verification');
 assert.ok(!verificationTemplate.emailSubject.includes('{####}'));
 assert.equal(verificationTemplate.emailMessage.split('{####}').length, 2);
 assert.ok(verificationTemplate.smsMessage.startsWith('Cleer:'));
 assert.match(verificationTemplate.smsMessage, /Cleer staff will never ask for this code/);
 assert.ok(!brandedSubject.match(/\d|\{####\}/));
});
test('sender keeps the verified mailbox while consistently displaying Cleer', () => {
 assert.equal(cleerFromAddress('Other <notify@example.com>'), 'Cleer <notify@example.com>');
 assert.equal(cleerFromAddress('notify@example.com'), 'Cleer <notify@example.com>');
 assert.throws(() => cleerFromAddress('notify@example.com\r\nBcc: attacker@example.com'));
});
test('notification details stay in body and SMS branding is not repeated', () => {
 assert.ok(cleerNotificationBody('Your code 123456', 'Details').includes('123456'));
 assert.equal(cleerSmsBody('Your code is 123456'), 'Cleer: Your code is 123456');
 assert.equal(cleerSmsBody('Cleer: Your code is 123456'), 'Cleer: Your code is 123456');
});
