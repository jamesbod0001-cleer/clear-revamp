import 'package:cleer_admin/l10n/tr.dart';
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
        title:Text(tr.vendorAiConfirm(operation)),content:Text(operation=='switch'?'Change the global vendor automation switch? In-flight messages cannot be recalled.':'Apply $operation for $seller${campaign==null?'':' · $campaign'}?'),
        actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:Text(tr.vendorAiCancel)),FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(tr.vendorAiConfirm2))]));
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
    if(ref.watch(sessionProvider).value?.role!='SUPER_ADMIN')return Center(child:Text(tr.vendorAiSuperAdministratorAccessRequired));
    final binding=details?['binding'] as Map?;
    return PageScaffold(title:'Vendor AI operations',subtitle:'Approve seller connections and campaigns. Review scheduled send counts and pause automation when needed.',
      child:ListView(children:[
        if(busy)const LinearProgressIndicator(),
        TextField(controller:reason,decoration:const InputDecoration(labelText:'Audit reason'),maxLength:500),
        if(message!=null)Text(message!),
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(tr.vendorAiGlobalControls,style:Theme.of(context).textTheme.titleLarge),
          if(monitor!=null)Text(tr.vendorAiEnabledClaimedTodayDue(monitor!['enabled'], monitor!['claimedToday'], monitor!['claimLimit'], monitor!['dueCount'], monitor!['partial']==true?' or more':'')),
          if(monitor!=null)Text(tr.vendorAiAiCallsReservedEstimatedUsd(monitor!['aiCalls']??'—', monitor!['aiReservedOrEstimatedUSD']??'—', monitor!['aiDailyCeilingUSD']??'—')),
          Wrap(spacing:8,runSpacing:8,children:[
            OutlinedButton(onPressed:busy?null:()=>operate('monitor'),child:Text(tr.vendorAiRefreshMetrics)),
            FilledButton.tonal(onPressed:busy?null:()=>operate('switch',enabled:false,confirm:true),child:Text(tr.vendorAiEmergencyPause)),
            OutlinedButton(onPressed:busy?null:()=>operate('switch',enabled:true,confirm:true),child:Text(tr.vendorAiEnableAutomation)),
          ]),
          Text(tr.vendorAiEmergencyPauseBlocksNewSend),
        ]))),
        TextField(controller:owner,onChanged:(_)=>setState((){details=null;metrics=null;}),decoration:const InputDecoration(labelText:'Seller Cleer account ID')),
        OutlinedButton(onPressed:busy?null:()=>operate('inspect'),child:Text(tr.vendorAiInspectSeller)),
        if(details!=null)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(tr.vendorAiConnection(binding?['status']??'None')),
          if(binding!=null)...[
            Text('${binding['handle']} · ${binding['displayPhone']}'),
            Wrap(spacing:8,children:[
              if(['REQUESTED','PAUSED'].contains(binding['status']))FilledButton(onPressed:busy?null:()=>operate('activate',confirm:true),child:Text(tr.vendorAiVerifyAndActivate)),
              if(binding['status']=='ACTIVE')OutlinedButton(onPressed:busy?null:()=>operate('pause',confirm:true),child:Text(tr.vendorAiPauseSeller)),
            ]),
          ],
          const Divider(),
          for(final c in (details!['campaigns'] as List? ?? []))ListTile(
            title:Text('${c['kind']} · ${c['status']}'),subtitle:Text('${c['preview']}\nUTC: ${c['dueAt']}'),
            trailing:Wrap(spacing:4,children:[
              if(c['status']=='DRAFT')FilledButton(onPressed:busy?null:()=>operate('approve',campaign:'${c['id']}',confirm:true),child:Text(tr.vendorAiApprove)),
              TextButton(onPressed:busy?null:()=>operate('campaignMetrics',campaign:'${c['id']}'),child:Text(tr.vendorAiResults)),
            ]),
          ),
        ]))),
        if(metrics!=null)Text(tr.vendorAiCampaignDeliveryResults(metrics!['counts'])),
      ]));
  }
}
