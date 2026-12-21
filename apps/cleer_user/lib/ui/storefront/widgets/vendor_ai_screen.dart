import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:convert';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';

/// Enabled only in builds whose matching backend has the Phase 3 vendor assistant.
class VendorAiScreen extends StatefulWidget {
  const VendorAiScreen({super.key, required this.store});
  final Storefront store;
  @override
  State<VendorAiScreen> createState() => _VendorAiScreenState();
}
class _VendorAiScreenState extends State<VendorAiScreen> {
  final waba = TextEditingController(), phone = TextEditingController(), number = TextEditingController(), code = TextEditingController();
  Map<String,dynamic>? status, report, metrics;
  String? listing, error, notice;
  bool busy = false, reminder = false;
  DateTime? due;
  @override
  void initState(){ super.initState(); number.text=widget.store.whatsapp??''; _load(); }
  @override
  void dispose(){waba.dispose();phone.dispose();number.dispose();code.dispose();super.dispose();}
  Future<Map<String,dynamic>> call(String action,[Map<String,dynamic> payload=const {}]) async {
    final r=await Amplify.API.mutate(request:GraphQLRequest<String>(
      document:r'mutation Vendor($action: String!, $payload: AWSJSON) { vendorAiAction(action: $action, payload: $payload) }',
      variables:{'action':action,'payload':jsonEncode(payload)},authorizationMode:APIAuthorizationType.userPools)).response;
    if(r.errors.isNotEmpty||r.data==null) throw StateError('Vendor assistant request failed. Verify your connection, selection and schedule.');
    dynamic value=(jsonDecode(r.data!) as Map)['vendorAiAction'];
    for(var i=0;value is String&&i<4;i++){value=jsonDecode(value);}
    if(value is! Map) throw const FormatException('Invalid response');
    return Map<String,dynamic>.from(value);
  }
  Future<void> run(Future<void> Function() action) async {
    if(busy)return;
    setState((){busy=true;error=null;notice=null;});
    try{await action();}
    catch(_){if(mounted)setState(()=>error='Unable to complete the request. Refresh before retrying.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _load() async { await run(() async {final s=await call('status');if(mounted)setState(()=>status=s);}); }
  Future<void> chooseDue() async {
    final date=await showDatePicker(context:context,initialDate:DateTime.now(),firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:7)));
    if(date==null||!mounted)return;
    final time=await showTimePicker(context:context,initialTime:const TimeOfDay(hour:12,minute:0));
    if(time==null||!mounted)return;
    // Time picker deliberately means Nigeria/WAT, regardless of device timezone.
    setState(()=>due=DateTime.utc(date.year,date.month,date.day,time.hour,time.minute).subtract(const Duration(hours:1)));
  }
  String wat(Object? value){final d=DateTime.tryParse('$value')?.toUtc().add(const Duration(hours:1));return d==null?'—':'${d.toIso8601String().substring(0,16).replaceAll('T',' ')} WAT';}
  @override
  Widget build(BuildContext context){
    final binding=status?['binding'] as Map?;
    final state=binding?['status'];
    final campaigns=(status?['campaigns'] as List? ?? const []);
    final items=widget.store.listings.where((l)=>l.active&&(l.stock==null||l.stock!>0)&&l.bundleItems.isEmpty).toList();
    return Scaffold(appBar:AppBar(title:Text(tr.vendorAiWhatsappBusinessAssistant),actions:[IconButton(onPressed:busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(busy)const LinearProgressIndicator(),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(notice!=null)Text(notice!),
        Text(tr.vendorAiYourDedicatedWhatsappLine,style:Theme.of(context).textTheme.titleLarge),
        Text(tr.vendorAiStatus(state??'Not connected')),
        Text(tr.vendorAiCleerAssistsYourCustomersUsing),
        if(state==null||state=='REQUESTED')...[
          TextField(controller:waba,decoration:const InputDecoration(labelText:'WhatsApp Business Account ID'),keyboardType:TextInputType.number),
          TextField(controller:phone,decoration:const InputDecoration(labelText:'Meta phone number ID'),keyboardType:TextInputType.number),
          TextField(controller:number,decoration:const InputDecoration(labelText:'Shop number (+234…)'),keyboardType:TextInputType.phone),
          const SizedBox(height:12),
          FilledButton(onPressed:busy?null:()=>run(()async{
            await call('requestConnection',{'accountId':waba.text.trim(),'phoneId':phone.text.trim(),'displayPhone':number.text.trim()});
            final s=await call('status');if(mounted)setState((){status=s;notice='Requested. Cleer staff will verify the registered number.';});
          }),child:Text(tr.vendorAiRequestConnection)),
          Text(tr.vendorAiAStaffMemberMustVerify),
        ],
        if(state=='ACTIVE')...[
          OutlinedButton(onPressed:busy?null:()=>run(()async{await call('pause');final s=await call('status');if(mounted)setState(()=>status=s);}),child:Text(tr.vendorAiPauseAssistant)),
          const Divider(),
          Text(tr.vendorAiCreateScheduledMessage,style:Theme.of(context).textTheme.titleLarge),
          SwitchListTile(title:Text(tr.vendorAiRequestedUnpaidDealReminder),subtitle:Text(tr.vendorAiOffProductPromotionToOpted),value:reminder,onChanged:busy?null:(v)=>setState(()=>reminder=v)),
          if(reminder)TextField(controller:code,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Unpaid deal code'))
          else DropdownButtonFormField<String>(value:listing,decoration:const InputDecoration(labelText:'Product'),items:[for(final l in items)DropdownMenuItem(value:l.id,child:Text(l.title))],onChanged:busy?null:(v)=>setState(()=>listing=v)),
          OutlinedButton(onPressed:busy?null:chooseDue,child:Text(due==null?'Select schedule (Nigeria time)':wat(due!.toIso8601String()))),
          FilledButton(onPressed:busy||due==null||(reminder?code.text.trim().isEmpty:listing==null)?null:()=>run(()async{
            final d=await call('draft',{'kind':reminder?'REMINDER':'OFFER','dueAt':due!.toIso8601String(),if(reminder)'dealCode':code.text.trim().toUpperCase() else 'listingId':listing});
            final s=await call('status');if(mounted)setState((){status=s;notice='Draft created for review. No message sent. ${d['preview']}';});
          }),child:Text(tr.vendorAiCreateDraftForApproval)),
          Text(tr.vendorAiOnlyApprovedTemplatesAndCustomers),
        ],
        const Divider(),
        Text(tr.vendorAiYourCampaigns,style:Theme.of(context).textTheme.titleLarge),
        if(campaigns.isEmpty)Text(tr.vendorAiNoCampaignsYet),
        if(status?['partial']==true)Text(tr.vendorAiOnlyTheFirst500Campaign),
        for(final raw in campaigns)if(raw is Map)Card(child:ListTile(
          title:Text('${raw['kind']} · ${raw['status']}'),
          subtitle:Text('${raw['preview']}\n${wat(raw['dueAt'])}'),
          trailing:PopupMenuButton<String>(enabled:!busy,onSelected:(v)=>run(()async{
            if(v=='cancel'){await call('cancel',{'id':raw['id']});final s=await call('status');if(mounted)setState(()=>status=s);}
            else{final m=await call('campaignMetrics',{'id':raw['id']});if(mounted)setState(()=>metrics=m);}
          }),itemBuilder:(_)=>[PopupMenuItem(value:'metrics',child:Text(tr.vendorAiDeliveryResults)),if(['DRAFT','APPROVED'].contains(raw['status']))PopupMenuItem(value:'cancel',child:Text(tr.vendorAiCancel))]),
        )),
        if(metrics!=null)Text(tr.vendorAiDeliveryResultsAcceptanceIsNot(metrics!['counts'])),
        const Divider(),
        FilledButton.tonal(onPressed:busy?null:()=>run(()async{final r=await call('report');if(mounted)setState(()=>report=r);}),child:Text(tr.vendorAiLoadSalesInsights)),
        if(report!=null)...[
          Text(tr.vendorAiNext7DaysEstimatedFunded(report!['forecastNext7DaysFundedDeals'] ?? 'Not enough complete data')),
          Text('${report!['forecastMethod']}'),
          Text('${report!['leadActivity']}'),
          for(final p in (report!['periods'] as List? ?? []))ListTile(title:Text(wat(p['from'])),subtitle:Text(tr.vendorAiDealsFundedReleased(p['deals'], p['funded'], p['released'])),trailing:Text(tr.vendorAi(p['releasedDealValue']))),
          Text('${report!['valueDefinition']}'),
          Text('${report!['conversionDefinition']}'),
        ],
      ]));
  }
}
