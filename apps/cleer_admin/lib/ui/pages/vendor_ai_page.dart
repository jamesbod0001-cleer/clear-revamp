import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class VendorAiPage extends ConsumerStatefulWidget {
  const VendorAiPage({super.key});
  @override
  ConsumerState<VendorAiPage> createState()=>_VendorAiPageState();
}
class _VendorAiPageState extends ConsumerState<VendorAiPage> {
  final owner=TextEditingController(),reason=TextEditingController();
  Map<String,dynamic>? monitor,details,metrics;
  String? message;
  bool busy=false;
  @override
  void dispose(){owner.dispose();reason.dispose();super.dispose();}
  Future<void> operate(String operation,{String? campaign,bool? enabled,bool confirm=false}) async {
    if(busy)return;
    final why=reason.text.trim(),seller=owner.text.trim();
    if(why.length<5){setState(()=>message='Enter a reason (at least 5 characters). Every operation is audited.');return;}
    if(!['monitor','switch'].contains(operation)&&seller.isEmpty){setState(()=>message='Enter the seller account ID.');return;}
    if(confirm){
      final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        title:Text('Confirm $operation'),content:Text(operation=='switch'?'Change the global vendor automation switch? In-flight messages cannot be recalled.':'Apply $operation for $seller${campaign==null?'':' · $campaign'}?'),
        actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm'))]));
      if(ok!=true||!mounted)return;
    }
    setState((){busy=true;message=null;});
    try{
      final result=await ref.read(adminApiProvider).action('vendorAi.operate',{'operation':operation,'ownerId':seller,if(campaign!=null)'id':campaign,if(enabled!=null)'enabled':enabled},reason:why);
      if(!mounted)return;
      setState((){
        if(!result.ok){message=result.message;return;}
        final data=result.data is Map?Map<String,dynamic>.from(result.data):<String,dynamic>{};
        if(operation=='monitor')monitor=data;
        else if(operation=='inspect')details=data;
        else if(operation=='campaignMetrics')metrics=data;
        else{details=null;monitor=null;metrics=null;}
        message=result.message;
      });
    }catch(_){if(mounted)setState(()=>message='Operation unconfirmed. Inspect current state before retrying.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    if(ref.watch(sessionProvider).value?.role!='SUPER_ADMIN')return const Center(child:Text('Super administrator access required.'));
    final binding=details?['binding'] as Map?;
    return PageScaffold(title:'Vendor AI operations',subtitle:'Approve seller connections and campaigns. Review scheduled send counts and pause automation when needed.',
      child:ListView(children:[
        if(busy)const LinearProgressIndicator(),
        TextField(controller:reason,decoration:const InputDecoration(labelText:'Audit reason'),maxLength:500),
        if(message!=null)Text(message!),
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Global controls',style:Theme.of(context).textTheme.titleLarge),
          if(monitor!=null)Text('Enabled: ${monitor!['enabled']} · Claimed today: ${monitor!['claimedToday']}/${monitor!['claimLimit']} · Due: ${monitor!['dueCount']}${monitor!['partial']==true?' or more':''}'),
          if(monitor!=null)Text('AI calls: ${monitor!['aiCalls']??'—'} · Reserved/estimated USD: ${monitor!['aiReservedOrEstimatedUSD']??'—'} / ${monitor!['aiDailyCeilingUSD']??'—'}'),
          Wrap(spacing:8,runSpacing:8,children:[
            OutlinedButton(onPressed:busy?null:()=>operate('monitor'),child:const Text('Refresh metrics')),
            FilledButton.tonal(onPressed:busy?null:()=>operate('switch',enabled:false,confirm:true),child:const Text('Emergency pause')),
            OutlinedButton(onPressed:busy?null:()=>operate('switch',enabled:true,confirm:true),child:const Text('Enable automation')),
          ]),
          const Text('Emergency pause blocks new send claims. Already in-flight provider requests may still be delivered.'),
        ]))),
        TextField(controller:owner,onChanged:(_)=>setState((){details=null;metrics=null;}),decoration:const InputDecoration(labelText:'Seller Cleer account ID')),
        OutlinedButton(onPressed:busy?null:()=>operate('inspect'),child:const Text('Inspect seller')),
        if(details!=null)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Connection: ${binding?['status']??'None'}'),
          if(binding!=null)...[
            Text('${binding['handle']} · ${binding['displayPhone']}'),
            Wrap(spacing:8,children:[
              if(['REQUESTED','PAUSED'].contains(binding['status']))FilledButton(onPressed:busy?null:()=>operate('activate',confirm:true),child:const Text('Verify and activate')),
              if(binding['status']=='ACTIVE')OutlinedButton(onPressed:busy?null:()=>operate('pause',confirm:true),child:const Text('Pause seller')),
            ]),
          ],
          const Divider(),
          for(final c in (details!['campaigns'] as List? ?? []))ListTile(
            title:Text('${c['kind']} · ${c['status']}'),subtitle:Text('${c['preview']}\nUTC: ${c['dueAt']}'),
            trailing:Wrap(spacing:4,children:[
              if(c['status']=='DRAFT')FilledButton(onPressed:busy?null:()=>operate('approve',campaign:'${c['id']}',confirm:true),child:const Text('Approve')),
              TextButton(onPressed:busy?null:()=>operate('campaignMetrics',campaign:'${c['id']}'),child:const Text('Results')),
            ]),
          ),
        ]))),
        if(metrics!=null)Text('Campaign delivery results: ${metrics!['counts']}'),
      ]));
  }
}
