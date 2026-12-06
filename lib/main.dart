import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'l10n.dart';
import 'theme.dart';
import 'models/medicine.dart';
import 'services/medicine_parser.dart';
import 'services/medicine_store.dart';
import 'services/catalog_service.dart';
import 'services/ai_service.dart';
import 'services/scan_batch.dart';
import 'services/ocr_service.dart';
import 'services/medikit_notifications.dart';
import 'notification_center.dart';
import 'privacy_screen.dart';
import 'features/access_screen.dart';
import 'features/family_profiles.dart';
import 'features/today_panel.dart';
import 'services/local_access.dart';
import 'services/dose_history.dart';
import 'services/manual_catalog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([loadLanguage(), loadPalette()]);
  runApp(const MediKitApp());
}

class MediKitApp extends StatefulWidget {
  const MediKitApp({super.key});
  @override State<MediKitApp> createState() => _MediKitAppState();
}
class _MediKitAppState extends State<MediKitApp> with WidgetsBindingObserver {
  final store = MedicineStore();
  final catalog = CatalogService();
  final manualCatalog = ManualCatalog();
  final notifications = MediKitNotifications();
  final access = LocalAccess();
  final history = DoseHistory();
  late final ai = MediKitAI(catalog);
  Future<void>? _modelLoad;
  Future<void> _analysisQueue = Future<void>.value();
  int _notificationRevision = -1;
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_onStoreChanged);
    _initializeData();
  }
  Future<void> _initializeData() async {
    await Future.wait([store.load(), access.load(), history.load(),
      notifications.initialize(onDoseRecorded: history.load)]);
    if (!mounted) return;
    _notificationRevision = store.notificationRevision;
    if (store.loadWarning == null) unawaited(notifications.sync(store));
  }
  void _onStoreChanged() {
    if (store.notificationRevision == _notificationRevision ||
        !store.isReady || !notifications.ready || store.loadWarning != null) return;
    _notificationRevision = store.notificationRevision;
    unawaited(notifications.sync(store));
  }
  // Preserve the original recognition pipeline, but load it only when needed.
  Future<void> _prepareScan() => _modelLoad ??= () async {
    await catalog.load();
    await ai.load();
  }();
  Future<AIResult> _analyze(String text, List<String> paths) {
    final work = _analysisQueue.then((_) async {
      await _prepareScan();
      return ai.analyze(text, imagePaths: paths);
    });
    _analysisQueue = work.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return work;
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(history.load());
      if (store.isReady && notifications.ready && store.loadWarning == null) {
        unawaited(notifications.refreshTimezoneAndSync(store));
      }
    }
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_onStoreChanged);
    ai.dispose(); notifications.dispose(); store.dispose();
    history.dispose(); access.dispose(); super.dispose();
  }
  @override Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([appLanguage, appPalette]),
    builder: (context, _) => MaterialApp(
      title: 'MEDIKIT', debugShowCheckedModeBanner: false,
      locale: Locale(appLanguage.value),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      theme: medikitTheme(),
      home: ListenableBuilder(listenable: Listenable.merge([store, access]),
        builder: (context, _) {
          if (!store.isReady || !access.isReady) return Scaffold(body: Center(child: Column(
            mainAxisSize: MainAxisSize.min, children: [Icon(Icons.medical_services_outlined,color:pine,size:48),
            const SizedBox(height:18), const CircularProgressIndicator(), const SizedBox(height:14),Text(t('loading'))])));
          if (!access.open) return AccessScreen(access: access);
          return MediKitShell(store: store, manualCatalog: manualCatalog,
            access: access, history: history, analyze: _analyze,
            notifications: notifications);
        }),
    ),
  );
}

void notice(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class MediKitShell extends StatefulWidget {
  final MedicineStore store;
  final ManualCatalog manualCatalog;
  final LocalAccess access;
  final DoseHistory history;
  final Future<AIResult> Function(String,List<String>) analyze;
  final MediKitNotifications notifications;
  const MediKitShell({super.key, required this.store, required this.manualCatalog,
    required this.access, required this.history, required this.analyze, required this.notifications});
  @override State<MediKitShell> createState() => _MediKitShellState();
}
class _MediKitShellState extends State<MediKitShell> {
  int tab = 0;
  Future<bool> add([Medicine? medicine, ExtractedMedicine? extracted,
      List<CatalogMatch> matches = const []]) async {
    final ownerId = medicine?.profileId ?? widget.store.activeProfileId;
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (_) => MedicineEditor(store: widget.store, original: medicine,
        extracted: extracted, catalogMatches: matches, manualCatalog: widget.manualCatalog,
        ownerId: ownerId)));
    return result == true;
  }
  void openNotificationCenter() => Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => NotificationCenterScreen(store: widget.store, notifications: widget.notifications)));
  @override Widget build(BuildContext context) {
    final store = widget.store;
    final tabs = <Widget>[
      HomeTab(store: store, accountName: widget.access.name, history: widget.history,
        onScan: () => setState(() => tab = 2), onAdd: () { add(); },
        onSchedules: () => setState(() => tab = 3), onAlerts: openNotificationCenter),
      CabinetTab(key: ValueKey('cabinet-${store.activeProfileId}'), store: store,
        onAdd: () { add(); }, onOpen: (m) { add(m); }),
      ScanTab(key: ValueKey('scan-${store.activeProfileId}'), store: store,
        analyze: widget.analyze, onReview: (e,m) => add(null,e,m)),
      ScheduleTab(store: store, history: widget.history, notifications: widget.notifications,
        onAlerts: openNotificationCenter),
      SettingsTab(store: store, access: widget.access, history: widget.history,
        notifications: widget.notifications, onAlerts: openNotificationCenter),
    ];
    return ListenableBuilder(listenable: widget.notifications, builder: (context, _) => Scaffold(
      body: SafeArea(child: Column(children: [
        if(tab != 4) Padding(padding: const EdgeInsets.only(top: 4), child: ProfileSelector(store:store)),
        if(store.loadWarning != null) Padding(padding: const EdgeInsets.fromLTRB(18,0,18,8),
          child: Text(tr('No se pudieron leer los datos. Restaura una copia desde Perfil.',
            'Saved data could not be read. Restore a backup from Profile.'),style: const TextStyle(color:danger))),
        Expanded(child: IndexedStack(index: tab, children: tabs)),
      ])),
      bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded,color:pine),label:t('home')),
          NavigationDestination(icon: const Icon(Icons.medication_outlined),
            selectedIcon: Icon(Icons.medication,color:pine),label:t('cabinet')),
          NavigationDestination(icon: const Icon(Icons.document_scanner_outlined),
            selectedIcon: Icon(Icons.document_scanner,color:pine),label:t('scan')),
          NavigationDestination(icon: const Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note,color:pine),label:t('schedule')),
          NavigationDestination(icon: const Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded,color:pine),label:tr('Perfil','Profile')),
        ],
      ),
    ));
  }
}

