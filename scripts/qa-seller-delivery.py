#!/usr/bin/env python3
"""Step-by-step QA of the delivery flow on TESTING, through the real API the app uses.
  A. Buyer makes the deal with their address -> seller taps Accept -> seller prices from their pickup and picks
     -> the deal waits for payment with the fee in it; the seller can't read the address.
  B. The buyer changes the address before paying -> the price is cleared -> the seller chooses "deliver myself".
  C. Seller makes the deal with a pickup -> buyer joins and adds the address -> seller picks -> buyer can pay.
  D. Parcel abroad -> seller enters a DHL price with proof -> once paid the seller sees the address and adds tracking.
  E. Paying by transfer: any amount other than the deal total with the buyer's fee is refused (no transfer is made).
  F. Seller's own rider with a fee: capped at the cheapest courier, added to what the buyer pays.
  G. Own rider couldn't deliver: the parcel goes back, release is held, staff get a case, the seller confirms it's back.
  H. Rider page after pickup: the buyer's address shows for a seller-ordered rider, a reload works, the link lasts a week.
  I. Accepting with a bank account in someone else's name is refused before anything is saved.
Uses the same isolated accounts, no-OTP and cleanup rules as test-testing-journeys.py (imported from it). No money
moves: "paid" is set directly on the run's own deal. Usage: python3 scripts/qa-seller-delivery.py --execute
"""
import datetime, hashlib, importlib.util, json, pathlib, re, sys, base64, urllib.error, urllib.request
spec = importlib.util.spec_from_file_location('journeys', pathlib.Path(__file__).with_name('test-testing-journeys.py'))
J = importlib.util.module_from_spec(spec); spec.loader.exec_module(J)
aws, av, assert_true = J.aws, J.av, J.assert_true

HOME = {'name': 'QA Buyer', 'address': '5 Bode Thomas Street, Surulere, near the stadium', 'state': 'Lagos', 'phone': '08098765432'}
MOVED = {'name': 'QA Buyer', 'address': '3 Abeokuta Road, Sango Ota', 'state': 'Ogun', 'phone': '08098765432'}
PICKUP = {'name': 'QA Seller', 'address': '12 Allen Avenue, Ikeja', 'state': 'Lagos', 'phone': '08012345678'}

def need(cond, why):
    if not cond: raise AssertionError(why)

