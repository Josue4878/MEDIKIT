import 'package:flutter/material.dart';
import '../models/family_profile.dart';
import '../services/medicine_store.dart';
import '../theme.dart';
import '../l10n.dart';
import 'access_screen.dart';
String profileName(FamilyProfile p) => p.name.isEmpty ? tr('Mi perfil','My profile') : p.name;
String profileInitial(FamilyProfile p) => profileName(p).characters.first.toUpperCase();
Color profileAccent(FamilyProfile profile) =>
    profile.id == FamilyProfile.personalId && profile.color == FamilyProfile.personal.color
        ? pine
        : Color(profile.color);

class ProfileAvatar extends StatelessWidget {
  final FamilyProfile profile; final double radius;
  const ProfileAvatar({super.key,required this.profile,this.radius=20});
  @override Widget build(BuildContext context) {
    final color = profileAccent(profile);
    return CircleAvatar(radius: radius, backgroundColor: color,
      foregroundColor: textOn(color),
      child: Text(profileInitial(profile), style: const TextStyle(fontWeight: FontWeight.w700)));
  }
}
class ProfileSelector extends StatelessWidget {
  final MedicineStore store;
  const ProfileSelector({super.key,required this.store});
  @override Widget build(BuildContext context)=> Padding(padding:const EdgeInsets.fromLTRB(20,8,20,8),child:Row(children:[ProfileAvatar(profile:store.activeProfile),const SizedBox(width:10),Expanded(child:DropdownButtonHideUnderline(child:DropdownButton<String>(value:store.activeProfileId,isExpanded:true,items:store.profiles.map((p)=>DropdownMenuItem<String>(value:p.id,child:Row(children:[if(p.id!=store.activeProfileId)...[CircleAvatar(radius:5,backgroundColor:Color(p.color)),const SizedBox(width:8)],Flexible(child:Text(profileName(p),overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700)))]))).toList(),onChanged:(id)async{if(id==null)return;try{await store.selectProfile(id);}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}}))),IconButton(tooltip:tr('Administrar perfiles','Manage profiles'),onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>FamilyProfilesScreen(store:store))),icon:Icon(Icons.group_outlined,color:pine))]));
}
class FamilyProfilesScreen extends StatelessWidget {
  final MedicineStore store;
  const FamilyProfilesScreen({super.key,required this.store});
  Future<void> edit(BuildContext context,[FamilyProfile? profile]) async {
    final used=store.profiles.where((p)=>p.id!=profile?.id).map((p)=>p.color).toSet();
    final available=FamilyProfile.colors.where((c)=>!used.contains(c)).toList();
    if(available.isEmpty){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Ya tienes 8 perfiles.','You already have 8 profiles.'))));return;}
    final result=await showDialog<FamilyProfile>(context:context,builder:(_)=>_ProfileEditor(profile:profile,colors:available));
    if(result==null)return;
    try{await store.saveProfile(result);}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}
  }
  Future<void> remove(BuildContext context,FamilyProfile p) async {
    if(store.medicines.any((m)=>m.profileId==p.id)){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Elimina primero los medicamentos de este perfil.','Remove this profile’s medicines first.'))));return;}
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(tr('¿Eliminar perfil?','Remove profile?')),content:Text(profileName(p)),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('cancel'))),TextButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('delete')))]));
    if(ok==true){try{await store.deleteProfile(p.id);}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}}
  }
  @override Widget build(BuildContext context)=>ListenableBuilder(listenable:store,builder:(context,_)=>Scaffold(appBar:AppBar(title:Text(tr('Mi familia','My family'))),body:ListView(padding:const EdgeInsets.all(20),children:[Text(tr('Cada persona tiene su propio botiquín y horarios.','Each person has their own cabinet and schedules.'),style:const TextStyle(color:muted,height:1.45)),const SizedBox(height:16),...store.profiles.map((p)=>Padding(padding:const EdgeInsets.only(bottom:10),child:Card(child:ListTile(leading:ProfileAvatar(profile:p),title:Text(profileName(p),style:const TextStyle(fontWeight:FontWeight.w700)),subtitle:Text('${store.medicines.where((m)=>m.profileId==p.id).length} ${t('total')}'),trailing:Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:t('edit'),onPressed:()=>edit(context,p),icon:const Icon(Icons.edit_outlined)),if(p.id!=FamilyProfile.personalId)IconButton(tooltip:t('delete'),onPressed:()=>remove(context,p),icon:const Icon(Icons.delete_outline,color:danger))]),onTap:()async{try{await store.selectProfile(p.id);if(context.mounted)Navigator.pop(context);}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}})))),const SizedBox(height:10),FilledButton.icon(onPressed:store.profiles.length>=FamilyProfile.colors.length?null:()=>edit(context),icon:const Icon(Icons.person_add_alt_1),label:Text(tr('Agregar persona','Add person')))])));
}
class _ProfileEditor extends StatefulWidget {
  final FamilyProfile? profile;final List<int> colors;
  const _ProfileEditor({required this.profile,required this.colors});
  @override State<_ProfileEditor> createState()=>_ProfileEditorState();
}
class _ProfileEditorState extends State<_ProfileEditor>{
  late final name=TextEditingController(text:widget.profile?.name??'');late int color=widget.profile?.color??widget.colors.first;final key=GlobalKey<FormState>();
  @override void dispose(){name.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(title:Text(widget.profile==null?tr('Nueva persona','New person'):tr('Editar perfil','Edit profile')),scrollable:true,content:Form(key:key,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[TextFormField(controller:name,maxLength:40,decoration:InputDecoration(labelText:tr('Nombre o apodo','Name or nickname')),validator:(v)=>(v??'').trim().isEmpty?tr('Ingresa un nombre','Enter a name'):null),const SizedBox(height:14),Text(tr('Color del perfil','Profile color')),const SizedBox(height:10),Wrap(spacing:10,runSpacing:10,children:widget.colors.map((c)=>Semantics(label:'Color ${widget.colors.indexOf(c)+1}',selected:color==c,button:true,child:InkWell(borderRadius:BorderRadius.circular(22),onTap:()=>setState(()=>color=c),child:CircleAvatar(radius:21,backgroundColor:Color(c),child:color==c?const Icon(Icons.check,color:Colors.white):null)))).toList())])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('cancel'))),FilledButton(onPressed:(){if(key.currentState!.validate())Navigator.pop(context,FamilyProfile(id:widget.profile?.id??DateTime.now().microsecondsSinceEpoch.toString(),name:name.text.trim(),color:color));},child:Text(t('save')))]);
}
