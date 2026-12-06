import 'package:flutter/material.dart';
import '../models/medicine.dart';
import '../services/medicine_store.dart';
import '../services/dose_history.dart';
import '../theme.dart';
import 'access_screen.dart';

class TodayPanel extends StatelessWidget {
  final MedicineStore store; final DoseHistory history; final VoidCallback onSchedules;
  const TodayPanel({super.key,required this.store,required this.history,required this.onSchedules});
  @override Widget build(BuildContext context) => ListenableBuilder(listenable:history,builder:(context,_) {
    final now=DateTime.now();final meds={for(final m in store.currentMedicines)m.id:m};
    final items=store.currentSchedules.where((s)=>s.activeOn(now)&&meds.containsKey(s.medicineId)).toList()..sort((a,b)=>(a.hour*60+a.minute).compareTo(b.hour*60+b.minute));
    final taken=items.where((s)=>history.statusFor(s,now)=='taken').length;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Expanded(child:Text(tr('Tus tomas de hoy','Today’s doses'),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:navy))),TextButton(onPressed:onSchedules,child:Text(tr('Ver horarios','Schedules')))]),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Expanded(child:Text(items.isEmpty?tr('Sin tomas para hoy','No doses today'):tr('$taken de ${items.length} registradas','$taken of ${items.length} taken'),style:const TextStyle(fontWeight:FontWeight.w700,fontSize:16))),Icon(Icons.check_circle_outline,color:pine)]),
        if(items.isNotEmpty)...[const SizedBox(height:12),ClipRRect(borderRadius:BorderRadius.circular(6),child:LinearProgressIndicator(value:taken/items.length,minHeight:8,backgroundColor:pale,color:pine)),const SizedBox(height:6)],
        if(items.isEmpty) ...[const SizedBox(height:8),Text(tr('Crea un horario para recibir recordatorios.','Create a schedule to receive reminders.'),style:const TextStyle(color:muted))],
      ]))),
      ...items.take(4).map((s)=>Padding(padding:const EdgeInsets.only(top:8),child:DoseTile(schedule:s,medicine:meds[s.medicineId]!,day:now,history:history))),
      if(items.length>4) TextButton(onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DoseLogScreen(store:store,history:history))),child:Text(tr('Ver todas las tomas','See all doses'))),
      if(history.error!=null)Text(tr('No se pudo cargar el historial.','Could not load dose history.'),style:const TextStyle(color:danger)),
    ]);
  });
}
class DoseTile extends StatelessWidget {
  final MedicineSchedule schedule;final Medicine medicine;final DateTime day;final DoseHistory history;
  const DoseTile({super.key,required this.schedule,required this.medicine,required this.day,required this.history});
  Future<void> change(BuildContext context,String? status) async {try{await history.setStatus(schedule,medicine,day,status);}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('No se pudo registrar la toma.','Could not save dose.'))));}}
  @override Widget build(BuildContext context){
    final status=history.statusFor(schedule,day);final future=DoseHistory.scheduledAt(schedule,day).isAfter(DateTime.now());
    final label=status=='taken'?tr('Tomada','Taken'):status=='skipped'?tr('Omitida','Skipped'):future?tr('Próxima','Upcoming'):tr('Por registrar','Not logged');
    return Card(child:ListTile(leading:CircleAvatar(backgroundColor:pale,child:Icon(status=='taken'?Icons.check_rounded:Icons.access_time_rounded,color:pine)),title:Text('${schedule.timeLabel} · ${medicine.name}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700)),subtitle:Text([if(schedule.dose.isNotEmpty)schedule.dose,label].join(' · ')),trailing:!future&&history.ready?PopupMenuButton<String>(tooltip:tr('Registrar toma','Log dose'),onSelected:(v)=>change(context,v=='clear'?null:v),itemBuilder:(_)=>[PopupMenuItem(value:'taken',child:Text(tr('Marcar tomada','Mark taken'))),PopupMenuItem(value:'skipped',child:Text(tr('Marcar omitida','Mark skipped'))),if(status!=null)PopupMenuItem(value:'clear',child:Text(tr('Deshacer registro','Undo record')))],icon:Icon(status=='taken'?Icons.check_circle:Icons.more_vert,color:pine)):null));
  }
}
class DoseLogScreen extends StatelessWidget {
  final MedicineStore store;final DoseHistory history;
  const DoseLogScreen({super.key,required this.store,required this.history});
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(tr('Registro de tomas','Dose history'))),body:ListenableBuilder(listenable:Listenable.merge([store,history]),builder:(context,_){
    final now=DateTime.now(), profile=store.activeProfileId;
    final meds={for(final m in store.currentMedicines)m.id:m};
    final today=store.currentSchedules.where((s)=>s.activeOn(now)&&meds.containsKey(s.medicineId)).toList()..sort((a,b)=>(a.hour*60+a.minute).compareTo(b.hour*60+b.minute));
    final records=history.records.where((r)=>r.profileId==profile).toList();
    return ListView(padding:const EdgeInsets.all(20),children:[Text(tr('Hoy','Today'),style:const TextStyle(fontWeight:FontWeight.w800,fontSize:19)),const SizedBox(height:10),if(today.isEmpty)Text(tr('Sin horarios para hoy.','No schedules for today.')),...today.map((s)=>Padding(padding:const EdgeInsets.only(bottom:8),child:DoseTile(schedule:s,medicine:meds[s.medicineId]!,day:now,history:history))),const SizedBox(height:20),Text(tr('Historial de los últimos 7 días','Last 7 days'),style:const TextStyle(fontWeight:FontWeight.w800,fontSize:19)),const SizedBox(height:10),if(records.isEmpty)Text(tr('Aún no tienes registros.','No dose records yet.')),...records.where((r)=>!r.scheduled.isBefore(DateTime(now.year,now.month,now.day-6))).take(100).map((r)=>Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:ListTile(leading:Icon(r.status=='taken'?Icons.check_circle_outline:Icons.remove_circle_outline,color:r.status=='taken'?pine:muted),title:Text(r.medicine),subtitle:Text('${formatDate(r.scheduled)} · ${r.scheduled.hour.toString().padLeft(2,'0')}:${r.scheduled.minute.toString().padLeft(2,'0')}'),trailing:Text(r.status=='taken'?tr('Tomada','Taken'):tr('Omitida','Skipped'))))))]);
  }));
}