class QA(J.Run):
    def __init__(self):
        super().__init__(); self.staff_roles = {}
    def write(self, role, action, payload):
        return self.gql(role, 'mutation($a:String!,$i:AWSJSON!){clientWrite(action:$a,input:$i)}', {'a': action, 'i': json.dumps(payload)}, 'clientWrite')
    def delivery(self, role, agreement, action, payload=None):
        return self.gql(role, 'mutation($id:ID!,$a:String!,$p:AWSJSON){deliveryAction(agreementId:$id,action:$a,payload:$p)}', {'id': agreement, 'a': action, 'p': json.dumps(payload or {})}, 'deliveryAction')
    def row(self, agreement):
        item = aws('dynamodb', 'get-item', '--table-name', self.tables['Agreement'], '--key', json.dumps({'id': {'S': agreement}}))['Item']
        out = {}
        for k, v in item.items():
            out[k] = v.get('S', v.get('N', v.get('BOOL')))
            if 'N' in v: out[k] = float(v['N'])
            if 'NULL' in v: out[k] = None
        return out
    def set_fields(self, agreement, **fields):
        names = {f'#{k}': k for k in fields}; vals = {f':{k}': av(v) for k, v in fields.items()}
        aws('dynamodb', 'update-item', body={'TableName': self.tables['Agreement'], 'Key': {'id': {'S': agreement}},
            'UpdateExpression': 'SET ' + ', '.join(f'#{k} = :{k}' for k in fields), 'ExpressionAttributeNames': names, 'ExpressionAttributeValues': vals})
    def context(self, role, agreement):
        return self.write(role, 'agreementContext', {'ids': [agreement]})[agreement]
    def seller_reads(self, agreement):
        q = 'query($id:ID!){getAgreement(id:$id){id deliveryDropoff deliveryDropoffArea deliveryQuote}}'
        return self.gql('seller', q, {'id': agreement})['getAgreement']
    def expect_refused(self, fn, code):
        try: fn()
        except RuntimeError as e:
            if code in str(e): return
            raise AssertionError(f'expected {code}, got {str(e)[:200]}')
        raise AssertionError(f'expected {code}, but it was allowed')

    def qa(self):
        seller = self.users['seller']['id']; buyer = self.users['buyer']['id']
        for uid in (seller, buyer):
            aws('dynamodb', 'update-item', body={'TableName': self.tables['User'], 'Key': {'id': {'S': uid}}, 'UpdateExpression': 'SET kycTier = :t', 'ExpressionAttributeValues': {':t': {'S': 'NIN'}}})
        acct = '08' + str(int(self.tag[-8:], 16) % 10**8).zfill(8); now = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='milliseconds')
        aws('dynamodb', 'put-item', body={'TableName': self.tables['PayoutDestination'], 'Item': {k: av(v) for k, v in {'accountNumber': acct, 'bankCode': '044', 'currency': 'NGN', 'userId': seller, 'bankName': 'CONTROLLED QA bank', 'accountName': 'QA seller', 'createdAt': now, 'updatedAt': now, '__typename': 'PayoutDestination'}.items()}})
        self.extra = [(self.tables['PayoutDestination'], {'accountNumber': {'S': acct}, 'bankCode': {'S': '044'}})]
        payout = {'payoutAccountNumber': acct, 'payoutBankCode': '044'}
        when = (datetime.date.today() + datetime.timedelta(days=10)).isoformat()
        base = {'initiatorRole': 'SENDER', 'amount': 5000, 'currency': 'NGN', 'disbursementType': 'ONE_TIME', 'category': 'physical_goods',
                'description': 'CONTROLLED QA — no funds — delivery flow', 'expectedReleaseDate': when, 'recipientAccountNumber': 'PENDING', 'recipientBankCode': 'PENDING'}
        s = {}

        # ---------- A ----------
        def a1():
            out = self.write('buyer', 'createAgreement', {'agreement': base, 'options': {'goodsDestination': 'deliveredInNigeria', 'dropoff': HOME}})
            s['a'] = out['id']; s['code'] = out['shortCode']; self.ids.add(out['id']); self.save()
            r = self.row(s['a'])
            assert_true(r['status'] == 'AWAITING_RECIPIENT' and r['deliveryDropoffArea'] == 'Lagos')
            assert_true(str(r['deliveryDropoff']).startswith('enc:v1:') and 'Bode' not in str(r['deliveryDropoff']))
        self.check('A1 Buyer creates the deal with their address; it is stored encrypted, area Lagos', a1)
        def a1b():
            self.expect_refused(lambda: self.write('buyer', 'createAgreement', {'agreement': base, 'options': {'goodsDestination': 'deliveredInNigeria', 'dropoff': {**HOME, 'address': 'Lagos'}}}), 'INVALID_ADDRESS')
        self.check('A1b A vague address is refused when the buyer types it', a1b)
        def a2():
            p = self.gql('seller', 'query($c:String!){getAgreementPreview(shortCode:$c){deliveryArea deliveryAddressGiven goodsDestination}}', {'c': s['code']})['getAgreementPreview']
            assert_true(p['deliveryAddressGiven'] is True and p['deliveryArea'] == 'Lagos')
        self.check('A2 The seller’s accept screen shows "Delivering to Lagos" only', a2)
        def a3():
            r = self.growth('seller', 'acceptBuyerInvitation', {'shortCode': s['code'], **payout})
            assert_true(r.get('chooseDelivery') is True and r.get('accepted') is False)
            row = self.row(s['a']); assert_true(row['status'] == 'AWAITING_RECIPIENT' and row['recipientId'] == seller)
        self.check('A3 Seller taps Accept: put on the deal, asked to choose delivery, not accepted yet', a3)
        def a4():
            self.expect_refused(lambda: self.growth('seller', 'acceptAsSeller', {'agreementId': s['a'], **payout}), 'CHOOSE_DELIVERY')
        self.check('A4 Accepting without choosing delivery is refused', a4)
        def a5():
            r = self.delivery('seller', s['a'], 'sellerQuotes', {'pickup': PICKUP, 'weightKg': 1, 'dimensions': {'length': 20, 'width': 15, 'height': 10}})
            s['quotes'] = r['quotes']; assert_true(r['area'] == 'Lagos' and len(r['quotes']) > 0)
            for q in r['quotes']:
                body = base64.urlsafe_b64decode(q['quoteToken'].split('.')[0] + '==').decode()
                assert_true('Bode' not in body and '8098765432' not in body)
                assert_true(q.get('providerName') not in (None, 'mock', 'fez'))
        self.check('A5 Seller sees prices from their pickup; no token carries the buyer’s street or phone; names are readable', a5)
        def a6():
            q = s['quotes'][0]
            r = self.delivery('seller', s['a'], 'sellerChooseDelivery', {'pickup': PICKUP, 'weightKg': 1, 'dimensions': {'length': 20, 'width': 15, 'height': 10}, 'quoteToken': q['quoteToken']})
            assert_true(r.get('accepted') is True)
            row = self.row(s['a'])
            assert_true(row['status'] == 'AWAITING_FUNDING' and row['deliveryChoice'] == 'COURIER')
            assert_true(abs(row['deliveryFee'] - q['price']) < 0.01 and abs(row['amount'] - (5000 + q['price'])) < 0.01)
            assert_true(row.get('payBy') and row.get('acceptedAt'))
        self.check('A6 Seller picks a courier: the deal is accepted, the fee is added, the buyer can pay', a6)
        def a7():
            r = self.seller_reads(s['a'])
            assert_true(r['deliveryDropoffArea'] == 'Lagos' and str(r['deliveryDropoff']).startswith('enc:v1:'))
            assert_true('Bode' not in json.dumps(r) and '8098765432' not in json.dumps(r))
        self.check('A7 Reading the deal, the seller gets the area and scrambled text, never the street or phone', a7)
        def a8():
            c = self.context('buyer', s['a'])
            sm = c.get('deliveryChoiceSummary') or {}
            assert_true(sm.get('kind') == 'COURIER' and sm.get('courier') not in (None, 'mock', 'fez') and c.get('sellerMustChooseDelivery') is False)
            assert_true(any('review and pay' in str(x) for x in self.activities(buyer, s['a'])))
        self.check('A8 Buyer sees what delivery was chosen and is told to review and pay', a8)
        def a9():
            self.expect_refused(lambda: self.delivery('buyer', s['a'], 'selectQuote', {'clear': True}), 'SELLER_ACCEPTED_DELIVERY')
        self.check('A9 Buyer can’t remove the courier the seller chose', a9)

        # ---------- B ----------
        def b1():
            self.delivery('buyer', s['a'], 'setDropoff', {'dropoff': MOVED})
            row = self.row(s['a'])
            assert_true(row.get('deliveryChoice') is None and abs(row['amount'] - 5000) < 0.01 and row['deliveryDropoffArea'] == 'Ogun')
            assert_true(self.context('seller', s['a']).get('sellerMustChooseDelivery') is True)
        self.check('B1 Buyer changes the address before paying: the price is cleared and the seller must choose again', b1)
        def b2():
            self.delivery('seller', s['a'], 'sellerChooseDelivery', {'self': True})
            row = self.row(s['a']); assert_true(row['deliveryChoice'] == 'SELF' and abs(row['amount'] - 5000) < 0.01)
            assert_true(self.delivery('seller', s['a'], 'get').get('buyerAddress') is None)
        self.check('B2 Seller chooses to deliver it themselves: no fee, address still hidden before payment', b2)
        def b3():
            self.set_fields(s['a'], status='FUNDED')
            addr = self.delivery('seller', s['a'], 'get').get('buyerAddress') or {}
            assert_true('Abeokuta' in str(addr.get('address')))
            self.expect_refused(lambda: self.delivery('seller', s['a'], 'sellerChooseDelivery', {'self': True}), 'TOO_LATE')
            self.expect_refused(lambda: self.delivery('buyer', s['a'], 'setDropoff', {'dropoff': HOME}), 'TOO_LATE')
        self.check('B3 Once paid, a self-delivering seller sees the address; nobody can change delivery any more', b3)

        # ---------- C ----------
        def c1():
            req = {**base, 'initiatorRole': 'RECIPIENT', 'recipientAccountNumber': acct, 'recipientBankCode': '044'}
            out = self.write('seller', 'createAgreement', {'agreement': req, 'options': {'goodsDestination': 'deliveredInNigeria', 'courier': {'pickup': PICKUP, 'weightKg': 1}}})
            s['c'] = out['id']; s['ccode'] = out['shortCode']; self.ids.add(out['id']); self.save()
            self.gql('buyer', 'mutation($c:String!,$o:AWSJSON){joinAgreement(shortCode:$c,options:$o)}', {'c': s['ccode'], 'o': json.dumps({})})
            assert_true(self.context('buyer', s['c']).get('needsDeliveryAddress') is True)
        self.check('C1 Seller asks for payment with a pickup; buyer joins and is asked for their address', c1)
        def c2():
            self.delivery('buyer', s['c'], 'setDropoff', {'dropoff': HOME})
            assert_true(self.context('seller', s['c']).get('sellerMustChooseDelivery') is True)
            assert_true(any('Choose delivery' in str(x) for x in self.activities(seller, s['c'])))
            q = self.delivery('seller', s['c'], 'sellerQuotes', {'useSaved': False, 'pickup': PICKUP, 'weightKg': 1})['quotes'][0]
            self.delivery('seller', s['c'], 'sellerChooseDelivery', {'pickup': PICKUP, 'weightKg': 1, 'quoteToken': q['quoteToken']})
            row = self.row(s['c']); assert_true(row['deliveryChoice'] == 'COURIER' and abs(row['amount'] - (5000 + q['price'])) < 0.01)
            sm = self.context('buyer', s['c']).get('deliveryChoiceSummary') or {}; assert_true(sm.get('kind') == 'COURIER')
        self.check('C2 Buyer adds the address, the seller is told and picks a price, the buyer sees the total', c2)

        # ---------- D ----------
        london = {'name': 'QA Buyer', 'address': '10 Downing Street', 'city': 'London', 'postcode': 'SW1A 2AA', 'country': 'GB', 'phone': self.users['buyer']['phone']}
        def d1():
            out = self.write('buyer', 'createAgreement', {'agreement': base, 'options': {'goodsDestination': 'shippedAbroad', 'dropoff': london}})
            s['d'] = out['id']; s['dcode'] = out['shortCode']; self.ids.add(out['id']); self.save()
            assert_true(self.row(s['d'])['deliveryDropoffArea'] == 'London, United Kingdom')
            r = self.growth('seller', 'acceptBuyerInvitation', {'shortCode': s['dcode'], **payout}); assert_true(r.get('chooseDelivery') is True)
            self.expect_refused(lambda: self.delivery('seller', s['d'], 'sellerChooseDelivery', {'self': True}), 'SELF_NOT_ABROAD')
            r = self.delivery('seller', s['d'], 'sellerQuotes', {'pickup': PICKUP, 'weightKg': 1})
            assert_true(r['manualAllowed'] is True)
        self.check('D1 Abroad: address checked, area "London, United Kingdom", seller offered a carrier price form', d1)
        def d2():
            key = f'deliveries/{self.tag}_seller/carrier-quote/qa.png'
            manual = {'carrier': 'DHL', 'priceNgn': 85000, 'etaDays': 6, 'evidenceKey': key, 'exportAllowed': True, 'contents': {'description': 'Ankara fabric', 'category': 'clothing', 'quantity': 1}}
            self.expect_refused(lambda: self.delivery('seller', s['d'], 'sellerChooseDelivery', {'pickup': PICKUP, 'weightKg': 1, 'manual': {**manual, 'contents': {**manual['contents'], 'category': 'batteries'}}}), 'NOT_ALLOWED_ABROAD')
            r = self.delivery('seller', s['d'], 'sellerChooseDelivery', {'pickup': PICKUP, 'weightKg': 1, 'manual': manual})
            row = self.row(s['d'])
            assert_true(r.get('accepted') is True and row['status'] == 'AWAITING_FUNDING' and row['deliveryFeeState'] == 'SELLER_SHIPS' and abs(row['amount'] - 90000) < 0.01)
            sm = self.context('buyer', s['d']).get('deliveryChoiceSummary') or {}; assert_true(sm.get('enteredBySeller') is True)
        self.check('D2 Seller enters a DHL price with proof: the deal is accepted with it; the buyer sees it was seller-entered', d2)
        def d3():
            assert_true(self.delivery('seller', s['d'], 'get').get('buyerAddress') is None)
            self.set_fields(s['d'], status='FUNDED')
            addr = self.delivery('seller', s['d'], 'get').get('buyerAddress') or {}
            assert_true(addr.get('postcode') == 'SW1A 2AA')
            self.expect_refused(lambda: self.delivery('seller', s['d'], 'attachInternationalTracking', {'carrier': 'DHL', 'trackingNumber': '1234567890', 'destinationCountry': 'US'}), 'INVALID_DESTINATION')
            self.delivery('seller', s['d'], 'attachInternationalTracking', {'carrier': 'DHL', 'trackingNumber': '1234567890', 'destinationCountry': 'GB'})
            assert_true(self.row(s['d']).get('activeShipmentId'))
        self.check('D3 Once paid the seller sees the address abroad, and only the right country’s tracking is accepted', d3)

        # ---------- E ----------
        def e1():
            row = self.row(s['c']); assert_true(row['status'] == 'AWAITING_FUNDING')
            def start(amount):
                pay = {'amount': amount, 'currency': 'NGN', 'account_type': 'dynamic', 'email': 'qa@example.invalid', 'meta': {'cleer_agreement_id': s['c']}}
                return self.gql('buyer', 'mutation($m:String!,$e:String!,$p:String,$h:String){flutterwaveProxy(method:$m,endpoint:$e,payload:$p,headers:$h)}',
                                {'m': 'POST', 'e': '/virtual-accounts', 'p': json.dumps(pay), 'h': json.dumps({})}, 'flutterwaveProxy')
            self.expect_refused(lambda: start(row['amount'] + 1), 'PRICE_CHANGED')
            if row.get('feeBearer') in (None, 'SENDER', 'SPLIT'):
                self.expect_refused(lambda: start(row['amount']), 'PRICE_CHANGED')
        self.check('E1 A transfer for anything but the full total (with the buyer’s fee) is refused before a bank account is made', e1)

        # ---------- F ----------
        def f1():
            out = self.write('buyer', 'createAgreement', {'agreement': base, 'options': {'goodsDestination': 'deliveredInNigeria', 'dropoff': HOME}})
            s['f'] = out['id']; s['fcode'] = out['shortCode']; self.ids.add(out['id']); self.save()
            self.growth('seller', 'acceptBuyerInvitation', {'shortCode': s['fcode'], **payout})
            r = self.delivery('seller', s['f'], 'sellerQuotes', {'pickup': PICKUP, 'weightKg': 1})
            cap = r.get('riderFeeCap'); need(cap and r.get('riderCapToken'), f"no rider fee cap in prices: {str({k: v for k, v in r.items() if k != 'quotes'})[:300]}")
            self.expect_refused(lambda: self.delivery('seller', s['f'], 'sellerChooseDelivery', {'self': True, 'riderFee': cap + 100, 'riderCapToken': r['riderCapToken']}), 'PRICE_TOO_HIGH')
            fee = min(1500, cap); s['ffee'] = fee
            self.delivery('seller', s['f'], 'sellerChooseDelivery', {'self': True, 'riderFee': fee, 'riderCapToken': r['riderCapToken']})
            row = self.row(s['f'])
            need(row['deliveryChoice'] == 'SELF' and row['deliveryFeeState'] == 'SELLER_SHIPS' and abs(row['amount'] - (5000 + fee)) < 0.01, f"deal after choosing: {row.get('deliveryChoice')} {row.get('deliveryFeeState')} {row.get('amount')} fee {fee}")
            sm = self.context('buyer', s['f']).get('deliveryChoiceSummary') or {}
            need(sm.get('kind') == 'SELF' and abs(float(sm.get('fee') or 0) - fee) < 0.01, f"buyer summary: {str(sm)[:200]}")
        self.check('F1 Seller adds a fee for their own rider: capped at the cheapest courier, added to the buyer’s total', f1)

        # ---------- G + H ----------
        rider_phone = self.users['rider']['phone']; r = {}
        def rider(action, **extra):
            req = urllib.request.Request(self.outputs['custom']['riderGatewayUrl'], data=json.dumps({'riderToken': r['token'], 'action': action, **extra}).encode(), headers={'Content-Type': 'application/json'})
            try:
                with urllib.request.urlopen(req, timeout=40) as response: return json.load(response)
            except urllib.error.HTTPError as error: raise RuntimeError('Rider HTTP ' + str(error.code) + ': ' + error.read().decode()[:250]) from None
        def g1():
            self.set_fields(s['f'], status='FUNDED')
            address = self.delivery('seller', s['f'], 'get').get('buyerAddress') or {}
            assert_true('Bode' in str(address.get('address')))
            # As the app does: the buyer's address is held by Cleer, so none is typed for the rider.
            out = self.delivery('seller', s['f'], 'assignRider', {'name': 'QA own rider', 'phone': rider_phone, 'phoneType': 'SMART', 'lang': 'pcm'})
            r['token'] = out['riderLink'].split('#')[1]; r['sid'] = out['shipment']['id']
            assert_true(rider('accept')['ok'] and rider('arrived')['ok'])
            # As the app does: the seller's delivery screen shows the pickup code (it is no longer sent in the activity feed).
            code = str(self.delivery('seller', s['f'], 'get').get('pickupCode') or '') or None
            assert_true(code is not None and re.fullmatch(r'\d{4}', code) is not None)
            assert_true(not any('pickup code' in t.lower() and code in t for t in self.activities(seller, s['f'])))
            assert_true(rider('pickup', code=code)['ok'])
        self.check('G1 Seller sends it with their own rider; the rider accepts, arrives and collects with the seller’s code', g1)
        def h1():
            first = rider('get'); again = rider('get')
            assert_true(first['step'] == 2 and 'Bode' in str((first.get('buyer') or {}).get('address')) and again['status'] == first['status'])
            item = aws('dynamodb', 'get-item', '--table-name', self.tables['RiderAccess'], '--key', json.dumps({'id': {'S': hashlib.sha256(r['token'].encode()).hexdigest()}}))['Item']
            left = datetime.datetime.fromisoformat(item['expiresAt']['S'].replace('Z', '+00:00')) - datetime.datetime.now(datetime.timezone.utc)
            assert_true(left > datetime.timedelta(days=6))
        self.check('H1 After pickup the rider page shows the buyer’s address; a reload works; the link lasts a week', h1)
        def g2():
            self.expect_refused(lambda: rider('couldntDeliver', reason='SOMETHING'), 'Rider HTTP 400')
            assert_true(rider('couldntDeliver', reason='UNREACHABLE')['ok'])
            sh = aws('dynamodb', 'get-item', '--table-name', self.tables['Shipment'], '--key', json.dumps({'id': {'S': r['sid']}}))['Item']
            assert_true(sh['status']['S'] == 'RETURNING')
            assert_true(self.row(s['f']).get('autoReleaseBlocked') is True)
            assert_true(any('back' in t.lower() or 'couldn' in t.lower() for t in self.activities(buyer, s['f'])))
        self.check('G2 The rider couldn’t reach the buyer: it goes back, release is held and both sides are told', g2)
        def g3():
            self.delivery('seller', s['f'], 'itemReturned', {})
            sh = aws('dynamodb', 'get-item', '--table-name', self.tables['Shipment'], '--key', json.dumps({'id': {'S': r['sid']}}))['Item']
            assert_true(sh['status']['S'] == 'RETURNED')
        self.check('G3 The seller confirms the item is back with them', g3)

        # ---------- I ----------
        def i1():
            stranger = '07' + str(int(self.tag[-8:], 16) % 10**8).zfill(8)
            aws('dynamodb', 'put-item', body={'TableName': self.tables['PayoutDestination'], 'Item': {k: av(v) for k, v in {'accountNumber': stranger, 'bankCode': '044', 'currency': 'NGN', 'userId': seller, 'bankName': 'CONTROLLED QA bank', 'accountName': 'Chukwuemeka Obi', 'createdAt': now, 'updatedAt': now, '__typename': 'PayoutDestination'}.items()}})
            self.extra.append((self.tables['PayoutDestination'], {'accountNumber': {'S': stranger}, 'bankCode': {'S': '044'}}))
            out = self.write('buyer', 'createAgreement', {'agreement': base, 'options': {'goodsDestination': 'deliveredInNigeria', 'dropoff': HOME}})
            s['i'] = out['id']; self.ids.add(out['id']); self.save()
            self.expect_refused(lambda: self.growth('seller', 'acceptBuyerInvitation', {'shortCode': out['shortCode'], 'payoutAccountNumber': stranger, 'payoutBankCode': '044'}), 'PAYOUT_NAME_MISMATCH')
            row = self.row(s['i']); assert_true(row['status'] == 'AWAITING_RECIPIENT' and row.get('recipientId') in (None, ''))
        self.check('I1 Accepting with a bank account in someone else’s name is refused, and nothing is saved', i1)

    def activities(self, user, agreement):
        items = aws('dynamodb', 'scan', '--table-name', self.tables['Activity'], '--filter-expression', 'userId = :u', '--expression-attribute-values', json.dumps({':u': {'S': user}}))['Items']
        return [i.get('heading', {}).get('S', '') + ' ' + i.get('supportingText', {}).get('S', '') for i in items]

if __name__ == '__main__':
    if '--execute' not in sys.argv: raise SystemExit('Specify --execute to create isolated testing resources.')
    run = QA()
    try: run.setup(); run.qa()
    except Exception as error: run.report['setupError'] = str(error)[:450]; run.write_report(); print('QA interrupted: ' + str(error)[:300], flush=True)
    finally: run.cleanup()
    print('Evidence: ' + str(J.ROOT / (run.tag + '-results.json')))
    raise SystemExit(1 if run.report.get('setupError') or any(c['status'] == 'FAIL' for c in run.report['checks']) else 0)