class PageTitle extends StatelessWidget {
  final String title,subtitle;
  final IconData icon;
  const PageTitle({super.key,required this.title,required this.subtitle,required this.icon});
  @override Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20,24,20,22),
    child: Row(children:[
      Container(padding:const EdgeInsets.all(12),
        decoration:BoxDecoration(color:pale,borderRadius:BorderRadius.circular(17)),
        child:Icon(icon,color:pine,size:26)),
      const SizedBox(width:13),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:3),
        Text(subtitle,style:const TextStyle(color:muted,fontSize:12,height:1.35)),
      ])),
    ]),
  );
}
class HomeTab extends StatelessWidget {
  final MedicineStore store;
  final String accountName;
  final DoseHistory history;
  final VoidCallback onScan,onAdd,onAlerts,onSchedules;
  const HomeTab({super.key,required this.store,required this.accountName,required this.history,
    required this.onScan,required this.onAdd,required this.onAlerts,required this.onSchedules});
  @override Widget build(BuildContext context) {
    final meds=store.currentMedicines;
    final near=meds.where((m)=>m.nearExpiry||m.expired).toList();
    final low=meds.where((m)=>m.lowStock).toList();
    final person = store.activeProfile.name;
    final greeting = person.isNotEmpty ? person : accountName;
    return ListView(padding:const EdgeInsets.fromLTRB(20,12,20,30),children:[
      Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(greeting.isEmpty?tr('¡Hola!','Hello!'):tr('Hola, $greeting','Hello, $greeting'),
          maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:28,fontWeight:FontWeight.w800,color:navy)),
        const SizedBox(height:4),Text(tr('Tu salud, un día a la vez.','Your health, one day at a time.'),style:const TextStyle(color:muted,fontSize:14)),
      ])),IconButton.filledTonal(tooltip:t('notification_center'),onPressed:onAlerts,icon:Icon(Icons.notifications_none_rounded,color:pine))]),
      const SizedBox(height:20),
      Container(padding:const EdgeInsets.all(19),decoration:BoxDecoration(color:pale,borderRadius:BorderRadius.circular(23)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Icon(Icons.document_scanner_outlined,size:30,color:pine),const SizedBox(width:11),Expanded(child:Text(tr('Agrega un medicamento','Add a medicine'),style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800,color:navy)))]),
          const SizedBox(height:8),Text(tr('Fotografía el envase y revisa los datos detectados.','Photograph the package and review the detected details.'),style:const TextStyle(color:muted,height:1.4)),
          const SizedBox(height:16),Row(children:[Expanded(child:FilledButton.icon(onPressed:onScan,icon:const Icon(Icons.camera_alt_outlined),label:Text(t('scan')))),const SizedBox(width:9),IconButton.outlined(onPressed:onAdd,tooltip:t('manual'),icon:const Icon(Icons.add_rounded))]),
        ])),
      const SizedBox(height:24),TodayPanel(store:store,history:history,onSchedules:onSchedules),
      const SizedBox(height:22),Text(tr('Tu botiquín','Your medicine cabinet'),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:navy)),
      const SizedBox(height:11),Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:17),child:Row(children:[
        Expanded(child:_summary('${meds.length}',tr('Medicamentos','Medicines'),pine)),
        Expanded(child:_summary('${near.length}',tr('Caducidad','Expiry'),warning)),
        Expanded(child:_summary('${low.length}',tr('Stock bajo','Low stock'),danger)),
      ]))),
      if(near.isNotEmpty||low.isNotEmpty)...[
        const SizedBox(height:16),Text(tr('Requieren atención','Needs attention'),style:const TextStyle(fontSize:17,fontWeight:FontWeight.w700)),
        const SizedBox(height:9),...meds.where((m)=>m.expired||m.nearExpiry||m.lowStock).take(4).map((m)=>Padding(padding:const EdgeInsets.only(bottom:8),child:Card(child:ListTile(
          leading:Icon(m.expired||m.nearExpiry?Icons.event_busy_outlined:Icons.inventory_2_outlined,color:m.expired?danger:warning),
          title:Text(m.name,maxLines:1,overflow:TextOverflow.ellipsis),subtitle:Text([if(m.expired||m.nearExpiry)'${t('expiry')}: ${m.expiry}',if(m.lowStock)'${t('stock')}: ${m.quantity}'].join(' · ')),
        )))),
      ],
    ]);
  }
  Widget _summary(String value,String label,Color color)=>Column(children:[Text(value,style:TextStyle(fontSize:25,fontWeight:FontWeight.w800,color:color)),const SizedBox(height:5),Text(label,textAlign:TextAlign.center,style:const TextStyle(fontSize:11,color:muted))]);
}

