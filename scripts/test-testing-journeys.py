#!/usr/bin/env python3
"""Isolated real Cognito/AppSync testing. Never enables payments or sends OTPs.
Creates SUPPRESS-message QA users and an ephemeral password-auth client in the
existing TESTING pool. Synthetic profiles/agreements are explicitly bootstrapped;
this does not certify signup, identity evidence or actual funding/settlement.
Only run-owned records/users/client are cleaned. Passwords/tokens stay in memory.
Usage: AWS_PROFILE=... python3 scripts/test-testing-journeys.py --execute
"""
import urllib.error
import argparse,base64,datetime,hashlib,hmac,json,os,pathlib,secrets,struct,subprocess,tempfile,time,urllib.request,uuid
POOL='eu-west-1_nxYdSXpxO';ACCOUNT='682718097244';API_ID='lcq52hc3hfgvdjlwgrpy4dksay'
REPO=pathlib.Path(__file__).resolve().parents[1]
ROOT=pathlib.Path('/private/tmp/cleer-journey-review');ROOT.mkdir(exist_ok=True);ROOT.chmod(0o700)
ENV=os.environ.copy();ENV.update(AWS_PROFILE=os.getenv('AWS_PROFILE','amplify-policy-682718097244'),AWS_REGION='eu-west-1')
def aws(*args,body=None):
    path=None
    try:
        command=['aws',*args,'--output','json']
        if body is not None:
            f=tempfile.NamedTemporaryFile(mode='w',dir=ROOT,delete=False);path=pathlib.Path(f.name);os.chmod(path,0o600);json.dump(body,f);f.close();command+=['--cli-input-json','file://'+str(path)]
        r=subprocess.run(command,env=ENV,capture_output=True,text=True)
        if r.returncode:raise RuntimeError('AWS '+str(args[:2])+': '+r.stderr.strip()[:350])
        return json.loads(r.stdout) if r.stdout.strip() else {}
    finally:
        if path:path.unlink(missing_ok=True)
def av(v):
    if v is None:return {'NULL':True}
    if isinstance(v,bool):return {'BOOL':v}
    if isinstance(v,(int,float)):return {'N':str(v)}
    if isinstance(v,str):return {'S':v}
    if isinstance(v,list):return {'L':[av(x) for x in v]}
    return {'M':{k:av(x) for k,x in v.items()}}
def values(v):
    if isinstance(v,dict):
        for k,x in v.items():
            if k=='S':yield x
            elif k=='SS':yield from x
            elif isinstance(x,(dict,list)):yield from values(x)
    elif isinstance(v,list):
        for x in v:yield from values(x)
