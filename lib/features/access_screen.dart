import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n.dart';
import '../theme.dart';
import '../services/local_access.dart';

String tr(String es,String en)=>appLanguage.value=='es'?es:en;

Future<void> showRecoveryCode(BuildContext context,String code) async {
  await showDialog<void>(context:context,barrierDismissible:false,builder:(c)=>AlertDialog(
    title:Text(tr('Guarda tu código de recuperación','Save your recovery code')),
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(tr('Es la única forma de recuperar tu contraseña sin perder acceso. Guárdalo fuera de la app.','This is the only way to reset your password without losing access. Save it outside the app.')),
      const SizedBox(height:16),SelectableText(code,style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
      TextButton.icon(onPressed:() async {await Clipboard.setData(ClipboardData(text:code));},icon:const Icon(Icons.copy_outlined),label:Text(tr('Copiar código','Copy code'))),
    ]),actions:[FilledButton(onPressed:()=>Navigator.pop(c),child:Text(tr('Ya lo guardé','I saved it')))]));
}

class AccessScreen extends StatefulWidget {
  final LocalAccess access;
  const AccessScreen({super.key,required this.access});
  @override State<AccessScreen> createState()=>_AccessScreenState();
}
class _AccessScreenState extends State<AccessScreen> {
  final name=TextEditingController(), password=TextEditingController(), recovery=TextEditingController();
  bool creating=false, resetting=false, busy=false, obscure=true;
  String? message;
  @override void dispose(){name.dispose();password.dispose();recovery.dispose();super.dispose();}
  Future<void> submit() async {
    if(busy)return;
    if((creating||resetting)&&password.text.length<8){setState(()=>message=tr('Usa al menos 8 caracteres.','Use at least 8 characters.'));return;}
    if(creating&&name.text.trim().isEmpty){setState(()=>message=tr('Escribe tu nombre.','Enter your name.'));return;}
    setState((){busy=true;message=null;});
    try {
      if(creating||resetting){
        final code=creating?await widget.access.create(name.text,password.text):await widget.access.reset(recovery.text,password.text);
        if(!mounted)return;
        if(code==null){setState(()=>message=tr('Código incorrecto o intentos agotados.','Invalid recovery code or too many attempts.'));return;}
        await showRecoveryCode(context,code);
        if(mounted)widget.access.enter();
      }else{
        final ok=await widget.access.login(password.text);
        if(!ok&&mounted)setState(()=>message=widget.access.throttled?tr('Espera 30 segundos antes de intentar de nuevo.','Wait 30 seconds before trying again.'):tr('Contraseña incorrecta.','Incorrect password.'));
      }
    }catch(_){if(mounted)setState(()=>message=tr('No se pudo completar la operación. Intenta nuevamente.','Could not finish. Please try again.'));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context){
    final p=appPalette.value, has=widget.access.hasAccount;
    final form=has||creating;
    return Scaffold(body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:ListView(
      shrinkWrap:true,padding:const EdgeInsets.fromLTRB(26,24,26,30),children:[
        Align(alignment:Alignment.centerLeft,child:Container(width:62,height:62,decoration:BoxDecoration(color:p.soft,borderRadius:BorderRadius.circular(20)),child:Icon(Icons.medical_services_rounded,color:p.primary,size:32))),
        const SizedBox(height:20),Text('MEDIKIT',style:TextStyle(color:p.primary,fontSize:14,fontWeight:FontWeight.w800,letterSpacing:2)),
        const SizedBox(height:10),Text(resetting?tr('Recupera tu acceso','Recover access'):has?tr('Hola, ${widget.access.name}','Hello, ${widget.access.name}'):tr('Tu salud,\nbien organizada.','Your health,\nwell organized.'),style:TextStyle(fontSize:34,height:1.08,fontWeight:FontWeight.w800,color:navy)),
        const SizedBox(height:24),
        if(widget.access.error!=null)Text(tr('No se pudo leer tu cuenta local. No se abrirán tus datos.','Your local account could not be read. Your records will remain closed.'),style:const TextStyle(color:danger))
        else if(!form)...[
          FilledButton(onPressed:()=>setState(()=>creating=true),child:Text(tr('Crear cuenta','Create account'))),
          const SizedBox(height:10),OutlinedButton(onPressed:widget.access.enter,child:Text(tr('Continuar sin cuenta','Continue as guest'))),
        ]else ...[
          if(creating) ...[TextField(controller:name,enabled:!busy,maxLength:40,decoration:InputDecoration(labelText:tr('Tu nombre','Your name'),prefixIcon:const Icon(Icons.person_outline))),const SizedBox(height:10)],
          if(resetting) ...[TextField(controller:recovery,enabled:!busy,autocorrect:false,decoration:InputDecoration(labelText:tr('Código de recuperación','Recovery code'))),const SizedBox(height:10)],
          TextField(controller:password,enabled:!busy,obscureText:obscure,maxLength:128,autocorrect:false,enableSuggestions:false,decoration:InputDecoration(labelText:resetting?tr('Nueva contraseña','New password'):tr('Contraseña','Password'),prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(onPressed:()=>setState(()=>obscure=!obscure),icon:Icon(obscure?Icons.visibility_outlined:Icons.visibility_off_outlined)))),
          if(message!=null)Padding(padding:const EdgeInsets.only(bottom:10),child:Text(message!,style:const TextStyle(color:danger))),
          FilledButton(onPressed:busy?null:submit,child:busy?const SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2)):Text(resetting?tr('Restablecer contraseña','Reset password'):creating?tr('Crear cuenta','Create account'):tr('Entrar','Sign in'))),
          if(has&&!resetting)TextButton(onPressed:busy?null:()=>setState((){resetting=true;message=null;password.clear();}),child:Text(tr('Olvidé mi contraseña','Forgot password?'))),
          if(creating||resetting)TextButton(onPressed:busy?null:()=>setState((){creating=false;resetting=false;message=null;password.clear();}),child:Text(tr('Volver','Back'))),
        ],
        const SizedBox(height:12),
        TextButton(onPressed:busy?null:()=>changeLanguage(appLanguage.value=='es'?'en':'es'),child:Text(tr('English','Español'))),
      ],
    )))));
  }
}