class CabinetTab extends StatefulWidget {
  final MedicineStore store;
  final VoidCallback onAdd;
  final void Function(Medicine) onOpen;
  const CabinetTab({super.key,required this.store,required this.onAdd,required this.onOpen});
  @override State<CabinetTab> createState()=>_CabinetTabState();
}
class _CabinetTabState extends State<CabinetTab> {
  String search='',filter='all';
  Timer? _debounce;
  @override void dispose(){_debounce?.cancel();super.dispose();}
  @override Widget build(BuildContext context) {
    final list=widget.store.currentMedicines.where((m)=>
      '${m.name} ${m.strength}'.toLowerCase().contains(search.toLowerCase()) &&
      (filter=='all'||filter=='expiry'&&(m.nearExpiry||m.expired)||filter=='low'&&m.lowStock)).toList();
    final profileColor = profileAccent(widget.store.activeProfile);
    return Column(children:[
      PageTitle(title:t('cabinet'),subtitle:t('cabinet_sub'),icon:Icons.medication_liquid_outlined),
      Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:TextField(
        onChanged:(s){_debounce?.cancel();_debounce=Timer(const Duration(milliseconds:180),(){if(mounted)setState(()=>search=s.trim());});},
        decoration:InputDecoration(hintText:t('search'),prefixIcon:const Icon(Icons.search)))),
      Padding(padding:const EdgeInsets.fromLTRB(20,10,20,4),child:Align(alignment:Alignment.centerLeft,child:Wrap(spacing:7,runSpacing:3,children:[
        for(final entry in [('all',tr('Todos','All')),('expiry',tr('Caducidad','Expiry')),('low',tr('Stock bajo','Low stock'))])
          ChoiceChip(label:Text(entry.$2),selected:filter==entry.$1,onSelected:(_)=>setState(()=>filter=entry.$1)),
      ]))),
      Expanded(child:list.isEmpty?Center(child:Padding(padding:const EdgeInsets.all(25),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Icon(Icons.medical_services_outlined,color:pine,size:50),const SizedBox(height:12),Text(search.isEmpty&&filter=='all'?t('empty'):tr('Sin coincidencias','No matches'),style:const TextStyle(fontSize:19,fontWeight:FontWeight.w700,color:navy)),
        const SizedBox(height:7),Text(search.isEmpty&&filter=='all'?t('empty_desc'):tr('Prueba otro filtro o búsqueda.','Try a different filter or search.'),textAlign:TextAlign.center,style:const TextStyle(color:muted)),
      ]))):ListView.builder(padding:const EdgeInsets.fromLTRB(20,8,20,8),itemCount:list.length,itemBuilder:(context,i){
        final m=list[i];
        return Padding(padding:const EdgeInsets.only(bottom:10),child:Card(child:ListTile(
          contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:7),
          leading:CircleAvatar(backgroundColor:profileColor.withValues(alpha:.12),child:Icon(Icons.medication_outlined,color:profileColor)),
          title:Text(m.name,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:navy,fontWeight:FontWeight.w700)),
          subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text([if(m.strength.isNotEmpty)m.strength,'${t('stock')}: ${m.quantity}',if(m.expiry.isNotEmpty)'${t('expiry')}: ${m.expiry}'].join(' · '),maxLines:2,overflow:TextOverflow.ellipsis),
            if(m.expired||m.nearExpiry||m.lowStock)Padding(padding:const EdgeInsets.only(top:5),child:Text([if(m.expired)tr('Caducado','Expired') else if(m.nearExpiry)tr('Por caducar','Expiring soon'),if(m.lowStock)tr('Stock bajo','Low stock')].join(' · '),style:TextStyle(color:m.expired?danger:warning,fontSize:12,fontWeight:FontWeight.w700))),
          ]),trailing:Icon(Icons.chevron_right,color:pine),onTap:()=>widget.onOpen(m),
        )));
      })),
      Padding(padding:const EdgeInsets.fromLTRB(20,8,20,14),child:SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:widget.onAdd,icon:const Icon(Icons.add),label:Text(t('add'))))),
    ]);
  }
}

class ScanTab extends StatefulWidget {
  final MedicineStore store;
  final Future<AIResult> Function(String,List<String>) analyze;
  final Future<bool> Function(ExtractedMedicine, List<CatalogMatch>) onReview;
  const ScanTab({super.key, required this.store, required this.analyze,
    required this.onReview});
  @override State<ScanTab> createState() => _ScanTabState();
}

class _ScanTabState extends State<ScanTab> {
  final picker = ImagePicker();
  final List<XFile> photos = <XFile>[];

  @override
  void initState() {
    super.initState();
    _restoreLostPickerData();
  }

  Future<void> _restoreLostPickerData() async {
    try {
      final lost = await picker.retrieveLostData();
      if (!mounted || lost.isEmpty) return;
      if (lost.files != null) _appendImages(lost.files!);
    } catch (error) {
      debugPrint('MEDIKIT: no se pudieron recuperar las fotos: $error');
    }
  }
  bool busy = false;
  bool picking = false;
  bool reviewing = false;
  int processedPhotos = 0;
  AIResult? report;

  void _appendImages(List<XFile> selected) {
    if (selected.isEmpty || !mounted) return;
    // Las imágenes seleccionadas son una sola caja, capturada desde distintos lados.
    final existing = photos.map((file) => file.path).toSet();
    setState(() {
      photos.addAll(selected.where((file) => existing.add(file.path)));
      report = null; // Toda foto nueva exige repetir el análisis de ese lote.
    });
  }

  Future<void> _capture() async {
    if (busy || picking || reviewing) return;
    setState(() => picking = true);
    try {
      final file = await picker.pickImage(source: ImageSource.camera,
        imageQuality: 100, maxWidth: 3500);
      if (file != null) _appendImages([file]);
    } catch (error) {
      if (mounted) notice(context, tr('No se pudo completar la acción. Intenta otra vez.', 'Could not complete this action. Please try again.'));
    } finally { if (mounted) setState(() => picking = false); }
  }

  Future<void> _fromGallery() async {
    if (busy || picking || reviewing) return;
    setState(() => picking = true);
    try {
      final items = await picker.pickMultiImage(imageQuality: 100, maxWidth: 3500);
      _appendImages(items);
    } catch (error) {
      if (mounted) notice(context, tr('No se pudo completar la acción. Intenta otra vez.', 'Could not complete this action. Please try again.'));
    } finally { if (mounted) setState(() => picking = false); }
  }

  void _removePhoto(int index) {
    if (busy || picking || reviewing || index < 0 || index >= photos.length) return;
    setState(() {
      photos.removeAt(index);
      report = null;
    });
  }

  void _clearBatch() {
    if (busy) return;
    setState(() {
      photos.clear();
      report = null;
      processedPhotos = 0;
    });
  }

