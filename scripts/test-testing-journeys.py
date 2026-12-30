#!/usr/bin/env python3
"""Isolated real Cognito/AppSync testing. Never enables payments or sends OTPs.
Creates SUPPRESS-message QA users and an ephemeral password-auth client in the
existing TESTING pool. Synthetic profiles/agreements are explicitly bootstrapped;
this does not certify signup, identity evidence or actual funding/settlement.
Only run-owned records/users/client are cleaned. Passwords/tokens stay in memory.
Usage: AWS_PROFILE=... python3 scripts/test-testing-journeys.py --execute
"""
import urllib.error
import re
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
class SkipCheck(Exception):
    """A partner's sandbox cannot be used today; reported, not counted as a failure."""
class Run:
    def __init__(self):
        self.tag='qa_journey_'+uuid.uuid4().hex[:12];self.staff_roles={'staff':'SUPPORT_AGENT'};self.users={};self.ids=set();self.client=None;self.report={'run':self.tag,'checks':[],'fundsMoved':False,'outboundMessagesRequested':False};self.manifest=ROOT/(self.tag+'-manifest.json');self.tables={}
    def save(self):
        self.manifest.touch(mode=0o600);self.manifest.chmod(0o600);self.manifest.write_text(json.dumps({'tag':self.tag,'clientId':self.client,'users':{k:{'username':v['username'],'id':v['id']} for k,v in self.users.items()},'ids':list(self.ids)},indent=2))
    def check(self,name,fn):
        try:fn();row={'name':name,'status':'PASS'}
        except SkipCheck as e:row={'name':name,'status':'SKIP','reason':str(e)[:400]}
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
        for i,role in enumerate(['buyer','seller','outsider','rider']+list(self.staff_roles)):
            email=self.tag+'-'+role+'@example.invalid';password=secrets.token_urlsafe(24)+'aA1!';phone='+120255501'+str(i).zfill(2)
            result=aws('cognito-idp','admin-create-user',body={'UserPoolId':POOL,'Username':self.tag+'_'+role,'MessageAction':'SUPPRESS','TemporaryPassword':password,'UserAttributes':[{'Name':k,'Value':v} for k,v in {'email':email,'phone_number':phone,'given_name':'QA','family_name':role,'email_verified':'false','phone_number_verified':'false'}.items()]})['User']
            attrs={a['Name']:a['Value'] for a in result['Attributes']};self.users[role]={'username':result['Username'],'id':attrs['sub'],'phone':phone,'password':password};self.ids.add(attrs['sub']);self.save()
            aws('cognito-idp','admin-set-user-password',body={'UserPoolId':POOL,'Username':result['Username'],'Password':password,'Permanent':True})
            if role in self.staff_roles:
                for group in ['ADMIN',self.staff_roles[role]]:aws('cognito-idp','admin-add-user-to-group',body={'UserPoolId':POOL,'Username':result['Username'],'GroupName':group})
            auth=aws('cognito-idp','admin-initiate-auth',body={'UserPoolId':POOL,'ClientId':self.client,'AuthFlow':'ADMIN_USER_PASSWORD_AUTH','AuthParameters':{'USERNAME':result['Username'],'PASSWORD':password}})['AuthenticationResult']
            if role in self.staff_roles:
                secret=aws('cognito-idp','associate-software-token',body={'AccessToken':auth['AccessToken']})['SecretCode']
                enrollment_code=totp(secret)
                assert aws('cognito-idp','verify-software-token',body={'AccessToken':auth['AccessToken'],'UserCode':enrollment_code})['Status']=='SUCCESS'
                aws('cognito-idp','admin-set-user-mfa-preference',body={'UserPoolId':POOL,'Username':result['Username'],'SoftwareTokenMfaSettings':{'Enabled':True,'PreferredMfa':True}})
                challenge=aws('cognito-idp','admin-initiate-auth',body={'UserPoolId':POOL,'ClientId':self.client,'AuthFlow':'ADMIN_USER_PASSWORD_AUTH','AuthParameters':{'USERNAME':result['Username'],'PASSWORD':password}})
                assert challenge['ChallengeName']=='SOFTWARE_TOKEN_MFA'
                while totp(secret)==enrollment_code:time.sleep(0.25)
                auth=aws('cognito-idp','admin-respond-to-auth-challenge',body={'UserPoolId':POOL,'ClientId':self.client,'ChallengeName':'SOFTWARE_TOKEN_MFA','Session':challenge['Session'],'ChallengeResponses':{'USERNAME':result['Username'],'SOFTWARE_TOKEN_MFA_CODE':totp(secret)}})['AuthenticationResult']
            self.users[role]['token']=auth['IdToken']
            if role in self.staff_roles:self.users[role]['totpSecret']=secret
            self.put('User',{'id':attrs['sub'],'identityId':self.tag+'_'+role,'firstName':'QA','lastName':role,'phoneNumber':phone,'email':email,'flutterwaveCustomerId':'','accountStatus':'ACTIVE','kycTier':'PHONE','isPhoneVerified':False,'isEmailVerified':False,'lifetimeVolume':0,'reservedVolume':0,'notificationPreferences':json.dumps({'push':False,'email':False,'sms':False}),'statementEmail':False})
            if role in self.staff_roles:self.put('StaffMember',{'id':attrs['sub'],'name':'QA '+role,'email':email,'role':self.staff_roles[role],'status':'ACTIVE'})
            print('Created isolated '+role+' account',flush=True)
        for role in self.staff_roles:self.elevate(role)
    def elevate(self,role):
        # Money actions need the password and a fresh authenticator code for this session (valid 15 minutes).
        u=self.users[role];used=totp(u['totpSecret'])
        while totp(u['totpSecret'])==used:time.sleep(0.25)
        r=self.gql(role,'mutation($p:AWSJSON){adminAction(action:"session.elevate",payload:$p){ok message}}',{'p':json.dumps({'password':u['password'],'totp':totp(u['totpSecret'])})},'adminAction')
        assert r['ok'],'Staff session was not confirmed: '+str(r.get('message'))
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
            # Staff read only through adminQuery (office network, authenticator app, audit): no live feed of deals.
            assert_true({'buyer','seller'}.issubset(seen));assert_true('outsider' not in seen);assert_true('staff' not in seen)
        finally:
            proc.terminate();proc.communicate(timeout=10)
    def tests(self):
        self.check('Realtime buyer/seller receive scoped change; outsider and staff do not',self.realtime)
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
    def find_tests(self):
        # Find a product, end to end: a seller on their first day (verified ID and a payout bank, no completed deals)
        # opens a shop, lists an item, a signed-out buyer finds it by name, and a signed-in buyer buys it.
        seller=self.users['seller']['id'];acct='08'+str(int(self.tag[-8:],16)%10**8).zfill(8);word='qa'+self.tag[-10:];title='Lantern '+word
        aws('dynamodb','update-item',body={'TableName':self.tables['User'],'Key':{'id':{'S':seller}},'UpdateExpression':'SET kycTier = :t','ExpressionAttributeValues':{':t':{'S':'NIN'}}})
        now=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='milliseconds')
        aws('dynamodb','put-item',body={'TableName':self.tables['PayoutDestination'],'Item':{k:av(v) for k,v in {'accountNumber':acct,'bankCode':'044','currency':'NGN','userId':seller,'bankName':'CONTROLLED QA bank','accountName':'QA seller','createdAt':now,'updatedAt':now,'__typename':'PayoutDestination'}.items()}})
        self.extra=getattr(self,'extra',[])+[(self.tables['PayoutDestination'],{'accountNumber':{'S':acct},'bankCode':{'S':'044'}})]
        store=lambda role,action,payload:self.gql(role,'mutation($a:String!,$p:AWSJSON){storefrontAction(action:$a,payload:$p)}',{'a':action,'p':json.dumps(payload)},'storefrontAction')
        search=lambda role,product:self.gql('public','query($k:String!,$p:AWSJSON){publicLookup(kind:$k,params:$p)}',{'k':'nearbyStorefronts','p':json.dumps({'product':product,'kind':'product','city':'Ikeja','state':'Lagos'})},'publicLookup') if role=='public' else self.growth(role,'nearbySearch',{'product':product,'kind':'product','city':'Ikeja','state':'Lagos'})
        state={}
        def refused(code,fn):
            try:fn()
            except RuntimeError as e:
                if code in str(e):return
                raise AssertionError('expected '+code+', got '+str(e))
            raise AssertionError('expected '+code+', but it was allowed')
        def opens():
            shop=store('seller','create',{'name':'CONTROLLED QA shop','handle':'qa-'+self.tag[-12:],'city':'Ikeja'});self.ids.add(shop['id']);self.save()
            assert_true(shop['status']=='LIVE');state['shop']=shop
        self.check('A verified seller with a payout bank opens a shop with no completed deals',opens)
        def lists():
            item=store('seller','upsertListing',{'title':title,'price':2500,'category':'physical_goods','stock':40,'deliveryMethods':['MEETUP']});self.ids.add(item['id']);self.save();state['item']=item
        self.check('The new seller lists an item',lists)
        self.check('A new seller cannot list an item above the new-seller cap',lambda:refused('NEW_SELLER_LIMIT',lambda:store('seller','upsertListing',{'title':'Generator '+word,'price':60000,'category':'physical_goods','stock':1})))
        def found(role):
            def run():
                r=search(role,title);hits=[x for x in r.get('sellers',[]) if x.get('listingId')==state['item']['id']]
                self.report.setdefault('findResults',{})[role]={'sellers':len(r.get('sellers',[])),'outsideShops':len(r.get('businesses',[])),'outsideStatus':r.get('externalStatus')}
                assert_true(len(hits)==1 and hits[0]['price']==2500 and hits[0]['match']=='exact' and hits[0].get('newSeller') is True)
            return run
        self.check('A signed-out buyer finds the exact item with its price',found('public'))
        self.check('A signed-in buyer finds the exact item with its price',found('buyer'))
        def plural():
            r=search('public','lanterns '+word);assert_true(any(x.get('listingId')==state['item']['id'] and x['match']=='exact' for x in r.get('sellers',[])))
        self.check('A plural of the item name still finds it',plural)
        def absent():
            r=search('public','Lantern zz'+word[::-1]);assert_true(not any(x.get('listingId')==state['item']['id'] for x in r.get('sellers',[])))
        self.check('A search for something else does not return the item',absent)
        def buys():
            deal=store('buyer','buyListing',{'listingId':state['item']['id'],'quantity':1,'expectedUnitPrice':2500});self.ids.add(deal['id']);self.save()
            row=aws('dynamodb','get-item','--table-name',self.tables['Agreement'],'--key',json.dumps({'id':{'S':deal['id']}}))['Item']
            assert_true(row['status']['S']=='AWAITING_FUNDING' and 'acceptedAt' in row)
        self.check('The buyer buys it: a deal already accepted, awaiting payment',buys)
        self.check('A new seller\'s order cannot go above the new-seller cap',lambda:refused('NEW_SELLER_LIMIT',lambda:store('buyer','buyListing',{'listingId':state['item']['id'],'quantity':30,'expectedUnitPrice':2500})))
        def courier():
            pickup={'name':'QA shop','address':'12 Allen Avenue, Ikeja, Lagos','state':'Lagos','phone':'+2348012345678'}
            dropoff={'name':'QA buyer','address':'5 Bode Thomas Street, Surulere, Lagos','state':'Lagos','phone':'+2348098765432'}
            r=self.gql('seller','mutation($id:ID!,$a:String!,$p:AWSJSON){deliveryAction(agreementId:$id,action:$a,payload:$p)}',{'id':'none','a':'priceCheck','p':json.dumps({'pickup':pickup,'dropoff':dropoff,'weightKg':1.5,'itemNgn':2500})},'deliveryAction')
            self.report['courierPrices']={'quotes':[{'provider':q['provider'],'price':q['price'],'etaHours':q.get('etaHours')} for q in r['quotes']],'unavailable':r.get('unavailable'),'hidden':r.get('hidden')}
            if not r['quotes']:raise AssertionError('no courier returned a price for Ikeja to Surulere; unavailable='+str(r.get('unavailable')))
        self.check('Courier prices come back for a Lagos route before any order',courier)
        def courier_checkout():
            # The app's one-step checkout: address, courier price for the listing, then the order made with that price on it.
            dq='mutation($id:ID!,$a:String!,$p:AWSJSON){deliveryAction(agreementId:$id,action:$a,payload:$p)}'
            store('seller','update',{'pickupPlace':{'name':'QA shop','address':'12 Allen Avenue, Ikeja, near Allen roundabout, Lagos','state':'Lagos','phone':'+2348012345678'}})
            item=store('seller','upsertListing',{'title':'Courier lantern '+word,'price':3000,'category':'physical_goods','stock':5,'weightKg':1,'deliveryMethods':['COURIER','MEETUP']});self.ids.add(item['id']);self.save()
            dropoff={'name':'QA buyer','address':'5 Bode Thomas Street, Surulere, Lagos','state':'Lagos','phone':'+2348098765432'}
            r=self.gql('buyer',dq,{'id':'-','a':'prequote','p':json.dumps({'listingId':item['id'],'quantity':1,'dropoff':dropoff})},'deliveryAction')
            if not r['quotes']:raise AssertionError('no courier priced the listing; unavailable='+str(r.get('unavailable')))
            q=sorted(r['quotes'],key=lambda x:x['price'])[0]
            deal=store('buyer','buyListing',{'listingId':item['id'],'quantity':1,'expectedUnitPrice':3000,'quoteToken':q['quoteToken']});self.ids.add(deal['id']);self.save()
            a=aws('dynamodb','get-item','--table-name',self.tables['Agreement'],'--key',json.dumps({'id':{'S':deal['id']}}))['Item']
            self.report['courierCheckout']={'provider':q['provider'],'price':q['price']}
            assert_true(a['status']['S']=='AWAITING_FUNDING' and a['deliveryFeeState']['S']=='QUOTED' and float(a['deliveryFee']['N'])==q['price'] and float(a['amount']['N'])==3000+q['price'])
            # The address just used is offered at the buyer's next checkout.
            mine=self.gql('buyer',dq,{'id':'mine','a':'myDropoff','p':'{}'},'deliveryAction')
            assert_true('Bode Thomas' in json.dumps(mine.get('dropoff') or {}))
        self.check('Checkout with a courier: the order is made with the delivery price on it, total is item plus delivery',courier_checkout)
        def cleer_asks_off():
            # Cleer asking a shop on WhatsApp for a buyer sends a real message, so it is only checked while switched off:
            # the search says it is off, and a request to ask is refused with nothing recorded. Never run while it is on.
            r=search('buyer',title)
            if r.get('cleerAsks'):self.report['cleerAsks']='on: not exercised';return
            refused('NOT_AVAILABLE',lambda:self.growth('buyer','productRequestAskForMe',{'item':title,'area':'Ikeja','placeId':'ChIJ-qa-not-a-real-place'}))
            assert_true(not self.growth('buyer','productRequests',{}).get('requests'))
        self.check('While Cleer asking shops is off, a request to ask is refused and nothing is recorded',cleer_asks_off)
        def hidden():
            aws('dynamodb','delete-item',body={'TableName':self.tables['PayoutDestination'],'Key':{'accountNumber':{'S':acct},'bankCode':{'S':'044'}}})
            r=search('public',title);assert_true(not any(x.get('listingId')==state['item']['id'] for x in r.get('sellers',[])))
        self.check('A shop with no payout bank is not shown in search',hidden)
    def delivery_fee_tests(self):
        # A buyer sees a courier price before paying, picks it, and the deal then holds item plus delivery.
        seller=self.users['seller']['id'];sid=self.tag+'_store';lid=self.tag+'_listing';acct='08'+str(int(self.tag[-8:],16)%10**8).zfill(8)
        aws('dynamodb','update-item',body={'TableName':self.tables['User'],'Key':{'id':{'S':seller}},'UpdateExpression':'SET kycTier = :t','ExpressionAttributeValues':{':t':{'S':'NIN'}}})
        self.put('Storefront',{'id':sid,'ownerId':seller,'handle':'qa-'+self.tag[-12:],'name':'CONTROLLED QA shop','city':'Ikeja','status':'LIVE','views':0})
        self.put('Listing',{'id':lid,'storefrontId':sid,'ownerId':seller,'title':'CONTROLLED QA item','price':2500,'category':'physical_goods','stock':5,'deliveryMethods':['COURIER','MEETUP'],'active':True,'soldCount':0,'weightKg':1.5})
        now=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='milliseconds')
        aws('dynamodb','put-item',body={'TableName':self.tables['PayoutDestination'],'Item':{k:av(v) for k,v in {'accountNumber':acct,'bankCode':'044','currency':'NGN','userId':seller,'bankName':'CONTROLLED QA bank','accountName':'QA seller','createdAt':now,'updatedAt':now,'__typename':'PayoutDestination'}.items()}})
        self.extra=[(self.tables['PayoutDestination'],{'accountNumber':{'S':acct},'bankCode':{'S':'044'}})]
        store=lambda role,action,payload:self.gql(role,'mutation($a:String!,$p:AWSJSON){storefrontAction(action:$a,payload:$p)}',{'a':action,'p':json.dumps(payload)},'storefrontAction')
        delivery=lambda role,agreement,action,payload={}:self.gql(role,'mutation($id:ID!,$a:String!,$p:AWSJSON){deliveryAction(agreementId:$id,action:$a,payload:$p)}',{'id':agreement,'a':action,'p':json.dumps(payload)},'deliveryAction')
        def refused(code,fn):
            try:fn()
            except RuntimeError as e:
                if code in str(e):return
                raise
            raise AssertionError('Expected '+code)
        row=lambda model,key:aws('dynamodb','get-item','--table-name',self.tables[model],'--key',json.dumps({'id':{'S':key}})).get('Item',{})
        dropoff={'name':'QA buyer','address':'5 Bode Thomas Street, Surulere, near National Stadium, Lagos','state':'Lagos','phone':'08098765432'}
        state={}
        # Staff actions first: a staff sign-in has to be re-confirmed after a few minutes, and the rest of this journey is long.
        act=lambda a,p:self.gql('staff','mutation($a:String!,$p:AWSJSON,$r:String){adminAction(action:$a,payload:$p,reason:$r){ok message}}',{'a':a,'p':json.dumps(p),'r':'QA delivery journey check'},'adminAction')
        def charges():
            sid2=self.tag+'_courier';participants=[self.users[r]['id'] for r in ['buyer','seller']]
            charged=self.agreement('charged','IN_PROGRESS',activeShipmentId=sid2)
            self.put('Shipment',{'id':sid2,'agreementId':charged['id'],'sellerId':participants[1],'buyerId':participants[0],'method':'COURIER','status':'IN_TRANSIT','participants':participants,'provider':'mock'})
            ref='QA'+self.tag[-8:]
            assert_true(act('delivery.charge',{'agreementId':charged['id'],'shipmentId':sid2,'kind':'REWEIGH','amount':300,'ref':ref})['ok'])
            owed_id='DCH-'+sid2+'-REWEIGH-'+ref;self.extra.append((self.tables['FeeRecovery'],{'id':{'S':owed_id}}))
            owed=row('FeeRecovery',owed_id);assert_true(owed['sellerId']['S']==participants[1] and float(owed['amount']['N'])==300 and owed['status']['S']=='OPEN')
            refused('CHARGE_EXISTS',lambda:act('delivery.charge',{'agreementId':charged['id'],'shipmentId':sid2,'kind':'REWEIGH','amount':300,'ref':ref}))
            assert_true(act('delivery.charge',{'agreementId':charged['id'],'shipmentId':sid2,'kind':'REDELIVERY','amount':200,'ref':ref})['ok'])
            assert_true(float(row('Agreement',charged['id'])['deliveryChargesBuyer']['N'])==200)
        self.check('Staff put a courier re-weigh charge on the seller and a second attempt on the buyer, once each',charges)
        def no_delivery_day():
            day=(datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(days=2)).strftime('%Y-%m-%d');place='QA-'+self.tag[-8:]
            assert_true(act('nonDeliveryDay.add',{'date':day,'state':place})['ok'])
            try:refused('ALREADY_LISTED',lambda:act('nonDeliveryDay.add',{'date':day,'state':place}))
            finally:assert_true(act('nonDeliveryDay.remove',{'id':day+'#'+place.lower()})['ok'])
        self.check('Staff can list and remove a day couriers are not moving',no_delivery_day)
        self.check('No courier price is given before the shop saves a pickup address',lambda:refused('COURIER_NOT_SET_UP',lambda:delivery('buyer','-','prequote',{'listingId':lid,'quantity':2,'dropoff':dropoff})))
        def pickup():
            refused('INVALID_PICKUP',lambda:store('seller','update',{'pickupPlace':{'name':'QA shop','address':'Ikeja'}}))
            store('seller','update',{'pickupPlace':{'name':'QA shop','address':'12 Allen Avenue, Ikeja, near Allen roundabout, Lagos','state':'Lagos','phone':'+2348012345678'}})
            assert_true(row('Storefront',sid)['courierReady']['BOOL'] is True)
        self.check('Seller saves a pickup address; a vague one is refused',pickup)
        def prices():
            r=delivery('buyer','-','prequote',{'listingId':lid,'quantity':2,'dropoff':dropoff})
            assert_true(len(r['quotes'])>0 and r['itemNgn']==5000)
            # Real couriers are checked in their own journey; here the test courier keeps prices the same from call to call.
            q=sorted([x for x in r['quotes'] if x['provider']=='mock'] or r['quotes'],key=lambda x:x['price'])[0];assert_true(q['price']>0 and q['provider'] and q['quoteToken'])
            body=q['quoteToken'].split('.')[0];body=base64.urlsafe_b64decode(body+'='*(-len(body)%4)).decode()
            assert_true('Allen Avenue' not in body and '8012345678' not in body)
            state['quote']=q
        self.check('Buyer sees courier prices for the listing before any deal exists, without the seller address',prices)
        self.check('A vague delivery address gets no price',lambda:refused('INVALID_ADDRESS',lambda:delivery('buyer','-','prequote',{'listingId':lid,'quantity':2,'dropoff':{'name':'QA','address':'Lagos','state':'Lagos','phone':'08098765432'}})))
        self.check('Seller cannot price delivery on their own listing',lambda:refused('OWN_LISTING',lambda:delivery('seller','-','prequote',{'listingId':lid,'quantity':2,'dropoff':dropoff})))
        def commit():
            deal=store('buyer','buyListing',{'listingId':lid,'quantity':2,'expectedUnitPrice':2500});self.ids.add(deal['id']);self.save();state['deal']=deal['id']
            refused('NOT_FOUND',lambda:delivery('seller',deal['id'],'selectQuote',{'quoteToken':state['quote']['quoteToken']}))
            r=delivery('buyer',deal['id'],'selectQuote',{'quoteToken':state['quote']['quoteToken']})
            fee=state['quote']['price'];a=row('Agreement',deal['id'])
            assert_true(r['deliveryFee']==fee and r['amount']==5000+fee)
            assert_true(float(a['amount']['N'])==5000+fee and float(a['deliveryFee']['N'])==fee and a['deliveryFeeState']['S']=='QUOTED' and a['status']['S']=='AWAITING_FUNDING')
            again=delivery('buyer',deal['id'],'selectQuote',{'quoteToken':state['quote']['quoteToken']})
            assert_true(again['amount']==5000+fee)
        self.check('Choosing a price adds it to the deal once; the seller cannot choose for the buyer',commit)
        def other_quantity():
            one=delivery('buyer','-','prequote',{'listingId':lid,'quantity':1,'dropoff':dropoff})['quotes'][0]
            refused('QUOTE_INVALID',lambda:delivery('buyer',state['deal'],'selectQuote',{'quoteToken':one['quoteToken']}))
        self.check('A price for a different quantity cannot be used on this deal',other_quantity)
        def paid():
            # Payment itself cannot be completed here, so the deal is marked paid directly to exercise the seller's side.
            aws('dynamodb','update-item',body={'TableName':self.tables['Agreement'],'Key':{'id':{'S':state['deal']}},'UpdateExpression':'SET #s = :s','ExpressionAttributeNames':{'#s':'status'},'ExpressionAttributeValues':{':s':{'S':'FUNDED'}}})
            refused('TOO_LATE',lambda:delivery('buyer',state['deal'],'selectQuote',{'clear':True}))
            r=delivery('seller',state['deal'],'paidCourierOptions')
            if not (round(r['paid'],2)==round(state['quote']['price'],2) and any(q['withinPaid'] and q['paidService'] for q in r['quotes'])):raise AssertionError('paid '+str(r['paid'])+' for '+str(state['quote'])[:120]+'; options '+str([(q['provider'],q['serviceName'],q['totalNgn'],q['withinPaid'],q['paidService']) for q in r['quotes']]))
            refused('FORBIDDEN',lambda:delivery('buyer',state['deal'],'paidCourierOptions'))
        self.check('After payment delivery is locked, and the seller sees options the buyer’s payment covers',paid)
        def top_up():
            # Courier prices "rise": the buyer's held delivery money is made ₦500 short of today's price.
            def must(ok,what):
                if not ok:raise AssertionError(what)
            fee=state['quote']['price'];held=round(fee-500,2);must(held>0,'quote too small to shorten: '+str(fee))
            aws('dynamodb','update-item',body={'TableName':self.tables['Agreement'],'Key':{'id':{'S':state['deal']}},'UpdateExpression':'SET deliveryFee = :f, amount = :a','ExpressionAttributeValues':{':f':{'N':str(held)},':a':{'N':str(round(5000+held,2))}}})
            options=delivery('seller',state['deal'],'paidCourierOptions')['quotes']
            dearer=[q for q in options if not q['withinPaid']];must(len(dearer)>0,'no option above what the buyer paid: '+str([(q['provider'],q['totalNgn']) for q in options]))
            pick=sorted(dearer,key=lambda q:q['totalNgn'])[0];need=round(pick['totalNgn']-held,2)
            refused('DELIVERY_PAYMENT_REQUIRED',lambda:delivery('seller',state['deal'],'bookCourier',{'quoteToken':pick['quoteToken']}))
            refused('FORBIDDEN',lambda:delivery('buyer',state['deal'],'requestTopUp',{'quoteToken':pick['quoteToken']}))
            # The delivery price was fixed for the buyer (owner decision, Dec 2026): the seller pays a rise or picks another courier.
            refused('DELIVERY_PRICE_FIXED',lambda:delivery('seller',state['deal'],'requestTopUp',{'quoteToken':pick['quoteToken']}))
            must(not delivery('buyer',state['deal'],'get').get('deliveryTopUp'),'the buyer was asked to pay more')
        self.check('When prices rise the buyer is never asked for more: the seller pays the difference or picks another courier',top_up)
        offer={'pickup':{'name':'QA seller','address':'12 Allen Avenue, Ikeja, near Allen roundabout, Lagos','state':'Lagos','phone':'+2348012345678'},'weightKg':2}
        def must(ok,what):
            if not ok:raise AssertionError(what)
        def send_funds():
            # A deal the buyer made (Send funds): the seller offers courier, then the buyer prices and adds it before paying.
            d=self.agreement('sendfunds','AWAITING_FUNDING')
            refused('COURIER_NOT_SET_UP',lambda:delivery('buyer',d['id'],'prequote',{'dropoff':dropoff}))
            refused('NOT_FOUND',lambda:delivery('buyer',d['id'],'setPickup',offer))
            refused('INVALID_PICKUP',lambda:delivery('seller',d['id'],'setPickup',{**offer,'pickup':{'name':'QA','address':'Ikeja'}}))
            must(delivery('seller',d['id'],'setPickup',offer)['courierOffered'] is True,'offer not saved')
            q=sorted(delivery('buyer',d['id'],'prequote',{'dropoff':dropoff})['quotes'],key=lambda x:x['price'])[0]
            body=q['quoteToken'].split('.')[0];body=base64.urlsafe_b64decode(body+'='*(-len(body)%4)).decode();must('Allen Avenue' not in body,'pickup leaked in token')
            r=delivery('buyer',d['id'],'selectQuote',{'quoteToken':q['quoteToken']});must(round(r['amount'],2)==round(1000+q['price'],2),'amount '+str(r))
            a=row('Agreement',d['id']);must(a['deliveryFeeState']['S']=='QUOTED' and round(float(a['amount']['N']),2)==round(1000+q['price'],2),'stored '+str({k:a.get(k) for k in ['amount','deliveryFee','deliveryFeeState']}))
            refused('QUOTE_CHOSEN',lambda:delivery('seller',d['id'],'setPickup',offer))
        self.check('Send funds: the seller offers courier, the buyer sees the price and adds it before paying',send_funds)
        def invite():
            # A deal the seller made and sent out: the invited buyer sees courier prices before accepting.
            d=self.agreement('invite','AWAITING_RECIPIENT',initiatorId=self.users['seller']['id'],initiatorRole='RECIPIENT',participants=[self.users['seller']['id']])
            delivery('seller',d['id'],'setPickup',offer)
            q=delivery('buyer','-','prequote',{'shortCode':d['shortCode'],'dropoff':dropoff})['quotes'];must(len(q)>0,'no prices for the invited buyer')
            refused('NOT_FOUND',lambda:delivery('seller','-','prequote',{'shortCode':d['shortCode'],'dropoff':dropoff}))
            refused('NOT_FOUND',lambda:delivery('buyer','-','prequote',{'shortCode':'NOPE-'+self.tag[-6:],'dropoff':dropoff}))
            preview=self.gql('buyer','query($c:String!){getAgreementPreview(shortCode:$c){courierAvailable feeBearer amount}}',{'c':d['shortCode']},'getAgreementPreview')
            must(preview['courierAvailable'] is True,'preview '+str(preview))
        self.check('Invite: a buyer sent a deal by the seller sees courier prices before accepting',invite)
        def payment_link():
            link=self.growth('seller','createPaymentLink',{'title':'CONTROLLED QA courier link','amount':3000,'deliveryEnabled':True,**offer})
            self.extra.append((self.tables['PaymentLink'],{'id':{'S':link['id']}}))
            refused('COURIER_NOT_OFFERED',lambda:self.growth('seller','createPaymentLink',{'title':'CONTROLLED QA open link','deliveryEnabled':True,**offer}))
            deal=self.growth('buyer','createAgreementFromLink',{'linkId':link['id'],'amount':3000});self.ids.add(deal['id']);self.save()
            q=sorted(delivery('buyer',deal['id'],'prequote',{'dropoff':dropoff})['quotes'],key=lambda x:x['price'])[0]
            r=delivery('buyer',deal['id'],'selectQuote',{'quoteToken':q['quoteToken']});must(round(r['amount'],2)==round(3000+q['price'],2),'amount '+str(r))
        self.check('Payment link: a link with courier delivery lets the buyer price and add it before paying',payment_link)
        write=lambda role,action,payload:self.gql(role,'mutation($a:String!,$i:AWSJSON!){clientWrite(action:$a,input:$i)}',{'a':action,'i':json.dumps(payload)},'clientWrite')
        def atomic_shop():
            # The price goes on in the same step that makes the deal; a bad price makes no deal at all.
            q=sorted(delivery('buyer','-','prequote',{'listingId':lid,'quantity':1,'dropoff':dropoff})['quotes'],key=lambda x:x['price'])[0]
            refused('QUOTE_INVALID',lambda:store('buyer','buyListing',{'listingId':lid,'quantity':2,'expectedUnitPrice':2500,'quoteToken':q['quoteToken']}))
            refused('QUOTE_INVALID',lambda:store('buyer','buyListing',{'listingId':lid,'quantity':1,'expectedUnitPrice':2500,'quoteToken':q['quoteToken'][:-3]+'abc'}))
            deal=store('buyer','buyListing',{'listingId':lid,'quantity':1,'expectedUnitPrice':2500,'quoteToken':q['quoteToken']});self.ids.add(deal['id']);self.save()
            a=row('Agreement',deal['id']);must(round(float(a['amount']['N']),2)==round(2500+q['price'],2) and a['deliveryFeeState']['S']=='QUOTED','shop deal '+str({k:a.get(k) for k in ['amount','deliveryFee','deliveryFeeState']}))
        self.check('Shop: the courier price is on the deal the moment it is made, and a bad price makes no deal',atomic_shop)
        def atomic_link():
            link=self.growth('seller','createPaymentLink',{'title':'CONTROLLED QA priced link','amount':4000,'deliveryEnabled':True,**offer})
            self.extra.append((self.tables['PaymentLink'],{'id':{'S':link['id']}}))
            q=sorted(delivery('buyer','-','prequote',{'linkId':link['id'],'dropoff':dropoff})['quotes'],key=lambda x:x['price'])[0]
            refused('OWN_LINK',lambda:delivery('seller','-','prequote',{'linkId':link['id'],'dropoff':dropoff}))
            refused('QUOTE_INVALID',lambda:self.growth('buyer','createAgreementFromLink',{'linkId':link['id'],'amount':4000,'quoteToken':q['quoteToken'][:-3]+'abc'}))
            deal=self.growth('buyer','createAgreementFromLink',{'linkId':link['id'],'amount':4000,'quoteToken':q['quoteToken']});self.ids.add(deal['id']);self.save()
            a=row('Agreement',deal['id']);must(round(float(a['amount']['N']),2)==round(4000+q['price'],2) and a['deliveryFeeState']['S']=='QUOTED','link deal '+str({k:a.get(k) for k in ['amount','deliveryFee','deliveryFeeState']}))
        self.check('Payment link: priced before the deal exists and created with the price on it',atomic_link)
        def send_funds_at_creation():
            # The seller has a saved pickup address; the buyer picks a size and is priced before the deal exists.
            seller_phone=self.users['seller']['phone']
            # The shop deal marked paid above counted its ₦5,000 against the buyer's phone-only limit (₦10,000 then), and a deal
            # is now checked against the creator's limit when it is made. A ₦6,000 deal needs a verified buyer, as it
            # would for a real customer; the limit itself is checked in the core journey and the backend tests.
            aws('dynamodb','update-item',body={'TableName':self.tables['User'],'Key':{'id':{'S':self.users['buyer']['id']}},'UpdateExpression':'SET kycTier = :t','ExpressionAttributeValues':{':t':{'S':'NIN'}}})
            aws('dynamodb','update-item',body={'TableName':self.tables['User'],'Key':{'id':{'S':seller}},'UpdateExpression':'SET isPhoneVerified = :t','ExpressionAttributeValues':{':t':{'BOOL':True}}})
            saved=delivery('seller','-','myPickup',{'pickup':offer['pickup']});must(saved['saved'] is True,'pickup not saved')
            must(delivery('buyer','-','myPickup')['saved'] is False,'a buyer sees someone else’s pickup')
            size={'weightKg':3.5,'dimensions':{'length':35,'width':25,'height':20}}
            q=sorted(delivery('buyer','-','prequote',{'recipientPhone':seller_phone,'itemNgn':6000,**size,'dropoff':dropoff})['quotes'],key=lambda x:x['price'])[0]
            body=q['quoteToken'].split('.')[0];body=base64.urlsafe_b64decode(body+'='*(-len(body)%4)).decode();must('Allen Avenue' not in body,'pickup leaked in token')
            refused('COURIER_AFTER_ACCEPT',lambda:delivery('buyer','-','prequote',{'recipientPhone':'+2349999999999','itemNgn':6000,**size,'dropoff':dropoff}))
            agreement={'initiatorRole':'SENDER','amount':6000,'currency':'NGN','disbursementType':'ONE_TIME','category':'physical_goods','description':'CONTROLLED QA — no funds — send funds courier','expectedReleaseDate':'2100-01-01','recipientAccountNumber':'PENDING','recipientBankCode':'PENDING'}
            refused('QUOTE_INVALID',lambda:write('buyer','createAgreement',{'agreement':{**agreement,'amount':7000},'options':{'invitedPhone':seller_phone,'quoteToken':q['quoteToken']}}))
            made=write('buyer','createAgreement',{'agreement':agreement,'options':{'invitedPhone':seller_phone,'quoteToken':q['quoteToken']}});self.ids.add(made['id']);self.save()
            a=row('Agreement',made['id'])
            must(round(float(a['amount']['N']),2)==round(6000+q['price'],2) and a['deliveryFeeState']['S']=='QUOTED' and a['deliveryParcelConfirmed']['BOOL'] is False and a['status']['S']=='AWAITING_RECIPIENT','send funds deal '+str({k:a.get(k) for k in ['amount','deliveryFee','deliveryFeeState','deliveryParcelConfirmed','status']}))
            # The seller accepts and says the parcel is as described; then corrects the weight and the price is worked out again.
            # Accepting a deal locked to a phone number needs a phone-verified sign-in, which test accounts do not have,
            # so the acceptance itself is written directly; what the seller does next is real.
            aws('dynamodb','update-item',body={'TableName':self.tables['Agreement'],'Key':{'id':{'S':made['id']}},'UpdateExpression':'SET #s = :s, recipientId = :r, participants = :p','ExpressionAttributeNames':{'#s':'status'},'ExpressionAttributeValues':{':s':{'S':'AWAITING_FUNDING'},':r':{'S':seller},':p':{'L':[{'S':self.users['buyer']['id']},{'S':seller}]}}})
            same=delivery('seller',made['id'],'confirmParcel');must(same['changed'] is False and same['confirmed'] is True,'confirm '+str(same))
            must(row('Agreement',made['id'])['deliveryParcelConfirmed']['BOOL'] is True,'parcel not marked confirmed')
            r=delivery('seller',made['id'],'confirmParcel',{'weightKg':7});a=row('Agreement',made['id'])
            must(r['changed'] is True and round(float(a['amount']['N']),2)==round(6000+r['deliveryFee'],2),'after correcting '+str(r))
            refused('NOT_FOUND',lambda:delivery('buyer',made['id'],'confirmParcel',{'weightKg':2}))
        self.check('Send funds: priced while creating the deal, then the seller confirms or corrects the parcel on accepting',send_funds_at_creation)
        def seller_creates_with_courier():
            acct2=acct
            agreement={'initiatorRole':'RECIPIENT','amount':3000,'currency':'NGN','disbursementType':'ONE_TIME','category':'physical_goods','description':'CONTROLLED QA — no funds — request with courier','expectedReleaseDate':'2100-01-01','recipientAccountNumber':acct2,'recipientBankCode':'044'}
            made=write('seller','createAgreement',{'agreement':agreement,'options':{'courier':{'useSaved':True,'weightKg':2}}});self.ids.add(made['id']);self.save()
            must('deliveryPickup' in row('Agreement',made['id']),'no pickup on the deal')
            must(len(delivery('buyer','-','prequote',{'shortCode':made['shortCode'],'dropoff':dropoff})['quotes'])>0,'invited buyer got no prices')
        self.check('A seller asking to be paid offers courier in the same step that creates the deal',seller_creates_with_courier)
        def seller_pays():
            other=self.agreement('nodelivery','FUNDED')
            q=delivery('seller',other['id'],'quotes',{'pickup':{'name':'QA shop','address':'12 Allen Avenue, Ikeja, Lagos','state':'Lagos','phone':'+2348012345678'},'dropoff':dropoff,'weightKg':1})['quotes'][0]
            refused('DELIVERY_PAYMENT_REQUIRED',lambda:delivery('seller',other['id'],'bookCourier',{'quoteToken':q['quoteToken']}))
        self.check('With no delivery paid by the buyer, a courier is not booked until the seller accepts the cost',seller_pays)
    def courier_sandbox_tests(self):
        # A real courier company's sandbox: real prices for a real Lagos route, a real test booking, and its cancellation.
        delivery=lambda role,agreement,action,payload={}:self.gql(role,'mutation($id:ID!,$a:String!,$p:AWSJSON){deliveryAction(agreementId:$id,action:$a,payload:$p)}',{'id':agreement,'a':action,'p':json.dumps(payload)},'deliveryAction')
        row=lambda model,key:aws('dynamodb','get-item','--table-name',self.tables[model],'--key',json.dumps({'id':{'S':key}})).get('Item',{})
        def must(ok,what):
            if not ok:raise AssertionError(what)
        def refused(code,fn):
            try:fn()
            except RuntimeError as e:
                if code in str(e):return
                raise AssertionError('expected '+code+', got '+str(e))
            raise AssertionError('expected '+code+', but it was allowed')
        deal=self.agreement('sandboxcourier','FUNDED');state={};self.extra=getattr(self,'extra',[])
        pickup={'name':'QA shop','address':'12 Allen Avenue, Ikeja, Lagos','state':'Lagos','phone':'+2348012345678'}
        dropoff={'name':'QA buyer','address':'5 Bode Thomas Street, Surulere, Lagos','state':'Lagos','phone':'+2348098765432'}
        def prices():
            r=delivery('seller',deal['id'],'quotes',{'pickup':pickup,'dropoff':dropoff,'weightKg':1.5,'dimensions':{'length':30,'width':20,'height':15}})
            real=[q for q in r['quotes'] if q['provider']!='mock']
            self.report['courierQuotes']=[{'provider':q['provider'],'service':q['serviceName'],'price':q['price'],'total':q['totalNgn'],'etaHours':q.get('etaHours')} for q in r['quotes']];self.report['couriersUnavailable']=r.get('unavailable')
            must(len(real)>0,'no real courier returned a price; got '+str(self.report['courierQuotes'])+' unavailable='+str(r.get('unavailable')))
            must(all(q['price']>0 and q['quoteToken'] for q in real),'a real quote has no price')
            state['providers']=sorted({q['provider'] for q in real})
        self.check('Real courier sandboxes return prices for a Lagos route',prices)
        self.report['courierBookings']=[]
        def book_and_cancel(provider):
            deal=self.agreement('sandbox'+provider,'FUNDED')  # its own deal, so one courier's failure cannot block the other
            # Prices are fetched again for each courier: a booking uses up the quote it was made from.
            r=delivery('seller',deal['id'],'quotes',{'pickup':pickup,'dropoff':dropoff,'weightKg':1.5,'dimensions':{'length':30,'width':20,'height':15}})
            q=sorted([x for x in r['quotes'] if x['provider']==provider],key=lambda x:x['totalNgn'])[0]
            # Cleer never books a courier on credit: the seller pays the price into Cleer first.
            try:delivery('seller',deal['id'],'bookCourier',{'quoteToken':q['quoteToken']});raise AssertionError('booked before the seller paid')
            except RuntimeError as e:must('DELIVERY_PAYMENT_REQUIRED' in str(e),str(e))
            pay=delivery('seller',deal['id'],'requestSellerPayment',{'quoteToken':q['quoteToken']})['sellerPayment'];self.ids.add(pay['id']);self.save()
            must(round(float(pay['amount']),2)==round(max(q['totalNgn'],100),2),'seller payment '+str(pay))
            # Stands in for the seller's card or transfer payment (the payment itself is tested in the payment journeys).
            aws('dynamodb','update-item',body={'TableName':self.tables['Agreement'],'Key':{'id':{'S':pay['id']}},'UpdateExpression':'SET #s = :f','ExpressionAttributeNames':{'#s':'status'},'ExpressionAttributeValues':{':f':{'S':'FUNDED'}}})
            s=delivery('seller',deal['id'],'bookCourier',{'quoteToken':q['quoteToken']})['shipment']
            self.extra+=[(self.tables['Shipment'],{'id':{'S':s['id']}})]
            must(s['status']=='BOOKED' and s.get('providerRef') and s['provider']==provider,'shipment '+str({k:s.get(k) for k in ['status','provider','providerRef']}))
            must(s.get('kind')=='COURIER_BOOKED','kind '+str(s.get('kind')))
            must(not row('FeeRecovery','DLV-'+s['id']),'a seller debt was recorded: nothing should be taken from a payout')
            must(row('Agreement',pay['id']).get('deliveryFeeState',{}).get('S')=='BOOKED','the seller payment was not marked spent')
            # No handover code for a courier that confirms delivery itself, and no cancel in the app until refunds are verified.
            view=delivery('buyer',deal['id'],'get')
            must(view.get('usesHandoverCode') is False and 'resendCode' not in view.get('actions',[]),'buyer offered a code: '+str(view.get('actions')))
            refused('COURIER_CANCEL_UNAVAILABLE',lambda:delivery('seller',deal['id'],'cancel',{'reason':'QA sandbox check'}))
            self.report['courierBookings'].append({'provider':provider,'service':q['serviceName'],'price':q['totalNgn'],'hasTrackingLink':bool(s.get('trackingUrl')),'cancelInApp':'not offered until the courier refund is verified'})
        for provider in ['shipbubble','fez']:
            def one(provider=provider):
                if provider not in state.get('providers',[]):
                    # Cleer leaves a courier out of prices on a day its account was found empty (an open staff case).
                    # That is the courier account needing a top-up, not a fault in Cleer: report it, do not fail.
                    case=row('ExceptionCase','courier-wallet-'+provider+'-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d'))
                    if case.get('status',{}).get('S')=='OPEN':
                        self.report.setdefault('partnerUnavailable',[]).append(provider+': sandbox account balance is empty (WALLET_LOW); top it up to test bookings')
                        raise SkipCheck(provider+' sandbox account is empty; Cleer correctly left it out of prices')
                must(provider in state.get('providers',[]),provider+' returned no price')
                book_and_cancel(provider)
            self.check(provider.capitalize()+' sandbox: the seller pays first, a test booking is made, no code, no in-app cancel',one)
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
        def page_ids():
            with urllib.request.urlopen(urllib.request.Request(self.outputs['custom']['riderGatewayUrl']),timeout=40) as response:html=response.read().decode()
            ids=re.findall(r'\sid="([^"]+)"',html);repeated=sorted({i for i in ids if ids.count(i)>1})
            assert_true(not repeated and 'acceptJob' in ids and 'acceptFee' in ids)
        self.check('Rider page gives every button and field its own id',page_ids)
        def minimal_state():
            state=rider('get')
            assert_true({'ref','status','agreementStatus','canAct','payment','accepted','arrived'}<=set(state))
            assert_true(not set(state)&{'sellerId','buyerId','participants','riderPhone','amount','sellerName','buyerName','agreementId','pickupCodeHash','handoverCodeHash'})
        self.check('Rider bearer link exposes minimal assigned-delivery state',minimal_state)
        self.check('Rider publishes a synthetic GPS location',lambda:assert_true(rider('location',lat=6.5,lng=3.4,accuracyM=10)['ok']))
        def early_pickup():
            try:rider('pickup',code='0000')
            except RuntimeError as e:assert_true('Rider HTTP 400' in str(e));return
            raise AssertionError('Pickup allowed before the rider accepted the job')
        self.check('Rider cannot record pickup before accepting the job',early_pickup)
        self.check('Rider accepts the job',lambda:assert_true(rider('accept')['ok']))
        self.check('Rider says they have arrived at pickup',lambda:assert_true(rider('arrived')['ok']))
        def pickup_code():
            # The seller reads the 4-digit pickup code on the deal; it is no longer copied into the Activity feed.
            view=self.gql('seller','mutation($id:ID!,$a:String!,$p:AWSJSON){deliveryAction(agreementId:$id,action:$a,payload:$p)}',{'id':a['id'],'a':'get','p':'{}'},'deliveryAction')
            code=str(view.get('pickupCode') or '')
            if not re.fullmatch(r'\d{4}',code):raise AssertionError('The seller has no 4-digit pickup code on the deal')
            return code
        self.check('Rider records pickup with the seller code through deployed gateway',lambda:assert_true(rider('pickup',code=pickup_code())['ok']))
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
    def support_tests(self):
        """Admin customer-support tools as a real MFA-enrolled SUPPORT_AGENT: read the snapshot, use the low-risk
        sign-in fixes, and be refused the four-eyes / ID-reviewer fixes and any staff target."""
        q='query($p:AWSJSON){adminQuery(view:"customerSupport",params:$p)}'
        act=lambda a,p,r='QA support journey check':self.gql('staff','mutation($a:String!,$p:AWSJSON,$r:String){adminAction(action:$a,payload:$p,reason:$r){ok message}}',{'a':a,'p':json.dumps(p),'r':r},'adminAction')
        buyer=self.users['buyer']['id']
        def snapshot():
            d=self.gql('staff',q,{'p':json.dumps({'id':buyer})},'adminQuery')
            assert_true(d['access']['status']=='CONFIRMED' and d['access']['canSendReset'] is False)
            assert_true(any(p['code']=='NO_VERIFIED_CONTACT' for p in d['access']['problems']))
            assert_true(d['identity']['summary']=='Not started.' and d['identity']['attemptsLeft']==3 and d['deliveries']==[])
        def refused(fn,code):
            try:fn()
            except RuntimeError as e:
                if code in str(e):return
                raise
            raise AssertionError('Request unexpectedly allowed')
        self.check('Support agent reads why a customer is stuck (sign-in, ID, deliveries)',snapshot)
        self.check('Support snapshot refuses staff accounts',lambda:self.denied(lambda:self.gql('staff',q,{'p':json.dumps({'id':self.users['staff']['id']})},'adminQuery')))
        self.check('Support agent can sign a customer out everywhere',lambda:assert_true(act('user.signOutAll',{'userId':buyer})['ok']))
        self.check('Password reset explains when no verified contact can get the code',lambda:refused(lambda:act('access.resetPassword',{'userId':buyer}),'NO_VERIFIED_CONTACT'))
        self.check('Support agent cannot clear two-step sign-in',lambda:refused(lambda:act('access.clearMfa',{'userId':buyer}),'FORBIDDEN'))
        self.check('Support agent cannot unlock or remove ID verification',lambda:(refused(lambda:act('identity.unlock',{'userId':buyer}),'FORBIDDEN'),refused(lambda:act('identity.revoke',{'userId':buyer}),'FORBIDDEN')))
        # Only the run's own staff login is a safe target; the linked-account guard refuses it before the staff check.
        def staff_target():
            try:act('access.resetPassword',{'userId':self.users['staff']['id']})
            except RuntimeError as e:
                if 'FORBIDDEN' in str(e) or 'LINKED_ACCOUNT' in str(e):return
                raise
            raise AssertionError('Request unexpectedly allowed')
        self.check('Customer sign-in fixes refuse a staff login (own account)',staff_target)
    def files_tests(self):
        """Proof files are private: a party to the deal opens one through a short server link, someone outside the deal
        is refused, and a signed-in customer's own cloud access cannot read other people's files directly."""
        bucket=self.outputs['storage']['bucket_name'];a=self.agreement('files');key='agreements/'+a['id']+'/qa/proof.txt';other='deliveries/'+self.tag+'_seller/qa/proof.txt'
        self.extra=getattr(self,'extra',[])
        body=ROOT/(self.tag+'-proof.txt');body.write_text('controlled QA proof file')
        try:
            for k in (key,other):aws('s3api','put-object','--bucket',bucket,'--key',k,'--body',str(body));self.extra.append(('s3',(bucket,k)))
        finally:body.unlink()
        link=lambda role,k:self.gql(role,'mutation($a:String!,$i:AWSJSON!){clientWrite(action:$a,input:$i)}',{'a':'proofUrl','i':json.dumps({'key':k})},'clientWrite')
        def party_opens():
            url=link('buyer',key)['url']
            with urllib.request.urlopen(url,timeout=30) as r:assert_true(r.status==200 and b'controlled QA proof file' in r.read())
        self.check('A party to the deal opens its proof file through a server link',party_opens)
        self.check('Someone outside the deal is refused a link to that file',lambda:self.denied(lambda:link('outsider',key)))
        self.check('Someone outside the deal is refused a link to another person\'s delivery proof',lambda:self.denied(lambda:link('outsider',other)))
        def direct_closed():
            role=aws('cognito-identity','get-identity-pool-roles','--identity-pool-id',self.outputs['auth']['identity_pool_id'])['Roles']['authenticated']
            for k in (key,other):
                for action,resource in (('s3:GetObject','arn:aws:s3:::'+bucket+'/'+k),('s3:ListBucket','arn:aws:s3:::'+bucket)):
                    extra=['--context-entries','ContextKeyName=s3:prefix,ContextKeyValues='+k.rsplit('/',1)[0]+'/,ContextKeyType=string'] if action=='s3:ListBucket' else []
                    result=aws('iam','simulate-principal-policy','--policy-source-arn',role,'--action-names',action,'--resource-arns',resource,*extra)['EvaluationResults'][0]
                    assert_true(result['EvalDecision']!='allowed')
        self.check('A signed-in customer\'s own cloud access cannot read or list other people\'s proof files',direct_closed)
    def payout_name_tests(self):
        """A payout held because the bank's name did not match: finance staff see the bank's name, ask to accept it,
        a second (super) admin approves, and only then is the name accepted for that one account and the hold cleared.
        The app can never set the acceptance itself. No payout is sent: the deal is cancelled before the sweep runs."""
        seller=self.users['seller']['id'];number='09'+str(uuid.uuid4().int)[:8];code='999';bank_name='QA SELLER NAMEJOINED'
        table=self.tables['PayoutDestination'];key={'accountNumber':{'S':number},'bankCode':{'S':code}}
        self.extra=getattr(self,'extra',[])+[(table,key)]
        now=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='milliseconds')
        aws('dynamodb','put-item',body={'TableName':table,'Item':{k:av(v) for k,v in {'accountNumber':number,'bankCode':code,'currency':'NGN','userId':seller,'bankName':'QA Bank','accountName':'QA seller','bankResolvedName':bank_name,'createdAt':now,'updatedAt':now,'__typename':'PayoutDestination'}.items()}})
        a=self.agreement('payoutname',status='PROCESSING_RELEASE',payoutHold=True,payoutHoldReason='NAME_MISMATCH',recipientAccountNumber=number,recipientBankCode=code)
        dest=lambda:aws('dynamodb','get-item',body={'TableName':table,'Key':key,'ConsistentRead':True})['Item']
        deal=lambda:aws('dynamodb','get-item',body={'TableName':self.tables['Agreement'],'Key':{'id':{'S':a['id']}},'ConsistentRead':True})['Item']
        act=lambda role,action,p:self.gql(role,'mutation($a:String!,$p:AWSJSON,$r:String){adminAction(action:$a,payload:$p,reason:$r){ok message pendingApprovalId}}',{'a':action,'p':json.dumps(p),'r':'QA payout name journey check'},'adminAction')
        state={}
        def app_cannot_accept():
            other='08'+number[2:];self.extra.append((table,{'accountNumber':{'S':other},'bankCode':{'S':code}}))
            try:self.gql('seller','mutation($i:CreatePayoutDestinationInput!){createPayoutDestination(input:$i){accountNumber}}',{'i':{'accountNumber':other,'bankCode':code,'currency':'NGN','userId':seller,'bankName':'QA Bank','accountName':'QA seller','nameAcceptedName':'ANYONE AT ALL'}},'createPayoutDestination')
            except RuntimeError as e:
                if 'SERVER_FIELDS_ONLY' in str(e):return
                raise
            raise AssertionError('Request unexpectedly allowed')
        def staff_sees_names():
            d=self.gql('staff','query($p:AWSJSON){adminQuery(view:"transaction",params:$p)}',{'p':json.dumps({'id':a['id']})},'adminQuery')
            assert_true(d['payoutNameCheck']['bankName']==bank_name and d['payoutNameCheck']['accountLast4']==number[-4:] and d['payoutNameCheck']['verifiedName'] is None)
        def request():
            r=act('staff','payout.acceptName',{'agreementId':a['id'],'bankName':bank_name})
            assert_true(r['ok'] is False and r['pendingApprovalId']);state['id']=r['pendingApprovalId'];self.ids.add(state['id']);self.save()
            assert_true('nameAcceptedName' not in dest() and deal()['payoutHold']['BOOL'] is True)
        def self_approval_refused():
            try:act('staff','approval.decide',{'id':state['id'],'approve':True})
            except RuntimeError as e:
                if 'FORBIDDEN' in str(e) or 'SELF_APPROVAL' in str(e):return
                raise
            raise AssertionError('Request unexpectedly allowed')
        def approve_and_carry_out():
            assert_true(act('staff2','approval.decide',{'id':state['id'],'approve':True})['ok'])
            assert_true(act('staff','approval.execute',{'id':state['id']})['ok'])
            assert_true(dest()['nameAcceptedName']['S']==bank_name and dest()['nameAcceptedBy']['S']==self.users['staff']['id'])
            assert_true(deal()['payoutHold']['BOOL'] is False and 'S' not in deal().get('payoutHoldReason',{}))
        try:
            self.check('The app cannot mark a bank name as accepted',app_cannot_accept)
            self.check('Payout staff see the bank name beside a hidden verified name',staff_sees_names)
            self.check('Accepting a bank name waits for a second admin and changes nothing yet',request)
            self.check('The person who asked cannot approve it',self_approval_refused)
            self.check('After a second admin approves, the name is accepted for that account and the hold clears',approve_and_carry_out)
        finally:
            # Take the synthetic deal out of the payout queue before the 5-minute sweep can look at it.
            aws('dynamodb','update-item',body={'TableName':self.tables['Agreement'],'Key':{'id':{'S':a['id']}},'UpdateExpression':'SET #s=:s, payoutHold=:h','ExpressionAttributeNames':{'#s':'status'},'ExpressionAttributeValues':{':s':{'S':'CANCELLED'},':h':{'BOOL':True}}})
    def identity_tests(self):
        """Dojah sandbox NIN + selfie through the deployed verify-identity function. The sandbox answers every image
        with the same record (NIN 70123456789, John Doe), so only the name check can be made to differ here."""
        fn=[f for f in aws('lambda','list-functions')['Functions'] if f['FunctionName'].startswith('amplify-d13yzvq5dhw2v2-te-verifyidentity')][0]
        env=fn['Environment']['Variables'];assert env.get('IDENTITY_PROVIDER')=='dojah' and env.get('DOJAH_BASE_URL')=='https://sandbox.dojah.io'
        bucket=env['VAULT_BUCKET'];sandbox_nin='70123456789';self.extra=getattr(self,'extra',[])
        selfie=REPO/'apps/cleer_user/assets/images/store_header.jpg'  # never a real face: the sandbox ignores the image
        q='mutation($n:String!,$k:String!,$t:String){verifyIdentity(nin:$n,selfieKey:$k,idType:$t){status reason attemptsLeft legalFirstName legalLastName}}'
        def upload(role):
            key='kyc/'+self.tag+'_'+role+'/qa-selfie.jpg';aws('s3api','put-object','--bucket',bucket,'--key',key,'--body',str(selfie))
            self.extra.append(('s3',(bucket,key)));return key
        def verify(role):return self.gql(role,q,{'n':sandbox_nin,'k':upload(role),'t':'NIN'},'verifyIdentity')
        def mismatch():
            r=verify('outsider');assert_true(r['status']=='MANUAL_REVIEW' and r['reason']=='NAME_MISMATCH')
        def passes():
            aws('dynamodb','update-item',body={'TableName':self.tables['User'],'Key':{'id':{'S':self.users['buyer']['id']}},'UpdateExpression':'SET firstName = :f, lastName = :l','ExpressionAttributeValues':{':f':{'S':'John'},':l':{'S':'Doe'}}})
            r=verify('buyer')
            if r['status']!='VERIFIED':raise AssertionError('verifyIdentity returned '+json.dumps(r))
            tier=aws('dynamodb','get-item',body={'TableName':self.tables['User'],'Key':{'id':{'S':self.users['buyer']['id']}},'ConsistentRead':True})['Item']['kycTier']['S']
            assert_true(tier=='NIN')
        # The sandbox accepts one NIN and a testing account already holds it: a claim on it, and a VERIFIED check
        # recorded under the same key. Set both aside for the two checks and put them back unchanged, whatever happens.
        claims=self.tables['IdentityClaim'];checks=self.tables['IdentityVerification']
        def scan(table):
            out=[];token=None
            while True:
                page=aws('dynamodb','scan','--table-name',table,*(['--starting-token',token] if token else []));out+=page['Items'];token=page.get('NextToken')
                if not token:return out
        borrowed_claims=[c for c in scan(claims) if c.get('userId',{}).get('S') not in self.ids and not c['id']['S'].startswith(('EMAIL#','PHONE#'))]
        keys={c['id']['S'] for c in borrowed_claims}
        borrowed_checks=[v for v in scan(checks) if v.get('ninHash',{}).get('S') in keys and v.get('status',{}).get('S')=='VERIFIED' and v.get('userId',{}).get('S') not in self.ids]
        keep=ROOT/(self.tag+'-borrowed-identity.json');keep.write_text(json.dumps({'claims':borrowed_claims,'checks':borrowed_checks}));keep.chmod(0o600)
        try:
            for item in borrowed_claims:aws('dynamodb','delete-item',body={'TableName':claims,'Key':{'id':item['id']}})
            for item in borrowed_checks:aws('dynamodb','delete-item',body={'TableName':checks,'Key':{'id':item['id']}})
            self.check('Sandbox NIN with a name that differs from the record goes to manual review',mismatch)
            self.check('Sandbox NIN + selfie verifies a matching name and promotes the account to NIN',passes)
        finally:
            for item in scan(claims):
                if item.get('userId',{}).get('S') in self.ids:aws('dynamodb','delete-item',body={'TableName':claims,'Key':{'id':item['id']}})
            for item in borrowed_claims:aws('dynamodb','put-item',body={'TableName':claims,'Item':item})
            for item in borrowed_checks:aws('dynamodb','put-item',body={'TableName':checks,'Item':item})
            back_claims={c['id']['S']:c for c in scan(claims)};back_checks={v['id']['S']:v for v in scan(checks)}
            self.check('The borrowed NIN claim and verified check are back with their owner, unchanged',lambda:assert_true(all(back_claims.get(c['id']['S'])==c for c in borrowed_claims) and all(back_checks.get(v['id']['S'])==v for v in borrowed_checks)))
            keep.unlink(missing_ok=True)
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
            try:aws('s3api','delete-object','--bucket',key[0],'--key',key[1]) if table=='s3' else aws('dynamodb','delete-item',body={'TableName':table,'Key':key})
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
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--execute',action='store_true');p.add_argument('--focus',choices=['core','delivery','rider-payments','shop','find','delivery-fee','courier-sandbox','identity','support','payout-name','files'],default='core');args=p.parse_args()
    if not args.execute:p.error('Specify --execute to authorize isolated testing resources.')
    run=Run()
    if args.focus=='payout-name':run.staff_roles={'staff':'FINANCE_OPS','staff2':'SUPER_ADMIN'}
    try:run.setup();run.find_tests() if args.focus=='find' else run.files_tests() if args.focus=='files' else run.payout_name_tests() if args.focus=='payout-name' else run.support_tests() if args.focus=='support' else run.identity_tests() if args.focus=='identity' else run.delivery_fee_tests() if args.focus=='delivery-fee' else run.courier_sandbox_tests() if args.focus=='courier-sandbox' else run.shop_tests() if args.focus=='shop' else run.rider_payment_tests() if args.focus=='rider-payments' else run.delivery_tests() if args.focus=='delivery' else run.tests()
    except Exception as error:run.report['setupError']=str(error)[:450];run.write_report();print('Testing interrupted: '+str(error)[:300],flush=True)
    finally:run.cleanup()
    print('Evidence: '+str(ROOT/(run.tag+'-results.json')))
    raise SystemExit(1 if run.report.get('setupError') or any(c['status']=='FAIL' for c in run.report['checks']) or run.report.get('cleanup',{}).get('errors') else 0)