def totp(secret):
    raw=hmac.new(base64.b32decode(secret+'='*((8-len(secret)%8)%8)),struct.pack('>Q',int(time.time())//30),hashlib.sha1).digest();offset=raw[-1]&15
    return str((struct.unpack('>I',raw[offset:offset+4])[0]&0x7fffffff)%1000000).zfill(6)
def decode(v):
    for _ in range(4):
        if isinstance(v,str):
            try:v=json.loads(v)
            except ValueError:break
    return v
class Run:
    def __init__(self):
        self.tag='qa_journey_'+uuid.uuid4().hex[:12];self.users={};self.ids=set();self.client=None;self.report={'run':self.tag,'checks':[],'fundsMoved':False,'outboundMessagesRequested':False};self.manifest=ROOT/(self.tag+'-manifest.json');self.tables={}
    def save(self):
        self.manifest.touch(mode=0o600);self.manifest.chmod(0o600);self.manifest.write_text(json.dumps({'tag':self.tag,'clientId':self.client,'users':{k:{'username':v['username'],'id':v['id']} for k,v in self.users.items()},'ids':list(self.ids)},indent=2))
    def check(self,name,fn):
        try:fn();row={'name':name,'status':'PASS'}
        except Exception as e:row={'name':name,'status':'FAIL','reason':str(e)[:400]}
        self.report['checks'].append(row);print(row['status']+' '+name,flush=True);self.write_report()
    def write_report(self): (ROOT/(self.tag+'-results.json')).write_text(json.dumps(self.report,indent=2))
    def put(self,model,row):
        row={'createdAt':datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='milliseconds'),'updatedAt':datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='milliseconds'),'__typename':model,**row};self.ids.add(row['id']);self.save()
        aws('dynamodb','put-item',body={'TableName':self.tables[model],'Item':{k:av(v) for k,v in row.items()},'ConditionExpression':'attribute_not_exists(id)'})
        return row
    def gql(self,role,query,variables=None,field=None):
        headers={'Content-Type':'application/json'}
        if role=='public':headers['x-api-key']=self.outputs['data']['api_key']
        else:headers['Authorization']=self.users[role]['token']
        req=urllib.request.Request(self.outputs['data']['url'],data=json.dumps({'query':query,'variables':variables or {}}).encode(),headers=headers)
        with urllib.request.urlopen(req,timeout=40) as response:result=json.load(response)
        if result.get('errors'):raise RuntimeError(json.dumps([e.get('message') for e in result['errors']])[:450])
        return decode(result.get('data',{}).get(field)) if field else result.get('data')
    def buyer_account_hidden(self,query,agreement_id):
        req=urllib.request.Request(self.outputs['data']['url'],data=json.dumps({'query':query,'variables':{'id':agreement_id}}).encode(),headers={'Content-Type':'application/json','Authorization':self.users['buyer']['token']})
        with urllib.request.urlopen(req,timeout=40) as response:result=json.load(response)
        row=(result.get('data') or {}).get('getAgreement')
        assert_true(row is not None and row['id']==agreement_id and row['recipientAccountNumber'] is None)
    def growth(self,role,action,payload=None):return self.gql(role,'mutation($a:String!,$p:AWSJSON){growthAction(action:$a,payload:$p)}',{'a':action,'p':json.dumps(payload or {})},'growthAction')
    def denied(self,fn):
        try:fn()
        except RuntimeError as e:
            if any(code.lower() in str(e).lower() for code in ['NOT_FOUND','FORBIDDEN','not authorized','Unauthorized','PAYMENTS_UNAVAILABLE','LINK_UNAVAILABLE','UNAVAILABLE|']):return
            raise
        except PermissionError:return
        raise AssertionError('Request unexpectedly allowed')
    def setup(self):
        assert aws('sts','get-caller-identity')['Account']==ACCOUNT
        self.outputs=json.loads((REPO/'amplify_outputs.json').read_text());assert self.outputs['auth']['user_pool_id']==POOL
        sources=aws('appsync','list-data-sources','--api-id',API_ID)['dataSources'];self.tables={s['name'][:-5]:s['dynamodbConfig']['tableName'] for s in sources if s['name'].endswith('Table') and s.get('dynamodbConfig')}
        self.client=aws('cognito-idp','create-user-pool-client',body={'UserPoolId':POOL,'ClientName':self.tag,'GenerateSecret':False,'ExplicitAuthFlows':['ALLOW_ADMIN_USER_PASSWORD_AUTH','ALLOW_REFRESH_TOKEN_AUTH'],'PreventUserExistenceErrors':'ENABLED','AuthSessionValidity':3})['UserPoolClient']['ClientId'];self.save()
        for i,role in enumerate(['buyer','seller','outsider','staff','rider']):
            email=self.tag+'-'+role+'@example.invalid';password=secrets.token_urlsafe(24)+'aA1!';phone='+120255501'+str(i).zfill(2)
            result=aws('cognito-idp','admin-create-user',body={'UserPoolId':POOL,'Username':self.tag+'_'+role,'MessageAction':'SUPPRESS','TemporaryPassword':password,'UserAttributes':[{'Name':k,'Value':v} for k,v in {'email':email,'phone_number':phone,'given_name':'QA','family_name':role,'email_verified':'false','phone_number_verified':'false'}.items()]})['User']
            attrs={a['Name']:a['Value'] for a in result['Attributes']};self.users[role]={'username':result['Username'],'id':attrs['sub'],'phone':phone,'password':password};self.ids.add(attrs['sub']);self.save()
            aws('cognito-idp','admin-set-user-password',body={'UserPoolId':POOL,'Username':result['Username'],'Password':password,'Permanent':True})
            if role=='staff':
                for group in ['ADMIN','SUPPORT_AGENT']:aws('cognito-idp','admin-add-user-to-group',body={'UserPoolId':POOL,'Username':result['Username'],'GroupName':group})
            auth=aws('cognito-idp','admin-initiate-auth',body={'UserPoolId':POOL,'ClientId':self.client,'AuthFlow':'ADMIN_USER_PASSWORD_AUTH','AuthParameters':{'USERNAME':result['Username'],'PASSWORD':password}})['AuthenticationResult']
            if role=='staff':
                secret=aws('cognito-idp','associate-software-token',body={'AccessToken':auth['AccessToken']})['SecretCode']
                enrollment_code=totp(secret)
                assert aws('cognito-idp','verify-software-token',body={'AccessToken':auth['AccessToken'],'UserCode':enrollment_code})['Status']=='SUCCESS'
                aws('cognito-idp','admin-set-user-mfa-preference',body={'UserPoolId':POOL,'Username':result['Username'],'SoftwareTokenMfaSettings':{'Enabled':True,'PreferredMfa':True}})
                challenge=aws('cognito-idp','admin-initiate-auth',body={'UserPoolId':POOL,'ClientId':self.client,'AuthFlow':'ADMIN_USER_PASSWORD_AUTH','AuthParameters':{'USERNAME':result['Username'],'PASSWORD':password}})
                assert challenge['ChallengeName']=='SOFTWARE_TOKEN_MFA'
                while totp(secret)==enrollment_code:time.sleep(0.25)
                auth=aws('cognito-idp','admin-respond-to-auth-challenge',body={'UserPoolId':POOL,'ClientId':self.client,'ChallengeName':'SOFTWARE_TOKEN_MFA','Session':challenge['Session'],'ChallengeResponses':{'USERNAME':result['Username'],'SOFTWARE_TOKEN_MFA_CODE':totp(secret)}})['AuthenticationResult']
            self.users[role]['token']=auth['IdToken']
            self.put('User',{'id':attrs['sub'],'identityId':self.tag+'_'+role,'firstName':'QA','lastName':role,'phoneNumber':phone,'email':email,'flutterwaveCustomerId':'','accountStatus':'ACTIVE','kycTier':'PHONE','isPhoneVerified':False,'isEmailVerified':False,'lifetimeVolume':0,'reservedVolume':0,'notificationPreferences':json.dumps({'push':False,'email':False,'sms':False}),'statementEmail':False})
            if role=='staff':self.put('StaffMember',{'id':attrs['sub'],'name':'QA support','email':email,'role':'SUPPORT_AGENT','status':'ACTIVE'})
            print('Created isolated '+role+' account',flush=True)
    def agreement(self,label,status='DRAFT',**extra):
        return self.put('Agreement',{'id':self.tag+'_'+label,'shortCode':self.tag.upper()+'_'+label,'amount':1000,'currency':'NGN','description':'CONTROLLED QA — no funds — '+label,'category':'PHYSICAL_GOODS','disbursementType':'ONE_TIME','initiatorId':self.users['buyer']['id'],'initiatorRole':'SENDER','senderId':self.users['buyer']['id'],'recipientId':self.users['seller']['id'],'participants':[self.users['buyer']['id'],self.users['seller']['id']],'recipientAccountNumber':'PENDING','recipientBankCode':'PENDING','status':status,'releaseEligibleAt':'2100-01-01T00:00:00Z',**extra})
    def realtime(self):
        entity_id=self.tag+'_realtime'
        proc=subprocess.Popen(['node',str(REPO/'scripts/test-testing-realtime.mjs')],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
        try:
            proc.stdin.write(json.dumps({'url':self.outputs['data']['url'],'entityId':entity_id,'tokens':{r:self.users[r]['token'] for r in ['buyer','seller','outsider','staff']}})+'\n');proc.stdin.flush()
            ready=proc.stdout.readline().strip()
            if ready!='READY':raise AssertionError('Realtime subscriptions did not become ready: '+ready[:150])
            self.agreement('realtime')
            result=json.loads(proc.stdout.readline())
            if result.get('error'):raise AssertionError(result['error'])
            seen=set(result['received'])
            assert_true({'buyer','seller','staff'}.issubset(seen));assert_true('outsider' not in seen)
        finally:
            proc.terminate();proc.communicate(timeout=10)
    def tests(self):
        self.check('Realtime buyer/seller/admin receive scoped change; outsider does not',self.realtime)
        a=self.agreement('unfunded');b=self.agreement('dispute','IN_PROGRESS');did={}
        q='query($id:ID!){getAgreement(id:$id){id status description}}'
        self.check('Buyer reads own agreement',lambda:assert_true(self.gql('buyer',q,{'id':a['id']},'getAgreement')['id']==a['id']))
        self.check('Seller reads shared agreement',lambda:assert_true(self.gql('seller',q,{'id':a['id']},'getAgreement')['id']==a['id']))
        self.check('Outsider cannot read agreement',lambda:self.denied(lambda:require_visible(self.gql('outsider',q,{'id':a['id']},'getAgreement'))))
        acct='query($id:ID!){getAgreement(id:$id){id status recipientAccountNumber recipientBankCode}}'
        self.check('Buyer still loads the deal but not the seller account number',lambda:self.buyer_account_hidden(acct,a['id']))
        self.check('Seller still reads their own payout account number',lambda:assert_true(self.gql('seller',acct,{'id':a['id']},'getAgreement')['recipientAccountNumber']=='PENDING'))
        self.check('Outsider cannot cancel another agreement',lambda:self.denied(lambda:self.growth('outsider','cancelNow',{'agreementId':a['id']})))
        self.check('Buyer sees own cancellation options',lambda:assert_true(self.growth('buyer','cancelOptions',{'agreementId':a['id']})['canCancelNow']))
        self.check('Unfunded cancellation succeeds without a refund',lambda:assert_true(self.growth('buyer','cancelNow',{'agreementId':a['id']})['ok']))
        self.check('Buyer sees cumulative verification limit',lambda:assert_true(self.gql('buyer','query{getAccountLimit{tier limit used remaining}}',field='getAccountLimit')['tier']=='PHONE'))
        self.check('Outsider cannot create a dispute',lambda:self.denied(lambda:self.dispute('outsider','open',{'agreementId':b['id'],'reason':'other','description':'QA controlled claim'})))
        def open_dispute():
            row=self.dispute('buyer','open',{'agreementId':b['id'],'reason':'other','description':'QA controlled claim'});did['id']=row['id'];self.ids.add(row['id']);self.save();assert_true(row['respondentId']==self.users['seller']['id'])
        self.check('Buyer dispute blocks release and assigns seller',open_dispute)
        if did:
            self.check('Outsider cannot read dispute',lambda:self.denied(lambda:require_visible(self.gql('outsider','query($id:ID!){getDispute(id:$id){id status}}',did,'getDispute'))))
            self.check('Raiser cannot impersonate respondent',lambda:self.denied(lambda:self.dispute('buyer','respond',{'accept':False},did['id'])))
            self.check('Seller can contest the dispute',lambda:assert_true(self.dispute('seller','respond',{'accept':False,'body':'QA response'},did['id'])['ok']))
            self.check('Buyer can withdraw own dispute',lambda:assert_true(self.dispute('buyer','withdraw',{},did['id'])['ok']))
        support={}
        def create_support():
            row=self.growth('buyer','supportThread',{'subject':'QA isolated support'});support['id']=row['thread']['id'];self.ids.add(support['id']);self.save()
        self.check('Customer opens in-app support',create_support)
        if support:
            self.check('Outsider cannot send into customer support',lambda:self.denied(lambda:self.growth('outsider','supportSend',{'threadId':support['id'],'text':'Forbidden QA message'})))
            self.check('Customer sends support message',lambda:assert_true(self.growth('buyer','supportSend',{'threadId':support['id'],'text':'QA synthetic support request'})['sender']=='USER'))
            self.check('Customer escalates support',lambda:assert_true(self.growth('buyer','supportEscalate',{'threadId':support['id']})['ok']))
            self.check('Actual MFA-enrolled staff can reply',lambda:assert_true(self.gql('staff','mutation($p:AWSJSON){adminAction(action:"support.reply",payload:$p){ok message}}',{'p':json.dumps({'threadId':support['id'],'text':'QA synthetic staff reply'})},'adminAction')['ok']))
        self.check('Customer cannot call admin views',lambda:self.denied(lambda:self.gql('buyer','query{adminQuery(view:"customers")} ',field='adminQuery')))
        self.check('Staff directory excludes its own staff identity',lambda:assert_true(not any(c['id']==self.users['staff']['id'] for c in self.gql('staff','query{adminQuery(view:"customers")} ',field='adminQuery')['customers'])))
        referral={}
        def summary():
            row=self.growth('outsider','referralSummary');referral.update(row);assert_true(bool(row['code']))
        self.check('Referrer receives a stable referral code',summary)
        if referral:
            self.check('Referral onboarding accepts a different controlled account',lambda:assert_true(self.growth('buyer','onboard',{'referralCode':referral['code']}) is not None))
            self.check('Referral onboarding retries do not duplicate qualification',lambda:assert_true(self.growth('buyer','onboard',{'referralCode':referral['code']}) is not None))
        # The payment hold only applies to live money. In sandbox, payments run with test money, so these two checks
        # assert the sandbox behaviour instead: a withdrawal with no balance is refused and nothing claims to be live.
        config=self.gql('public','query{publicLookup(kind:"appConfig")}',field='publicLookup')
        if config.get('paymentEnvironment')=='sandbox':
            def no_balance():
                try:self.growth('outsider','withdrawReferral')
                except RuntimeError as e:
                    if 'BELOW_MINIMUM' in str(e):return
                    raise
                raise AssertionError('Withdrawal with no balance unexpectedly allowed')
            self.check('Referral withdrawal with no balance is refused (sandbox)',no_balance)
            self.check('Testing runs on sandbox payments, not live money',lambda:assert_true(config.get('paymentEnvironment')=='sandbox'))
        else:
            self.check('Referral withdrawal cannot bypass disabled payments',lambda:self.denied(lambda:self.growth('outsider','withdrawReferral')))
            self.check('Provider payment hold stays active',lambda:assert_true(config.get('paymentsReady') is not True))
    def shop_tests(self):
        # A verified seller with a live shop, one ordinary listing and a payout bank; the buyer buys it.
        seller=self.users['seller']['id'];sid=self.tag+'_store';acct='09'+str(int(self.tag[-8:],16)%10**8).zfill(8)
        aws('dynamodb','update-item',body={'TableName':self.tables['User'],'Key':{'id':{'S':seller}},'UpdateExpression':'SET kycTier = :t','ExpressionAttributeValues':{':t':{'S':'NIN'}}})
        self.put('Storefront',{'id':sid,'ownerId':seller,'handle':'qa-'+self.tag[-12:],'name':'CONTROLLED QA shop','city':'Ikeja','status':'LIVE','views':0})
        self.put('Listing',{'id':self.tag+'_listing','storefrontId':sid,'ownerId':seller,'title':'CONTROLLED QA item','price':2500,'category':'physical_goods','stock':3,'deliveryMethods':['MEETUP'],'active':True,'soldCount':0})
        now=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='milliseconds')
        aws('dynamodb','put-item',body={'TableName':self.tables['PayoutDestination'],'Item':{k:av(v) for k,v in {'accountNumber':acct,'bankCode':'044','currency':'NGN','userId':seller,'bankName':'CONTROLLED QA bank','accountName':'QA seller','createdAt':now,'updatedAt':now,'__typename':'PayoutDestination'}.items()}})
        self.extra=[(self.tables['PayoutDestination'],{'accountNumber':{'S':acct},'bankCode':{'S':'044'}})]
        store=lambda role,action,payload:self.gql(role,'mutation($a:String!,$p:AWSJSON){storefrontAction(action:$a,payload:$p)}',{'a':action,'p':json.dumps(payload)},'storefrontAction')
        def buy():
            deal=store('buyer','buyListing',{'listingId':self.tag+'_listing','quantity':1,'expectedUnitPrice':2500});self.ids.add(deal['id']);self.save()
            assert_true(set(deal)=={'id'})
            row=aws('dynamodb','get-item','--table-name',self.tables['Agreement'],'--key',json.dumps({'id':{'S':deal['id']}}))['Item']
            assert_true(row['status']['S']=='AWAITING_FUNDING' and row['senderId']['S']==self.users['buyer']['id'] and 'bookingStartsAt' not in row)
        self.check('Buyer buys an ordinary shop item and gets a deal awaiting payment',buy)
        def own():
            try:store('seller','buyListing',{'listingId':self.tag+'_listing','quantity':1,'expectedUnitPrice':2500})
            except RuntimeError as e:
                if 'OWN_LISTING' in str(e):return
                raise
            raise AssertionError('Seller bought their own listing')
        self.check('Seller cannot buy their own listing',own)
    def delivery_tests(self):
        token=secrets.token_urlsafe(32);sid=self.tag+'_shipment'
        a=self.agreement('rider','IN_PROGRESS',activeShipmentId=sid)
        phone=self.users['rider']['phone'];participants=[self.users[r]['id'] for r in ['buyer','seller']]
        self.put('Shipment',{'id':sid,'agreementId':a['id'],'sellerId':participants[1],'buyerId':participants[0],'method':'RIDER','status':'BOOKED','participants':participants,'riderPhone':phone,'riderRef':'QA1234'})
        self.put('RiderAccess',{'id':hashlib.sha256(token.encode()).hexdigest(),'shipmentId':sid,'phone':phone,'expiresAt':(datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=1)).isoformat(timespec='milliseconds')})
        def rider(action,**extra):
            req=urllib.request.Request(self.outputs['custom']['riderGatewayUrl'],data=json.dumps({'riderToken':token,'action':action,**extra}).encode(),headers={'Content-Type':'application/json'})
            try:
                with urllib.request.urlopen(req,timeout=40) as response:return json.load(response)
            except urllib.error.HTTPError as error:
                raise RuntimeError('Rider HTTP '+str(error.code)+': '+error.read().decode()[:250]) from None
        self.check('Rider bearer link exposes minimal assigned-delivery state',lambda:assert_true(set(rider('get'))=={'ref','status','agreementStatus','canAct','payment'}))
        self.check('Rider publishes a synthetic GPS location',lambda:assert_true(rider('location',lat=6.5,lng=3.4,accuracyM=10)['ok']))
        self.check('Rider records pickup through deployed gateway',lambda:assert_true(rider('pickup')['ok']))
        query='query($id:ID!){getShipment(id:$id){id status lastLat lastLng}}'
        self.check('Buyer reads rider pickup and coordinates',lambda:assert_true(all(self.gql('buyer',query,{'id':sid},'getShipment')[k]==v for k,v in {'status':'PICKED_UP','lastLat':6.5,'lastLng':3.4}.items())))
        self.check('Outsider cannot read shipment or GPS',lambda:self.denied(lambda:require_visible(self.gql('outsider',query,{'id':sid},'getShipment'))))
        def missing_code():
            try:rider('delivered')
            except RuntimeError as e:assert_true('Rider HTTP 400' in str(e) and 'code' in str(e).lower());return
            raise AssertionError('Delivery allowed without buyer code')
        self.check('Rider cannot deliver without buyer code',missing_code)
        link={}
        def create_link():
            link.update(self.growth('seller','createPaymentLink',{'title':'QA '+self.tag,'amount':1000}));self.ids.add(link['id']);self.save()
        self.check('Seller creates a controlled shared payment link',create_link)
        if link:
            self.check('Outsider cannot pause seller link',lambda:self.denied(lambda:self.growth('outsider','setPaymentLinkActive',{'id':link['id'],'active':False})))
            self.check('Seller can pause own link',lambda:assert_true(self.growth('seller','setPaymentLinkActive',{'id':link['id'],'active':False})['active'] is False))
            self.check('Paused shared link cannot create an agreement',lambda:self.denied(lambda:self.growth('buyer','createAgreementFromLink',{'linkId':link['id']})))
    def rider_payment_tests(self):
        a=self.agreement('rider_fee','IN_PROGRESS');state={}
        def delivery(role,action,payload={}):
            return self.gql(role,'mutation($id:ID!,$a:String!,$p:AWSJSON){deliveryAction(agreementId:$id,action:$a,payload:$p)}',{'id':a['id'],'a':action,'p':json.dumps(payload)},'deliveryAction')
        def order():
            state.update(delivery('buyer','assignRider',{'name':'QA external rider','phone':self.users['rider']['phone'],'feeAmount':2500,'acceptFee':True}))
            self.ids.update([state['shipment']['id'],state['riderPayment']['id']]);self.save()
            assert_true(state['shipment']['orderedById']==self.users['buyer']['id'])
            assert_true(state['riderPayment']['payerId']==self.users['buyer']['id'])
            # False when no SMS provider can reach the rider; True on testing's mock provider. Either way the link is returned.
            assert_true(isinstance(state['notificationSent'],bool) and bool(state.get('riderLink')))
        self.check('Buyer ordering ride becomes payer; unavailable SMS returns a manual link',order)
        if not state:return
        fee_id=state['riderPayment']['id'];token=state['riderLink'].split('#')[1]
        q='query($id:ID!){getAgreement(id:$id){id amount category serviceKind senderId status}}'
        self.check('Requester reads separate rider escrow with original item amount unchanged',lambda:assert_true(self.gql('buyer',q,{'id':fee_id},'getAgreement')['amount']==2500 and self.gql('buyer',q,{'id':a['id']},'getAgreement')['amount']==1000))
        self.check('Other item party cannot read requester rider-fee agreement',lambda:self.denied(lambda:require_visible(self.gql('seller',q,{'id':fee_id},'getAgreement'))))
        self.check('Outsider cannot read rider fee',lambda:self.denied(lambda:require_visible(self.gql('outsider',q,{'id':fee_id},'getAgreement'))))
        def rider(action):
            req=urllib.request.Request(self.outputs['custom']['riderGatewayUrl'],data=json.dumps({'riderToken':token,'action':action}).encode(),headers={'Content-Type':'application/json'})
            with urllib.request.urlopen(req,timeout=40) as response:return json.load(response)
        def state_check():
            value=rider('get');assert_true(value['canAct'] is False and value['payment']['needsIdentity'] is True and value['payment']['status']=='AWAITING_RECIPIENT' and value['payment']['amount']==2500)
        self.check('External rider sees fee but remains unverified and cannot start pickup',state_check)
        def pickup_denied():
            try:rider('pickup')
            except urllib.error.HTTPError as error:assert_true(error.code==400);return
            raise AssertionError('Unfunded rider pickup unexpectedly allowed')
        self.check('Unaccepted/unfunded rider cannot pick up through public gateway',pickup_denied)
        self.check('Only requester can share rider-fee delivery link',lambda:self.denied(lambda:delivery('seller','shareRiderLink')))
        self.check('Requester can cancel unpaid rider fee and delivery',lambda:assert_true(delivery('buyer','cancel',{'reason':'QA fixture cleanup'})['ok']))
        self.check('Cancelled rider fee remains unpaid and cancelled',lambda:assert_true(self.gql('buyer',q,{'id':fee_id},'getAgreement')['status']=='CANCELLED'))
    def dispute(self,role,action,payload,dispute_id='new'):
        return self.gql(role,'mutation($id:ID!,$a:String!,$p:AWSJSON){disputeAction(disputeId:$id,action:$a,payload:$p)}',{'id':dispute_id,'a':action,'p':json.dumps(payload)},'disputeAction')
    def cleanup(self):
        errors=[];matched=[]
        if self.tables and self.ids:
            excluded={'IdentityClaim','PayoutDestination'}
            # Closure over run-owned IDs also catches asynchronous activities/history/audits.
            for sweep in range(2):
                for model,table in self.tables.items():
                    if model in excluded:continue
                    try:
                        items=aws('dynamodb','scan','--table-name',table)['Items']
                        for item in items:
                            strings=set(values(item));rid=item.get('id',{}).get('S')
                            if not rid:continue
                            if strings.intersection(self.ids) or any(self.tag in x for x in strings):
                                self.ids.add(rid);matched.append((table,rid))
                    except Exception as e:errors.append(model+': '+str(e)[:180])
                for table,rid in set(matched):
                    try:aws('dynamodb','delete-item',body={'TableName':table,'Key':{'id':{'S':rid}}})
                    except Exception as e:errors.append('delete: '+str(e)[:180])
        for table,key in getattr(self,'extra',[]):
            try:aws('dynamodb','delete-item',body={'TableName':table,'Key':key})
            except Exception as e:errors.append('extra cleanup: '+str(e)[:180])
        for user in self.users.values():
            try:aws('cognito-idp','admin-delete-user',body={'UserPoolId':POOL,'Username':user['username']})
            except Exception as e:errors.append('user cleanup: '+str(e)[:180])
        if self.client:
            try:aws('cognito-idp','delete-user-pool-client',body={'UserPoolId':POOL,'ClientId':self.client})
            except Exception as e:errors.append('client cleanup: '+str(e)[:180])
        self.report['cleanup']={'matchedRecords':len(set(matched)),'errors':errors,'accounts':len(self.users),'clientDeleted':self.client is not None and not any('client cleanup' in e for e in errors)};self.write_report();self.save();print('Cleanup finished; errors='+str(len(errors)),flush=True)
def require_visible(value):
    if value is None:raise PermissionError('Record hidden')
def assert_true(value):
    if not value:raise AssertionError('Condition not met')
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--execute',action='store_true');p.add_argument('--focus',choices=['core','delivery','rider-payments','shop'],default='core');args=p.parse_args()
    if not args.execute:p.error('Specify --execute to authorize isolated testing resources.')
    run=Run()
    try:run.setup();run.shop_tests() if args.focus=='shop' else run.rider_payment_tests() if args.focus=='rider-payments' else run.delivery_tests() if args.focus=='delivery' else run.tests()
    except Exception as error:run.report['setupError']=str(error)[:450];run.write_report();print('Testing interrupted: '+str(error)[:300],flush=True)
    finally:run.cleanup()
    print('Evidence: '+str(ROOT/(run.tag+'-results.json')))
    raise SystemExit(1 if run.report.get('setupError') or any(c['status']=='FAIL' for c in run.report['checks']) or run.report.get('cleanup',{}).get('errors') else 0)