  Future<void> _analyzePhotos() async {
    if (busy || picking || reviewing || photos.isEmpty) return;
    // Copia estable, por si se interrumpe la selección mientras llega un resultado.
    final selected = List<XFile>.of(photos);
    setState(() { busy = true; processedPhotos = 0; report = null; });
    final chunks = <String>[];
    var ocrResponded = false;
    const ocr = MedicineOcrService();
    String? ocrErrorCode;
    try {
      for (final photo in selected) {
        if (!mounted) return;
        try {
          final text = await ocr.recognizePhoto(photo.path);
          ocrResponded = true;
          chunks.add(text.trim());
        } catch (error) {
          chunks.add('');
          ocrErrorCode = switch (error) {
            PlatformException(:final code) => code,
            TimeoutException() => 'OCR_TIMEOUT',
            _ => 'OCR_ENGINE',
          };
          debugPrint('MEDIKIT OCR: $error');
        }
        if (mounted) setState(() => processedPhotos++);
      }
    } finally {
      try { await ocr.close(); } catch (error) {
        debugPrint('MEDIKIT: no se pudo cerrar el OCR: $error');
      }
    }
    if (!mounted) return;
    final combined = ScanBatch.combineTexts(chunks);
    if (combined.isEmpty) {
      setState(() { busy = false; });
      final message = t(ocrResponded ? 'ocr_empty' : 'ocr_unavailable');
      notice(context, ocrResponded || ocrErrorCode == null
          ? message : '$message ($ocrErrorCode)');
      return;
    }
    try {
      final result = await widget.analyze(combined, selected.map((photo) => photo.path).toList());
      if (mounted) setState(() { report = result; });
    } catch (error) {
      if (mounted) notice(context, tr('No se pudo completar la acción. Intenta otra vez.', 'Could not complete this action. Please try again.'));
    } finally {
      if (mounted) setState(() { busy = false; });
    }
  }

  Future<void> _review() async {
    final current = report;
    if (current == null || busy || picking || reviewing) return;
    setState(() => reviewing = true);
    try {
      final saved = await widget.onReview(current.medicine, current.catalogMatches);
      if (saved && mounted) _clearBatch();
    } finally { if (mounted) setState(() => reviewing = false); }
  }

  Widget _field(String label, String? value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 120, child: Text(label,
        style: const TextStyle(color: muted, fontSize: 12))),
      Expanded(child: Text((value ?? '').trim().isEmpty ? t('unknown') : value!,
        style: TextStyle(fontWeight: FontWeight.w700,
          color: (value ?? '').trim().isEmpty ? muted : navy))),
    ]),
  );

  Widget _photoStrip() => SizedBox(
    height: 132,
    child: ListView.separated(scrollDirection: Axis.horizontal,
      itemCount: photos.length,
      separatorBuilder: (_, __) => const SizedBox(width: 10),
      itemBuilder: (context, index) => SizedBox(width: 114, child: Stack(
        children: [
          Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(18),
            child: Image.file(File(photos[index].path), fit: BoxFit.cover, cacheWidth: 360,
              errorBuilder: (_, __, ___) => ColoredBox(
                color: pale, child: Center(child: Icon(Icons.broken_image_outlined,
                  color: muted))))),
          ),
          Positioned(left: 8, bottom: 8, child: DecoratedBox(
            decoration: BoxDecoration(color: Colors.black54,
              borderRadius: BorderRadius.circular(10)),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text('${index + 1}',
                style: const TextStyle(color: Colors.white,
                  fontWeight: FontWeight.w700, fontSize: 12))))),
          Positioned(top: 5, right: 5, child: Material(
            color: Colors.black54, shape: const CircleBorder(),
            child: InkWell(customBorder: const CircleBorder(),
              onTap: busy ? null : () => _removePhoto(index),
              child: Padding(padding: const EdgeInsets.all(5),
                child: Icon(Icons.close, size: 18,
                  color: busy ? Colors.white38 : Colors.white))))),
        ],
      )),
    ),
  );

  @override Widget build(BuildContext context) {
    final medicine = report?.medicine;
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      PageTitle(title: t('scan'), subtitle: tr('Una o varias fotos del mismo envase.','One or more photos of the same package.'),
        icon: Icons.document_scanner_outlined),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (photos.isEmpty)
            Container(height: 172, width: double.infinity,
              decoration: BoxDecoration(color: pale,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFFCADEDA))),
              child: Column(mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_photo_alternate_outlined,
                    color: pine, size: 43),
                  const SizedBox(height: 12),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(t('multi_photo_hint'), textAlign: TextAlign.center,
                      style: TextStyle(color: pineDark, fontSize: 13))),
                ]))
          else ...[
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${t('photos')}: ${photos.length}',
                style: const TextStyle(fontWeight: FontWeight.w800,
                  color: navy, fontSize: 16)),
              TextButton(onPressed: busy || picking || reviewing ? null : _clearBatch,
                child: Text(t('clear_photos'))),
            ]),
            const SizedBox(height: 8),
            _photoStrip(),
          ],
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: busy || picking || reviewing ? null : _capture,
            icon: const Icon(Icons.camera_alt_outlined),
            label: Text(t('take_photo')))),
          const SizedBox(height: 9),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(
            onPressed: busy || picking || reviewing ? null : _fromGallery,
            icon: const Icon(Icons.collections_outlined),
            label: Text(t('multi_gallery')))),
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 15),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: pineDark, foregroundColor: textOn(pineDark)),
              onPressed: busy || picking || reviewing ? null : _analyzePhotos,
              icon: const Icon(Icons.document_scanner_outlined),
              label: Text('${t('analyze_photos')} (${photos.length})'))),
          ],
          if (busy) Padding(padding: const EdgeInsets.symmetric(vertical: 23),
            child: Column(children: [
              const LinearProgressIndicator(),
              const SizedBox(height: 10),
              Text('${t('analyzing')}  $processedPhotos/${photos.length}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted, fontSize: 12)),
            ])),
          if (report != null && !busy) ...[
            const SizedBox(height: 23),
            Text(t('detected'), style: const TextStyle(fontSize: 18,
              fontWeight: FontWeight.w900, color: navy)),
            const SizedBox(height: 10),
            Card(child: Padding(padding: const EdgeInsets.all(17),
              child: Column(children: [
                _field(t('name'), medicine?.name),
                _field(t('strength'), medicine?.strength),
                _field(t('form'), medicine?.form),
                _field(t('quantity'), medicine?.quantity?.toString()),
                _field(t('batch'), medicine?.batch),
                _field(t('expiry'), medicine?.expiry),
              ]))),
            const SizedBox(height: 12),
            Text(tr('Confirma los datos con el envase antes de guardarlos. Puedes editar cualquier campo.',
              'Check the details against the package before saving. You can edit every field.'),
              style: const TextStyle(color: muted, fontSize: 13, height: 1.4)),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: reviewing || picking ? null : _review, icon: const Icon(Icons.check_rounded),
              label: Text(tr('Revisar y guardar','Review and save')))),
          ],
        ])),
    ]);
  }
}

