import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { customerState, loadCustomerRecords, customerDirectory, customerJourney, createCustomerCase } from '../functions/shared/customer-journey';
import { customerIdentities } from '../functions/shared/customer-identities';
import { redactAdmin } from '../functions/shared/admin-redaction';
import { canViewAdmin } from '../functions/shared/admin-view-permissions';
const native = (id: string, extra: any = {}) => ({ Enabled: true, UserStatus: 'CONFIRMED', UserCreateDate: new Date('2026-11-01'), Attributes: [{ Name: 'sub', Value: id }, { Name: 'email', Value: 'person@example.com' }, { Name: 'phone_number', Value: '+14695551234' }, { Name: 'email_verified', Value: 'true' }], ...extra });
test('email proof never verifies a phone, and profile creation is not KYC completion', () => {
 const state = redactAdmin(customerState({id:'u',firstName:'Pending',lastName:'Verification'},native('u')),false);
 assert.deepEqual(state.verification,{email:true,sms:false}); assert.equal(state.stage,'PROFILE_CREATED'); assert.equal(state.displayName,'Name not provided');
 assert.doesNotMatch(JSON.stringify(state),/person@example.com|14695551234/);
 assert.equal(customerState({id:'u',firstName:'Pending',lastName:'Verification',legalFirstName:'Jane',legalLastName:'Doe'},native('u'),true).displayName,'Jane Doe');
 assert.equal(customerState(undefined,native('u')).stage,'PROFILE_PENDING');
 assert.equal(customerState(undefined,native('u',{UserStatus:'UNCONFIRMED'})).stage,'CONTACT_PENDING');
 assert.equal(customerState({id:'u'},undefined).verification.sms,null);
 assert.equal(customerState({id:'u',accountStatus:'FROZEN'},native('u')).stage,'ACCOUNT_RESTRICTED');
});
test('directory merges profiles and incomplete native registrations and excludes staff',async()=>{
 const db=new FakeDb(); db.seed('User',{id:'a',firstName:'James',lastName:'Doe'}); db.seed('User',{id:'staff'});db.seed('StaffMember',{id:'staff'});
 const rows=await loadCustomerRecords(db.client(),async()=>({users:[native('a'),native('pending',{UserStatus:'UNCONFIRMED'}),native('staff'),native('adminOnly')],staffIds:['adminOnly']}));
 const first=customerDirectory(rows,{limit:1}); assert.equal(first.summary.total,2);assert.equal(first.summary.contactPending,1);assert.ok(first.nextCursor);
 const next=customerDirectory(rows,{limit:1,after:first.nextCursor});assert.equal(next.customers.length,1);assert.notEqual(first.customers[0].id,next.customers[0].id);
 assert.equal(customerDirectory(rows,{q:'james'}).total,1);assert.equal(customerDirectory(rows,{stage:'CONTACT_PENDING'}).total,1);
 assert.throws(()=>customerDirectory(rows,{after:'missing'}),/changed/);
 assert.equal(canViewAdmin('SUPPORT_AGENT','customers'),true);assert.equal(canViewAdmin('SUPER_ADMIN','customerJourney',{'customers.read':false}),false);
});
test('native directory follows pagination and excludes native ADMIN group members',async()=>{
 const calls:any[]=[]; const api={send:async(c:any)=>{calls.push(c.input);if(c.constructor.name==='ListUsersCommand')return c.input.PaginationToken ? {Users:[native('b')]}:{Users:[native('a')],PaginationToken:'second'};return {Users:[native('b')]};}};
 const d=await customerIdentities('pool',api as any);assert.equal(d.users.length,2);assert.deepEqual(d.staffIds,['b']);assert.equal(calls[1].PaginationToken,'second');
 await assert.rejects(customerIdentities('pool',{send:async()=>{throw new Error('unavailable');}} as any),/unavailable/);
});
test('journey includes only selected customer agreements and safe related projections',async()=>{
 const db=new FakeDb();db.seed('Agreement',{id:'own',senderId:'u',status:'FUNDED',recipientAccountNumber:'0123456789'});db.seed('Agreement',{id:'other',senderId:'someoneElse'});
 for(const model of ['Transaction','Payout','Refund','Shipment','Dispute']){db.seed(model,{id:'ours',agreementId:'own',status:'PENDING',secret:'do-not-return',bankAccount:'1234567890'});db.seed(model,{id:'theirs',agreementId:'other'});}
 db.seed('StatusHistory',{id:'h',entityType:'AGREEMENT',entityId:'own',newStatus:'FUNDED'});db.seed('StatusHistory',{id:'private',entityType:'AGREEMENT',entityId:'other'});
 db.seed('IdentityVerification',{id:'kyc',userId:'u',status:'MANUAL_REVIEW',nin:'sensitive'});db.seed('SupportThread',{id:'case',userId:'u',subject:'Call +14695551234'});db.seed('SupportThread',{id:'othercase',userId:'other'});
 const result=await customerJourney(db.client(),{profile:{id:'u'},native:native('u')},false);
 assert.equal(result.agreements.length,1);assert.equal(result.payments.length,1);assert.equal(result.timeline.filter(h=>h.kind==='AGREEMENT').length,1);assert.equal(result.support.length,1);
 assert.doesNotMatch(JSON.stringify(result),/do-not-return|1234567890|sensitive|theirs|othercase|14695551234/);
 assert.equal((result.verification[0] as any).status,'MANUAL_REVIEW');assert.equal(result.agreements[0].role,'BUYER');
});
test('case creation is idempotent, customer scoped, and sends no message',async()=>{
 const db=new FakeDb(); db.seed('User',{id:'u'});const input={userId:'u',subject:'Help with delivery',requestId:'a'.repeat(32)};
 const first=await createCustomerCase(db.client(),'agent','Agent',input);assert.equal(first,await createCustomerCase(db.client(),'agent','Agent',input));assert.equal(db.rows('SupportThread').length,1);assert.equal(db.rows('SupportMessage').length,0);assert.deepEqual(db.rows('SupportThread')[0].participants,['u']);
 await assert.rejects(createCustomerCase(db.client(),'agent','Agent',{...input,subject:'Different issue'}),/could not/);
 db.seed('StaffMember',{id:'u'});await assert.rejects(createCustomerCase(db.client(),'agent','Agent',input),/customer profile/);
 await assert.rejects(createCustomerCase(db.client(),'agent','Agent',{...input,userId:'missing'}),/not found/);
});
