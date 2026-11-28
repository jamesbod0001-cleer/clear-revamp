#!/usr/bin/env python3
"""Account cost controls. Dry run by default; --apply changes tags/budget/routine retention only.
Never deletes environments, schedules, log groups, or financial/audit records.
"""
import argparse,json,subprocess,re
p=argparse.ArgumentParser();p.add_argument('--apply',action='store_true');p.add_argument('--profile',default='amplify-policy-682718097244');a=p.parse_args()
def aws(service,operation,**args):
 cmd=['aws','--profile',a.profile,'--region','eu-west-1',service,operation,'--output','json']
 for k,v in args.items():cmd+=['--'+k.replace('_','-'),json.dumps(v) if isinstance(v,(dict,list)) else str(v)]
 r=subprocess.run(cmd,capture_output=True,text=True,check=True);return json.loads(r.stdout or '{}')
account=aws('sts','get-caller-identity')['Account'];assert account=='682718097244','Wrong AWS account'
existing=aws('budgets','describe-budget',account_id=account,budget_name='cleerx-staging-monthly')['Budget']
notifications=aws('budgets','describe-notifications-for-budget',account_id=account,budget_name=existing['BudgetName'])['Notifications']
recipients=[]
for n in notifications:
 for s in aws('budgets','describe-subscribers-for-notification',account_id=account,budget_name=existing['BudgetName'],notification=n)['Subscribers']:
  if s['SubscriptionType']=='EMAIL' and s not in recipients:recipients.append(s)
assert recipients,'No existing approved email recipient'
logs=aws('logs','describe-log-groups')['logGroups'];routine=[];preserved=[]
protected=re.compile(r'payment|payout|refund|transaction|ledger|disput|identity|kyc|kyb|bank|auth|security|staff|audit|support|agreement|cancel|webhook',re.I)
safe=re.compile(r'LogRetention|CustomResource|BucketNotification|CDK|Amplify.*(?:Build|Asset)|publishlivechange|publish-live-change|/cleerx/staging/web-',re.I)
for g in logs:
 name=g['logGroupName']
 if 'retentionInDays' not in g and safe.search(name) and not protected.search(name):routine.append({'name':name,'days':30})
 else:preserved.append(name)
budget={'BudgetName':'Cleer-Account-Monthly','BudgetLimit':{'Amount':'300','Unit':'USD'},'TimeUnit':'MONTHLY','BudgetType':'COST'}
alerts=[{'Notification':{'NotificationType':kind,'ComparisonOperator':'GREATER_THAN','Threshold':threshold,'ThresholdType':'PERCENTAGE'},'Subscribers':recipients} for kind,threshold in [('ACTUAL',25),('ACTUAL',50),('ACTUAL',80),('ACTUAL',100),('FORECASTED',100)]]
plan={'account':account,'tags':['Environment','Project'],'budget':budget,'alerts':alerts,'routineRetention':routine,'preservedLogGroups':len(preserved),'environments':'ALL PRESERVED; retirement candidates require separate review'}
print(json.dumps(plan,indent=2))
if a.apply:
 aws('ce','update-cost-allocation-tags-status',cost_allocation_tags_status=[{'TagKey':k,'Status':'Active'} for k in plan['tags']])
 budgets=aws('budgets','describe-budgets',account_id=account)['Budgets']
 target=next((b for b in budgets if b['BudgetName']==budget['BudgetName']),None)
 if target:
  assert not target.get('CostFilters'),'Existing account budget unexpectedly filtered'
  aws('budgets','update-budget',account_id=account,new_budget=budget)
  old=aws('budgets','describe-notifications-for-budget',account_id=account,budget_name=budget['BudgetName'])['Notifications']
  for alert in alerts:
   if not any(all(n.get(k)==v for k,v in alert['Notification'].items()) for n in old):aws('budgets','create-notification',account_id=account,budget_name=budget['BudgetName'],notification=alert['Notification'],subscribers=recipients)
 else:aws('budgets','create-budget',account_id=account,budget=budget,notifications_with_subscribers=alerts)
 for g in routine:aws('logs','put-retention-policy',log_group_name=g['name'],retention_in_days=g['days'])
 print(json.dumps({'applied':True,'routineLogGroups':len(routine),'environmentsChanged':0}))