class MedicineEditor extends StatefulWidget {
  final MedicineStore store;
  final Medicine? original;
  final ExtractedMedicine? extracted;
  final List<CatalogMatch> catalogMatches;
  final ManualCatalog manualCatalog;
  final String ownerId;
  const MedicineEditor({super.key,required this.store,this.original,this.extracted,
    this.catalogMatches=const [], required this.manualCatalog, required this.ownerId});
  @override State<MedicineEditor> createState()=>_MedicineEditorState();
}
class _MedicineEditorState extends State<MedicineEditor> {
  final key=GlobalKey<FormState>();
  late final List<TextEditingController> ctrls;
  bool saving=false, suggestionsLoading=false;
  Timer? _suggestionTimer;
  List<CatalogMatch> suggestions=[];
  int _queryVersion=0;
  Future<void> _suggest(String value) async {
    _suggestionTimer?.cancel();
    final version=++_queryVersion;
    if(saving)return;
    if(value.trim().length<3){setState((){suggestions=[];suggestionsLoading=false;});return;}
    _suggestionTimer=Timer(const Duration(milliseconds:260),() async {
      if(!mounted||version!=_queryVersion)return;
      setState(()=>suggestionsLoading=!widget.manualCatalog.ready);
      try{
        await widget.manualCatalog.load();
        if(!mounted||version!=_queryVersion)return;
        final result=widget.manualCatalog.suggest(value);
        setState((){suggestions=result;suggestionsLoading=false;});
      }catch(_){if(mounted&&version==_queryVersion)setState((){suggestions=[];suggestionsLoading=false;});}
    });
  }
  void _applySuggestion(CatalogMatch m){
    _suggestionTimer?.cancel();_queryVersion++;
    setState((){
      ctrls[0].text=m.name;
      if(m.strength.trim().isNotEmpty)ctrls[1].text=m.strength;
      if(m.form.trim().isNotEmpty)ctrls[2].text=m.form;
      suggestions=[];suggestionsLoading=false;
    });
    FocusScope.of(context).unfocus();
  }
  Widget _suggestionList()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    if(suggestionsLoading)Padding(padding:const EdgeInsets.only(bottom:12),child:Text(tr('Buscando coincidencias…','Finding matches…'),style:const TextStyle(color:muted,fontSize:13))),
    if(suggestions.isNotEmpty)...[
      Text(tr('Sugerencias del catálogo','Catalog suggestions'),style:TextStyle(color:pine,fontWeight:FontWeight.w700)),
      const SizedBox(height:6),
      Card(child:Column(children:[for(final m in suggestions)ListTile(
        dense:true,title:Text(m.name,maxLines:2,overflow:TextOverflow.ellipsis),
        subtitle:Text([if(m.strength.isNotEmpty)m.strength,if(m.form.isNotEmpty)m.form].join(' · '),maxLines:2,overflow:TextOverflow.ellipsis),
        trailing:Icon(Icons.north_west_rounded,color:pine,size:18),onTap:saving?null:()=>_applySuggestion(m),
      )])),const SizedBox(height:12),
    ],
  ]);
  @override void initState(){
    super.initState();
    final m=widget.original,e=widget.extracted;
    ctrls=[
      TextEditingController(text:m?.name??e?.name??''),
      TextEditingController(text:m?.strength??e?.strength??''),
      TextEditingController(text:m?.form??e?.form??''),
      TextEditingController(text:m != null ? m.quantity.toString() : (e?.quantity?.toString() ?? '')),
      TextEditingController(text:'${m?.minimumStock??5}'),
      TextEditingController(text:m?.batch??e?.batch??''),
      TextEditingController(text:m?.expiry??e?.expiry??''),
      TextEditingController(text:m?.notes??''),
    ];
  }
  @override void dispose(){_suggestionTimer?.cancel();for(final c in ctrls){c.dispose();}super.dispose();}
  Widget field(int idx,String title,{bool mandatory=false,bool number=false,int lines=1})=>Padding(
    padding:const EdgeInsets.only(bottom:13),child:TextFormField(
      controller:ctrls[idx],maxLines:lines,enabled:!saving,
      onChanged:idx==0?_suggest:null,
      keyboardType:number?TextInputType.number:null,
      decoration:InputDecoration(labelText:title),
      validator:(s){
        final text=(s??'').trim();
        if(mandatory&&text.isEmpty)return t('required');
        if(number){final n=int.tryParse(text);if(n==null||n<0||n>999999)return t('invalid_number');}
        if(idx==6&&text.isNotEmpty){
          if(!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text))return t('invalid_date');
          final date=DateTime.tryParse(text);
          if(date==null||formatDate(date)!=text)return t('invalid_date');
        }
        return null;
      },
    ));
  Future<void> pickDate()async{
    final now=DateTime.now();
    final parsed=DateTime.tryParse(ctrls[6].text)??now;
    final current=parsed.isBefore(DateTime(2000))||parsed.isAfter(DateTime(2100))?now:parsed;
    final date=await showDatePicker(context:context,initialDate:current,
      firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(date!=null&&mounted)ctrls[6].text=formatDate(date);
  }
  Future<void> save()async{
    if(!key.currentState!.validate()||saving)return;
    _suggestionTimer?.cancel();_queryVersion++;
    setState(()=>saving=true);
    try{
      final data=Medicine(
        profileId:widget.ownerId,
        id:widget.original?.id??DateTime.now().microsecondsSinceEpoch.toString(),
        name:ctrls[0].text.trim(),strength:ctrls[1].text.trim(),form:ctrls[2].text.trim(),
        quantity:int.parse(ctrls[3].text),minimumStock:int.parse(ctrls[4].text),
        batch:ctrls[5].text.trim(),expiry:ctrls[6].text.trim(),notes:ctrls[7].text.trim(),
        createdAt:widget.original?.createdAt??DateTime.now());
      await widget.store.saveMedicine(data);
      if(mounted)Navigator.of(context).pop(true);
    }catch(e){if(mounted)notice(context,'$e');}
    finally{if(mounted)setState(()=>saving=false);}
  }
  Future<void> delete()async{
    if(widget.original==null||saving)return;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:Text(t('confirm_delete')),content:Text(t('delete_desc')),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('cancel'))),
        TextButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('delete')))]));
    if(yes!=true||!mounted||saving)return;
    setState(()=>saving=true);
    try{await widget.store.deleteMedicine(widget.original!.id);if(mounted)Navigator.pop(context);}
    catch(e){if(mounted){setState(()=>saving=false);notice(context,tr('No se pudo eliminar.','Could not delete.'));}}
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:Text(t(widget.original==null?'new_med':'edit_med')),
      actions:widget.original!=null?[IconButton(onPressed:delete,icon:const Icon(Icons.delete_outline,color:danger))]:null),
    body:Form(key:key,child:ListView(padding:const EdgeInsets.all(20),children:[
      Row(children:[ProfileAvatar(profile:widget.store.profileFor(widget.ownerId),radius:15),const SizedBox(width:9),Expanded(child:Text(profileName(widget.store.profileFor(widget.ownerId)),style:const TextStyle(fontWeight:FontWeight.w700)))]),const SizedBox(height:16),
      field(0,t('name'),mandatory:true),_suggestionList(),field(1,t('strength')),field(2,t('form')),
      Row(children:[Expanded(child:field(3,t('quantity'),number:true)),const SizedBox(width:10),
        Expanded(child:field(4,t('minimum'),number:true))]),
      field(5,t('batch')),
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(child:field(6,'${t('expiry')} (AAAA-MM-DD)')),
        IconButton(onPressed:pickDate,icon:Icon(Icons.calendar_month_outlined,color:pine)),
      ]),
      field(7,t('notes'),lines:3),
      if(widget.catalogMatches.isNotEmpty)...[
        Text(tr('Otras coincidencias del catálogo','Other catalog matches'),style:const TextStyle(fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:6),
        ...widget.catalogMatches.take(4).map((m)=>Card(child:ListTile(
          title:Text(m.name),subtitle:Text([m.strength,m.form].where((v)=>v.isNotEmpty).join(' · '),
            style:const TextStyle(fontSize:11,color:muted)),
          trailing:Icon(Icons.add_circle_outline,color:pine),
          onTap:saving?null:()=>_applySuggestion(m),
        ))),
        const SizedBox(height:10),
      ],
      SizedBox(width:double.infinity,child:FilledButton.icon(
        onPressed:saving?null:save,icon:const Icon(Icons.save_outlined),label:Text(t('save')))),
    ])),
  );
}

class ScheduleTab extends StatelessWidget {
  final MedicineStore store;
  final MediKitNotifications notifications;
  final DoseHistory history;
  final VoidCallback onAlerts;
  const ScheduleTab({super.key, required this.store,
    required this.notifications, required this.onAlerts, required this.history});
  Future<void> editor(BuildContext context,[MedicineSchedule? schedule])async{
    if(store.currentMedicines.isEmpty){notice(context,t('choose_med'));return;}
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>ScheduleEditor(
      store:store,original:schedule)));
  }
  Future<void> remove(BuildContext context,MedicineSchedule s)async{
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:Text(t('confirm_delete')),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('cancel'))),
        TextButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('delete')))]));
    if(yes==true){try{await store.deleteSchedule(s.id);}catch(e){if(context.mounted)notice(context,'$e');}}
  }
  @override Widget build(BuildContext context){
    final items=[...store.currentSchedules]..sort((a,b)=>(a.hour*60+a.minute).compareTo(b.hour*60+b.minute));
    return Column(children:[
      PageTitle(title:t('schedule'),subtitle:t('schedule_sub'),icon:Icons.alarm_on_outlined),
      Padding(padding:const EdgeInsets.fromLTRB(20,0,20,10),child:Card(child:ListTile(leading:Icon(Icons.fact_check_outlined,color:pine),title:Text(tr('Tomas de hoy e historial','Today and dose history')),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DoseLogScreen(store:store,history:history)))))),
      if (!notifications.enabled || !notifications.permissionGranted)
        Padding(padding:const EdgeInsets.fromLTRB(20,0,20,12), child:Card(
          child:ListTile(
            leading:const Icon(Icons.notifications_off_outlined,color:warning),
            title:Text(t('notify_enable')),
            subtitle:Text(t('notify_permission_hint')),
            trailing:const Icon(Icons.chevron_right), onTap:onAlerts,
          ),
        )),
      Expanded(child:items.isEmpty?Center(child:Padding(padding:const EdgeInsets.all(24),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.alarm_off_outlined,color:muted,size:60),const SizedBox(height:10),
          Text(t('no_schedules'),textAlign:TextAlign.center,style:const TextStyle(color:muted)),
        ]))):ListView.builder(padding:const EdgeInsets.symmetric(horizontal:20),
        itemCount:items.length,itemBuilder:(context,i){
          final s=items[i];
          final m=store.currentMedicines.where((m)=>m.id==s.medicineId);
          final name=m.isEmpty?t('unknown'):m.first.name;
          final days=s.weekdays.length==7?t('everyday'):s.weekdays.join(' · ');
          return Padding(padding:const EdgeInsets.only(bottom:10),child:Card(child:ListTile(
            contentPadding:const EdgeInsets.fromLTRB(13,11,5,11),
            leading:CircleAvatar(backgroundColor:pale,child:Icon(Icons.access_time,color:pine)),
            title:Text('${s.timeLabel} · $name',style:const TextStyle(fontWeight:FontWeight.w900,color:navy)),
            subtitle:Text([days,if(s.dose.isNotEmpty)s.dose,if(s.notes.isNotEmpty)s.notes].join(' · '),
              maxLines:2,overflow:TextOverflow.ellipsis),
            trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              IconButton(onPressed:()=>editor(context,s),icon:Icon(Icons.edit_outlined,color:pine)),
              IconButton(onPressed:()=>remove(context,s),icon:const Icon(Icons.delete_outline,color:danger)),
            ]),onTap:()=>editor(context,s),
          )));
        })),
      Padding(padding:const EdgeInsets.fromLTRB(20,9,20,16),child:SizedBox(width:double.infinity,
        child:FilledButton.icon(onPressed:store.currentMedicines.isEmpty?null:()=>editor(context),
          icon:const Icon(Icons.add_alarm_outlined),label:Text(t('new_schedule'))))),
    ]);
  }
}

class ScheduleEditor extends StatefulWidget {
  final MedicineStore store;
  final MedicineSchedule? original;
  const ScheduleEditor({super.key,required this.store,this.original});
  @override State<ScheduleEditor> createState()=>_ScheduleEditorState();
}
class _ScheduleEditorState extends State<ScheduleEditor>{
  late String medId;
  late TimeOfDay time;
  late Set<int> selectedDays;
  late String meal;
  late TextEditingController dose,notes,start,end;
  bool busy=false;
  @override void initState(){
    super.initState();
    final s=widget.original;
    medId=s?.medicineId??widget.store.currentMedicines.first.id;
    time=TimeOfDay(hour:s?.hour??8,minute:s?.minute??0);
    selectedDays=(s?.weekdays??[1,2,3,4,5,6,7]).toSet();
    meal=s?.mealTiming??'';
    dose=TextEditingController(text:s?.dose??'');
    notes=TextEditingController(text:s?.notes??'');
    start=TextEditingController(text:s?.startDate??formatDate(DateTime.now()));
    end=TextEditingController(text:s?.endDate??'');
  }
  @override void dispose(){for(final c in [dose,notes,start,end]){c.dispose();}super.dispose();}
  Future<void> pickDay(TextEditingController c)async{
    final parsed=DateTime.tryParse(c.text)??DateTime.now();
    final current=parsed.isBefore(DateTime(2000))||parsed.isAfter(DateTime(2100))?DateTime.now():parsed;
    final date=await showDatePicker(context:context,initialDate:current,
      firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(date!=null&&mounted)setState(()=>c.text=formatDate(date));
  }
  Future<void> save()async{
    if(busy||selectedDays.isEmpty){notice(context,t('days'));return;}
    final from=DateTime.tryParse(start.text),to=DateTime.tryParse(end.text);
    if(start.text.isNotEmpty&&from==null||end.text.isNotEmpty&&to==null||
      from!=null&&to!=null&&from.isAfter(to)){
      notice(context,t('invalid_date'));return;
    }
    setState(()=>busy=true);
    try{
      await widget.store.saveSchedule(MedicineSchedule(
        id:widget.original?.id??DateTime.now().microsecondsSinceEpoch.toString(),
        medicineId:medId,hour:time.hour,minute:time.minute,
        weekdays:selectedDays.toList()..sort(),mealTiming:meal,
        dose:dose.text.trim(),notes:notes.text.trim(),
        startDate:start.text,endDate:end.text));
      if(mounted)Navigator.pop(context);
    }catch(e){if(mounted)notice(context,'$e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context){
    const dayNamesEs=['L','M','X','J','V','S','D'];
    const dayNamesEn=['M','T','W','T','F','S','S'];
    final labels=appLanguage.value=='es'?dayNamesEs:dayNamesEn;
    return Scaffold(appBar:AppBar(title:Text(t(widget.original==null?'new_schedule':'edit_schedule'))),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        Text(t('medicine'),style:const TextStyle(fontWeight:FontWeight.w800,color:navy)),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(initialValue:medId,isExpanded:true,
          items:widget.store.currentMedicines.map((m)=>DropdownMenuItem(value:m.id,
            child:Text(m.name,maxLines:1,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:(v){if(v!=null)setState(()=>medId=v);}),
        const SizedBox(height:16),
        OutlinedButton.icon(onPressed:()async{
          final chosen=await showTimePicker(context:context,initialTime:time);
          if(chosen!=null&&mounted)setState(()=>time=chosen);
        },icon:const Icon(Icons.access_time),label:Text('${t('time')}: ${time.format(context)}')),
        const SizedBox(height:16),
        Text(t('days'),style:const TextStyle(fontWeight:FontWeight.w800,color:navy)),
        const SizedBox(height:9),
        Wrap(spacing:8,runSpacing:8,children:List.generate(7,(i){
          final day=i+1;
          return FilterChip(label:Text(labels[i]),selected:selectedDays.contains(day),
            onSelected:(v)=>setState((){if(v){selectedDays.add(day);}else{selectedDays.remove(day);}}));
        })),
        const SizedBox(height:14),
        TextField(controller:dose,decoration:InputDecoration(labelText:t('dose'))),
        const SizedBox(height:14),
        DropdownButtonFormField<String>(initialValue:meal,
          decoration:InputDecoration(labelText:t('meal')),
          items:['','before','after'].map((v)=>DropdownMenuItem(value:v,child:Text(
            v=='before'?t('before_meal'):v=='after'?t('after_meal'):t('anytime')))).toList(),
          onChanged:(v){if(v!=null)setState(()=>meal=v);}),
        const SizedBox(height:14),
        Row(children:[Expanded(child:TextField(controller:start,readOnly:true,
          onTap:()=>pickDay(start),decoration:InputDecoration(labelText:t('start'),
          suffixIcon:const Icon(Icons.event_outlined)))),const SizedBox(width:9),
          Expanded(child:TextField(controller:end,readOnly:true,onTap:()=>pickDay(end),
            decoration:InputDecoration(labelText:t('end'),
              suffixIcon:const Icon(Icons.event_outlined))))]),
        const SizedBox(height:14),
        TextField(controller:notes,maxLines:3,decoration:InputDecoration(labelText:t('notes'))),
        const SizedBox(height:21),
        SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:busy?null:save,
          icon:const Icon(Icons.save_outlined),label:Text(t('save')))),
      ]));
  }
}

class SettingsTab extends StatelessWidget{
  final MedicineStore store;
  final LocalAccess access;
  final DoseHistory history;
  final MediKitNotifications notifications;
  final VoidCallback onAlerts;
  const SettingsTab({super.key, required this.store, required this.access,
    required this.history, required this.notifications, required this.onAlerts});
  Future<void> restore(BuildContext context)async{
    try{
      final value=await showDialog<String>(context:context,
        builder:(_)=>const _PasteBackupDialog());
      if(value==null||!context.mounted)return;
      final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
        title:Text(t('import_backup')),
        content:Text(t('restore_warning')),
        actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('cancel'))),
          FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('save')))]));
      if(ok!=true)return;
      await store.importJson(value);
      if(context.mounted)notice(context,t('restored'));
    }catch(e){if(context.mounted)notice(context,'$e');}
  }
  @override Widget build(BuildContext context)=>ListView(
    padding:const EdgeInsets.only(bottom:32),children:[
      PageTitle(title:tr('Perfil','Profile'),subtitle:tr('Tu cuenta y preferencias','Your account and preferences'),icon:Icons.person_outline),
      Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
        Card(child:Column(children:[
          ListTile(leading:CircleAvatar(backgroundColor:pale,child:Icon(Icons.person_rounded,color:pine)),
            title:Text(access.name.isEmpty?tr('Modo invitado','Guest mode'):access.name),
            subtitle:Text(tr('Datos guardados en este dispositivo','Data stored on this device')),
            trailing:TextButton(onPressed:access.lock,child:Text(access.hasAccount?tr('Bloquear','Lock'):tr('Acceso','Access')))),
          const Divider(height:1),
          ListTile(leading:Icon(Icons.group_outlined,color:pine),title:Text(tr('Perfiles familiares','Family profiles')),
            subtitle:Text(tr('${store.profiles.length} perfiles','${store.profiles.length} profiles')),trailing:const Icon(Icons.chevron_right),
            onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>FamilyProfilesScreen(store:store)))),
          const Divider(height:1),
          ListTile(leading:Icon(Icons.fact_check_outlined,color:pine),title:Text(tr('Historial de tomas','Dose history')),trailing:const Icon(Icons.chevron_right),
            onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DoseLogScreen(store:store,history:history)))),
        ])),const SizedBox(height:22),
        Text(t('lang'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:10),
        Card(child:Padding(padding:const EdgeInsets.all(15),child:SegmentedButton<String>(
          segments:[ButtonSegment(value:'es',label:Text(t('spanish'))),
            ButtonSegment(value:'en',label:Text(t('english')))],
          selected:{appLanguage.value},onSelectionChanged:(v)async{
            try{
              await changeLanguage(v.first);
              await notifications.sync(store);
            }catch(e){if(context.mounted)notice(context,'$e');}
          }))),
        const SizedBox(height:22),
        Text(t('notification_center'),style:const TextStyle(
          fontSize:18,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:9),
        Card(child:ListTile(
          leading:Icon(Icons.notifications_active_outlined,color:pine),
          title:Text(t('notify_settings')),
          subtitle:Text(notifications.enabled && notifications.permissionGranted
            ? t('notify_on') : t('notify_off')),
          trailing:const Icon(Icons.chevron_right), onTap:onAlerts,
        )),
        const SizedBox(height:22),
        Text(tr('Apariencia','Appearance'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w700,color:navy)),
        const SizedBox(height:9),
        Card(child:Column(children:[for(final p in palettes)ListTile(
          leading:Row(mainAxisSize:MainAxisSize.min,children:[CircleAvatar(radius:12,backgroundColor:p.primary),const SizedBox(width:3),CircleAvatar(radius:9,backgroundColor:p.accent)]),
          title:Text(p.name),trailing:appPalette.value.id==p.id?Icon(Icons.check_circle,color:pine):null,
          onTap:()async{try{await changePalette(p);}catch(_){if(context.mounted)notice(context,tr('No se pudo guardar el tema.','Could not save theme.'));}},
        )])),
        const SizedBox(height:22),
        Text(t('backup'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:9),
        Card(child:Column(children:[
          ListTile(leading:Icon(Icons.copy_all_outlined,color:pine),
            title:Text(t('copy_backup')),trailing:const Icon(Icons.chevron_right),
            onTap:()async{
              await Clipboard.setData(ClipboardData(text:store.exportJson()));
              if(context.mounted)notice(context,t('backup_copied'));
            }),
          const Divider(height:1),
          ListTile(leading:Icon(Icons.restore_outlined,color:pine),
            title:Text(t('import_backup')),trailing:const Icon(Icons.chevron_right),
            onTap:()=>restore(context)),
        ])),
        const SizedBox(height:22),
        Text(t('about'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:9),
        Card(child:ListTile(
          leading:Icon(Icons.privacy_tip_outlined,color:pine),
          title:Text(t('privacy_title')),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const MedikitPrivacyScreen())),
        )),
        const SizedBox(height:9),
        Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('MEDIKIT · 8.0',style:TextStyle(color:navy,fontSize:18,fontWeight:FontWeight.w900)),
          const SizedBox(height:9),Text(t('about_short'),
            style:const TextStyle(color:muted,fontSize:12,height:1.5)),
        ]))),
      ])),
    ]);
}


/// El controlador vive hasta que Flutter desmonta el diálogo, evitando
/// los errores de controladores liberados antes de finalizar la animación.
class _PasteBackupDialog extends StatefulWidget {
  const _PasteBackupDialog();
  @override State<_PasteBackupDialog> createState() => _PasteBackupDialogState();
}
class _PasteBackupDialogState extends State<_PasteBackupDialog> {
  final controller = TextEditingController();
  @override void dispose() { controller.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => AlertDialog(
    title: Text(t('import_backup')),
    content: TextField(controller:controller,minLines:4,maxLines:8,
      decoration:InputDecoration(hintText:t('paste'))),
    actions: [TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('cancel'))),
      FilledButton(onPressed:()=>Navigator.pop(context,controller.text),child:Text(t('save')))],
  );
}


