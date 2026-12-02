import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage();
  runApp(const MediKitApp());
}

class MediKitApp extends StatefulWidget {
  const MediKitApp({super.key});
  @override State<MediKitApp> createState() => _MediKitAppState();
}
class _MediKitAppState extends State<MediKitApp> with WidgetsBindingObserver {
  final store = MedicineStore();
  final catalog = CatalogService();
  final notifications = MediKitNotifications();
  bool _modelsLoaded = false;
  late final ai = MediKitAI(catalog);
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeData();
    _initializeModels();
  }
  Future<void> _initializeData() async {
    await Future.wait([store.load(), notifications.initialize()]);
    store.addListener(_onStoreChanged);
    await notifications.sync(store);
    if (mounted) setState(() {});
  }
  void _onStoreChanged() { unawaited(notifications.sync(store)); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && store.isReady && notifications.ready) {
      unawaited(notifications.refreshTimezoneAndSync(store));
    }
  }
  Future<void> _initializeModels() async {
    try {
      await catalog.load();
      await ai.load();
    } finally {
      if (mounted) setState(() { _modelsLoaded = true; });
    }
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_onStoreChanged);
    ai.dispose(); notifications.dispose(); store.dispose(); super.dispose();
  }
  @override Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: appLanguage,
    builder: (context, lang, _) => AnimatedBuilder(
      animation: Listenable.merge([store, notifications]),
      builder: (context, _) => MaterialApp(
        title: 'MEDIKIT', debugShowCheckedModeBanner: false,
        locale: Locale(lang),
        supportedLocales: const [Locale('es'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: medikitTheme(),
        home: store.isReady && _modelsLoaded ? MediKitShell(store: store, catalog: catalog, ai: ai, notifications: notifications)
            : Scaffold(body: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center,
              children: [const CircularProgressIndicator(), const SizedBox(height: 18), Text(t('loading'))]))),
      ),
    ),
  );
}

void notice(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class MediKitShell extends StatefulWidget {
  final MedicineStore store;
  final CatalogService catalog;
  final MediKitAI ai;
  final MediKitNotifications notifications;
  const MediKitShell({super.key, required this.store, required this.catalog,
    required this.ai, required this.notifications});
  @override State<MediKitShell> createState() => _MediKitShellState();
}
class _MediKitShellState extends State<MediKitShell> {
  int tab = 0;
  Future<bool> add([Medicine? medicine, ExtractedMedicine? extracted,
      List<CatalogMatch> matches = const []]) async {
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (_) => MedicineEditor(store: widget.store, original: medicine,
        extracted: extracted, catalogMatches: matches)));
    return result == true;
  }
  void openNotificationCenter() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => NotificationCenterScreen(
        store: widget.store, notifications: widget.notifications)));
  }
  @override Widget build(BuildContext context) {
    final tabs = <Widget>[
      HomeTab(store: widget.store, onScan: () => setState(() => tab = 2),
        onAdd: () { add(); }, onAlerts: openNotificationCenter),
      CabinetTab(store: widget.store, onAdd: () { add(); }, onOpen: (m) { add(m); }),
      ScanTab(store: widget.store, ai: widget.ai, onReview: (e,m) => add(null,e,m)),
      ScheduleTab(store: widget.store, notifications: widget.notifications,
        onAlerts: openNotificationCenter),
      SettingsTab(store: widget.store, catalog: widget.catalog, ai: widget.ai,
        notifications: widget.notifications, onAlerts: openNotificationCenter),
    ];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: tab, children: tabs)),
      bottomNavigationBar: NavigationBar(
        height: 74, selectedIndex: tab, indicatorColor: pale,
        backgroundColor: Colors.white,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded,color:pine),label:t('home')),
          NavigationDestination(icon: const Icon(Icons.medication_outlined),
            selectedIcon: const Icon(Icons.medication,color:pine),label:t('cabinet')),
          NavigationDestination(icon: const Icon(Icons.document_scanner_outlined),
            selectedIcon: const Icon(Icons.document_scanner,color:pine),label:t('scan')),
          NavigationDestination(icon: const Icon(Icons.event_note_outlined),
            selectedIcon: const Icon(Icons.event_note,color:pine),label:t('schedule')),
          NavigationDestination(icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings,color:pine),label:t('settings')),
        ],
      ),
    );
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
class InfoTile extends StatelessWidget {
  final String title, value;
  final IconData icon;
  final Color color;
  const InfoTile({super.key, required this.title, required this.value,
    required this.icon, this.color = pine});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 23),
        const SizedBox(height: 11),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 26, height: 1, fontWeight: FontWeight.w900,
            color: navy)),
        const SizedBox(height: 7),
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: muted, fontSize: 12, height: 1.15)),
      ]),
    ),
  );
}

class HomeTab extends StatelessWidget {
  final MedicineStore store;
  final VoidCallback onScan,onAdd,onAlerts;
  const HomeTab({super.key,required this.store,required this.onScan,
    required this.onAdd, required this.onAlerts});
  @override Widget build(BuildContext context) {
    final near=store.medicines.where((m)=>m.nearExpiry||m.expired).toList();
    final low=store.medicines.where((m)=>m.lowStock).toList();
    final today=store.schedules.where((s)=>s.activeOn(DateTime.now())).length;
    return ListView(padding:const EdgeInsets.fromLTRB(20,20,20,32),children:[
      Container(padding:const EdgeInsets.all(23),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(28),
          gradient:const LinearGradient(colors:[Color(0xFF08796D),Color(0xFF38B69F)],begin:Alignment.topLeft,end:Alignment.bottomRight)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[const Icon(Icons.local_hospital_rounded,color:Colors.white,size:25),
            const SizedBox(width:8),Text('MEDIKIT',style:TextStyle(color:Colors.white.withValues(alpha:.94),fontSize:17,fontWeight:FontWeight.w900,letterSpacing:2))]),
          const SizedBox(height:25),Text(t('welcome'),style:const TextStyle(color:Colors.white,fontSize:27,fontWeight:FontWeight.w900)),
          const SizedBox(height:6),Text(t('home_sub'),style:const TextStyle(color:Colors.white,height:1.4)),
          const SizedBox(height:21),Row(children:[
            Expanded(child:FilledButton.icon(onPressed:onScan,
              style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:pine),
              icon:const Icon(Icons.camera_alt_outlined),label:Text(t('scan')))),
            const SizedBox(width:10),IconButton.filledTonal(onPressed:onAdd,
              style:IconButton.styleFrom(backgroundColor:Colors.white24),
              icon:const Icon(Icons.add,color:Colors.white)),
          ]),
        ])),
      const SizedBox(height:22),
      Row(children: [
        Expanded(child:Text(t('results'),style:const TextStyle(
          fontSize:19,fontWeight:FontWeight.w900,color:navy))),
        IconButton(tooltip: t('notification_center'), onPressed:onAlerts,
          icon:const Icon(Icons.notifications_none_outlined, color:pine)),
      ]),
      const SizedBox(height:12),GridView(
        shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
        gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount:2,mainAxisExtent:174,crossAxisSpacing:12,mainAxisSpacing:12),
        children:[
          InfoTile(title:t('total'),value:'${store.medicines.length}',icon:Icons.medication_outlined),
          InfoTile(title:t('expiring'),value:'${near.length}',icon:Icons.event_busy_outlined,color:warning),
          InfoTile(title:t('low'),value:'${low.length}',icon:Icons.inventory_2_outlined,color:danger),
          InfoTile(title:t('today'),value:'$today',icon:Icons.alarm_on_outlined),
        ]),
      const SizedBox(height:19),
      if(near.isNotEmpty) ...[
        Text(t('expiring'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800,color:navy)),
        const SizedBox(height:9),
        ...near.take(4).map((m)=>Card(child:ListTile(
          leading:const Icon(Icons.warning_amber_rounded,color:danger),
          title:Text(m.name,style:const TextStyle(fontWeight:FontWeight.w800)),
          subtitle:Text('${t('expiry')}: ${m.expiry}'),
        ))),const SizedBox(height:12),
      ],
    ]);
  }
}

class CabinetTab extends StatefulWidget {
  final MedicineStore store;
  final VoidCallback onAdd;
  final void Function(Medicine) onOpen;
  const CabinetTab({super.key,required this.store,required this.onAdd,required this.onOpen});
  @override State<CabinetTab> createState()=>_CabinetTabState();
}
class _CabinetTabState extends State<CabinetTab> {
  String search='';
  @override Widget build(BuildContext context) {
    final list=widget.store.medicines.where((m)=>
      '${m.name} ${m.strength}'.toLowerCase().contains(search.toLowerCase())).toList();
    return Column(children:[
      PageTitle(title:t('cabinet'),subtitle:t('cabinet_sub'),icon:Icons.medication_liquid_outlined),
      Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:TextField(
        onChanged:(s)=>setState(()=>search=s),
        decoration:InputDecoration(hintText:t('search'),prefixIcon:const Icon(Icons.search)))),
      const SizedBox(height:11),
      Expanded(child:list.isEmpty?Center(child:Padding(padding:const EdgeInsets.all(30),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.medical_services_outlined,color:muted,size:65),const SizedBox(height:12),
          Text(t('empty'),style:const TextStyle(fontSize:19,fontWeight:FontWeight.w900,color:navy)),
          const SizedBox(height:9),Text(t('empty_desc'),textAlign:TextAlign.center,style:const TextStyle(color:muted)),
        ]))):ListView.builder(padding:const EdgeInsets.symmetric(horizontal:20),
        itemCount:list.length,itemBuilder:(context,i) {
          final m=list[i];
          return Padding(padding:const EdgeInsets.only(bottom:10),child:Card(child:ListTile(
            contentPadding:const EdgeInsets.symmetric(horizontal:17,vertical:9),
            leading:CircleAvatar(backgroundColor:pale,child:const Icon(Icons.vaccines_outlined,color:pine)),
            title:Text(m.name,style:const TextStyle(color:navy,fontWeight:FontWeight.w800)),
            subtitle:Text([
              if(m.strength.isNotEmpty)m.strength,
              '${t('stock')}: ${m.quantity}',
              if(m.expiry.isNotEmpty)'${t('expiry')}: ${m.expiry}',
            ].join(' · '),maxLines:2,overflow:TextOverflow.ellipsis),
            trailing:const Icon(Icons.chevron_right,color:pine),
            onTap:()=>widget.onOpen(m),
          )));
        })),
      Padding(padding:const EdgeInsets.fromLTRB(20,8,20,16),child:SizedBox(width:double.infinity,
        child:FilledButton.icon(onPressed:widget.onAdd,icon:const Icon(Icons.add),label:Text(t('add'))))),
    ]);
  }
}

class ScanTab extends StatefulWidget {
  final MedicineStore store;
  final MediKitAI ai;
  final Future<bool> Function(ExtractedMedicine, List<CatalogMatch>) onReview;
  const ScanTab({super.key, required this.store, required this.ai,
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
  int processedPhotos = 0;
  String ocr = '';
  AIResult? report;

  void _appendImages(List<XFile> selected) {
    if (selected.isEmpty || !mounted) return;
    // Las imágenes seleccionadas son una sola caja, capturada desde distintos lados.
    final existing = photos.map((file) => file.path).toSet();
    setState(() {
      photos.addAll(selected.where((file) => existing.add(file.path)));
      ocr = '';
      report = null; // Toda foto nueva exige repetir el análisis de ese lote.
    });
  }

  Future<void> _capture() async {
    if (busy) return;
    try {
      final file = await picker.pickImage(source: ImageSource.camera,
        imageQuality: 100, maxWidth: 3500);
      if (file != null) _appendImages([file]);
    } catch (error) {
      if (mounted) notice(context, '${t('warning')}: $error');
    }
  }

  Future<void> _fromGallery() async {
    if (busy) return;
    try {
      final items = await picker.pickMultiImage(imageQuality: 100, maxWidth: 3500);
      _appendImages(items);
    } catch (error) {
      if (mounted) notice(context, '${t('warning')}: $error');
    }
  }

  void _removePhoto(int index) {
    if (busy) return;
    setState(() {
      photos.removeAt(index);
      report = null;
      ocr = '';
    });
  }

  void _clearBatch() {
    if (busy) return;
    setState(() {
      photos.clear();
      ocr = '';
      report = null;
      processedPhotos = 0;
    });
  }

  Future<void> _analyzePhotos() async {
    if (busy || photos.isEmpty) return;
    // Copia estable, por si se interrumpe la selección mientras llega un resultado.
    final selected = List<XFile>.of(photos);
    setState(() { busy = true; processedPhotos = 0; report = null; ocr = ''; });
    final chunks = <String>[];
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      for (final photo in selected) {
        try {
          final text = await const MedicineOcrService().recognizePhoto(recognizer, photo.path);
          chunks.add(text.trim());
        } catch (error) {
          chunks.add('');
          debugPrint('MEDIKIT OCR: fallo en ${photo.path}: $error');
        }
        if (mounted) setState(() => processedPhotos++);
      }
    } finally {
      try { await recognizer.close(); } catch (error) {
        debugPrint('MEDIKIT: no se pudo cerrar el OCR: $error');
      }
    }
    if (!mounted) return;
    final combined = ScanBatch.combineTexts(chunks);
    if (combined.isEmpty) {
      setState(() { busy = false; });
      notice(context, t('ocr_empty'));
      return;
    }
    try {
      final result = await widget.ai.analyze(combined,
        imagePaths: selected.map((photo) => photo.path).toList());
      if (mounted) setState(() { ocr = result.originalOcr; report = result; });
    } catch (error) {
      if (mounted) notice(context, '${t('warning')}: $error');
    } finally {
      if (mounted) setState(() { busy = false; });
    }
  }

  Future<void> _editRecognizedText() async {
    if (busy || report == null) return;
    final revised = await showDialog<String>(
      context: context,
      builder: (_) => _OcrCorrectionDialog(initialText: ocr),
    );
    if (!mounted || revised == null || revised.trim().isEmpty || revised == ocr) return;
    setState(() { busy = true; report = null; });
    try {
      // Reanalizar texto corregido sin mezclar nuevamente las lecturas de fotos.
      final result = await widget.ai.analyze(revised.trim());
      if (mounted) setState(() { ocr = revised.trim(); report = result; });
    } catch (error) {
      if (mounted) notice(context, '${t('warning')}: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _review() async {
    final current = report;
    if (current == null || busy) return;
    final saved = await widget.onReview(current.medicine, current.catalogMatches);
    if (saved && mounted) _clearBatch();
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
            child: Image.file(File(photos[index].path), fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const ColoredBox(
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
      PageTitle(title: t('scan'), subtitle: t('scan_sub'),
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
                  const Icon(Icons.add_photo_alternate_outlined,
                    color: pine, size: 43),
                  const SizedBox(height: 12),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(t('multi_photo_hint'), textAlign: TextAlign.center,
                      style: const TextStyle(color: pineDark, fontSize: 13))),
                ]))
          else ...[
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${t('photos')}: ${photos.length}',
                style: const TextStyle(fontWeight: FontWeight.w800,
                  color: navy, fontSize: 16)),
              TextButton(onPressed: busy ? null : _clearBatch,
                child: Text(t('clear_photos'))),
            ]),
            const SizedBox(height: 8),
            _photoStrip(),
          ],
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: busy ? null : _capture,
            icon: const Icon(Icons.camera_alt_outlined),
            label: Text(t('take_photo')))),
          const SizedBox(height: 9),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(
            onPressed: busy ? null : _fromGallery,
            icon: const Icon(Icons.collections_outlined),
            label: Text(t('multi_gallery')))),
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 15),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: navy),
              onPressed: busy ? null : _analyzePhotos,
              icon: const Icon(Icons.auto_awesome_outlined),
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
            const SizedBox(height: 9),
            OutlinedButton.icon(
              onPressed: _editRecognizedText,
              icon: const Icon(Icons.edit_note_rounded),
              label: Text(t('edit_ocr')),
            ),
            if (report!.warning != null) ...[
              const SizedBox(height: 10),
              Card(color: const Color(0xFFFFF5E5),
                child: Padding(padding: const EdgeInsets.all(13),
                  child: Text(report!.warning!,
                    style: const TextStyle(color: Color(0xFF895D22),
                      fontSize: 12, height: 1.4)))),
            ],
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _review, icon: const Icon(Icons.edit_note_outlined),
              label: Text(t('review_first')))),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: Text(t('ocr'), style: const TextStyle(
                fontWeight: FontWeight.w900, color: navy, fontSize: 17))),
              TextButton.icon(onPressed: () async {
                await Clipboard.setData(ClipboardData(text: ocr));
                if (context.mounted) notice(context, t('copy'));
              }, icon: const Icon(Icons.copy_outlined, size: 17),
                label: Text(t('copy'))),
            ]),
            Card(child: Padding(padding: const EdgeInsets.all(16),
              child: SelectableText(ocr,
                style: const TextStyle(color: navy, height: 1.45)))),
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
  const MedicineEditor({super.key,required this.store,this.original,this.extracted,
    this.catalogMatches=const []});
  @override State<MedicineEditor> createState()=>_MedicineEditorState();
}
class _MedicineEditorState extends State<MedicineEditor> {
  final key=GlobalKey<FormState>();
  late final List<TextEditingController> ctrls;
  bool saving=false;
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
  @override void dispose(){for(final c in ctrls){c.dispose();}super.dispose();}
  Widget field(int idx,String title,{bool mandatory=false,bool number=false,int lines=1})=>Padding(
    padding:const EdgeInsets.only(bottom:13),child:TextFormField(
      controller:ctrls[idx],maxLines:lines,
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
    final current=DateTime.tryParse(ctrls[6].text)??now;
    final date=await showDatePicker(context:context,initialDate:current,
      firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(date!=null)ctrls[6].text=formatDate(date);
  }
  Future<void> save()async{
    if(!key.currentState!.validate()||saving)return;
    setState(()=>saving=true);
    try{
      final data=Medicine(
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
    if(widget.original==null)return;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:Text(t('confirm_delete')),content:Text(t('delete_desc')),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('cancel'))),
        TextButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('delete')))]));
    if(yes!=true)return;
    try{await widget.store.deleteMedicine(widget.original!.id);if(mounted)Navigator.pop(context);}
    catch(e){if(mounted)notice(context,'$e');}
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:Text(t(widget.original==null?'new_med':'edit_med')),
      actions:widget.original!=null?[IconButton(onPressed:delete,icon:const Icon(Icons.delete_outline,color:danger))]:null),
    body:Form(key:key,child:ListView(padding:const EdgeInsets.all(20),children:[
      field(0,t('name'),mandatory:true),field(1,t('strength')),field(2,t('form')),
      Row(children:[Expanded(child:field(3,t('quantity'),number:true)),const SizedBox(width:10),
        Expanded(child:field(4,t('minimum'),number:true))]),
      field(5,t('batch')),
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(child:field(6,'${t('expiry')} (AAAA-MM-DD)')),
        IconButton(onPressed:pickDate,icon:const Icon(Icons.calendar_month_outlined,color:pine)),
      ]),
      field(7,t('notes'),lines:3),
      if(widget.catalogMatches.isNotEmpty)...[
        Text(t('catalog_title'),style:const TextStyle(fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:6),
        ...widget.catalogMatches.take(4).map((m)=>Card(child:ListTile(
          title:Text(m.name),subtitle:Text('${m.strength} · ${m.form} · ${m.source}',
            style:const TextStyle(fontSize:11,color:muted)),
          trailing:const Icon(Icons.add_circle_outline,color:pine),
          onTap:()=>setState((){
            ctrls[0].text=m.name;
            if(m.strength.isNotEmpty)ctrls[1].text=m.strength;
            if(m.form.isNotEmpty)ctrls[2].text=m.form;
          }),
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
  final VoidCallback onAlerts;
  const ScheduleTab({super.key, required this.store,
    required this.notifications, required this.onAlerts});
  Future<void> editor(BuildContext context,[MedicineSchedule? schedule])async{
    if(store.medicines.isEmpty){notice(context,t('choose_med'));return;}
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
    final items=[...store.schedules]..sort((a,b)=>(a.hour*60+a.minute).compareTo(b.hour*60+b.minute));
    return Column(children:[
      PageTitle(title:t('schedule'),subtitle:t('schedule_sub'),icon:Icons.alarm_on_outlined),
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
          final m=store.medicines.where((m)=>m.id==s.medicineId);
          final name=m.isEmpty?t('unknown'):m.first.name;
          final days=s.weekdays.length==7?t('everyday'):s.weekdays.join(' · ');
          return Padding(padding:const EdgeInsets.only(bottom:10),child:Card(child:ListTile(
            contentPadding:const EdgeInsets.fromLTRB(13,11,5,11),
            leading:CircleAvatar(backgroundColor:pale,child:const Icon(Icons.access_time,color:pine)),
            title:Text('${s.timeLabel} · $name',style:const TextStyle(fontWeight:FontWeight.w900,color:navy)),
            subtitle:Text([days,if(s.dose.isNotEmpty)s.dose,if(s.notes.isNotEmpty)s.notes].join(' · '),
              maxLines:2,overflow:TextOverflow.ellipsis),
            trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              IconButton(onPressed:()=>editor(context,s),icon:const Icon(Icons.edit_outlined,color:pine)),
              IconButton(onPressed:()=>remove(context,s),icon:const Icon(Icons.delete_outline,color:danger)),
            ]),onTap:()=>editor(context,s),
          )));
        })),
      Padding(padding:const EdgeInsets.fromLTRB(20,9,20,16),child:SizedBox(width:double.infinity,
        child:FilledButton.icon(onPressed:store.medicines.isEmpty?null:()=>editor(context),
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
    medId=s?.medicineId??widget.store.medicines.first.id;
    time=TimeOfDay(hour:s?.hour??8,minute:s?.minute??0);
    selectedDays=(s?.weekdays??[1,2,3,4,5,6,7]).toSet();
    meal=s?.mealTiming??'';
    dose=TextEditingController(text:s?.dose??'');
    notes=TextEditingController(text:s?.notes??'');
    start=TextEditingController(text:s?.startDate??'');
    end=TextEditingController(text:s?.endDate??'');
  }
  @override void dispose(){for(final c in [dose,notes,start,end]){c.dispose();}super.dispose();}
  Future<void> pickDay(TextEditingController c)async{
    final current=DateTime.tryParse(c.text)??DateTime.now();
    final date=await showDatePicker(context:context,initialDate:current,
      firstDate:DateTime(2000),lastDate:DateTime(2100));
    if(date!=null)setState(()=>c.text=formatDate(date));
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
          items:widget.store.medicines.map((m)=>DropdownMenuItem(value:m.id,
            child:Text(m.name,maxLines:1,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:(v){if(v!=null)setState(()=>medId=v);}),
        const SizedBox(height:16),
        OutlinedButton.icon(onPressed:()async{
          final chosen=await showTimePicker(context:context,initialTime:time);
          if(chosen!=null)setState(()=>time=chosen);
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
  final CatalogService catalog;
  final MediKitAI ai;
  final MediKitNotifications notifications;
  final VoidCallback onAlerts;
  const SettingsTab({super.key, required this.store, required this.catalog,
    required this.ai, required this.notifications, required this.onAlerts});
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
      PageTitle(title:t('settings'),subtitle:t('settings_sub'),icon:Icons.tune_outlined),
      Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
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
          leading:const Icon(Icons.notifications_active_outlined,color:pine),
          title:Text(t('notify_settings')),
          subtitle:Text(notifications.enabled && notifications.permissionGranted
            ? t('notify_on') : t('notify_off')),
          trailing:const Icon(Icons.chevron_right), onTap:onAlerts,
        )),
        const SizedBox(height:22),
        Text(t('engine'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:9),
        Card(child:Column(children:[
          ListTile(leading:const Icon(Icons.text_fields,color:pine),title:const Text('Google ML Kit OCR'),
            subtitle:Text(t('ocr'))),
          const Divider(height:1),
          ListTile(leading:Icon(ai.nerReady?Icons.check_circle:Icons.error_outline,
            color:ai.nerReady?pine:warning),title:const Text('TFLite NER'),
            subtitle:Text(t(ai.nerReady?'ai_ready':'ai_fallback'))),
          const Divider(height:1),
          ListTile(leading:Icon(Icons.calendar_month,color:ai.visualReady?pine:warning),
            title:Text(t('date_model')),
            subtitle:Text(t(ai.visualReady?'date_visual_ready':'date_visual_no'))),
          const Divider(height:1),
          ListTile(leading:const Icon(Icons.menu_book_outlined,color:pine),
            title:Text(t('catalog')),
            subtitle:Text('${catalog.length} ${t('catalog_loaded')}')),
        ])),
        if(ai.loadWarning!=null)...[
          const SizedBox(height:10),Text(ai.loadWarning!,style:const TextStyle(fontSize:12,color:danger)),
        ],
        if(catalog.error!=null)...[
          const SizedBox(height:10),Text(catalog.error!,style:const TextStyle(fontSize:12,color:danger)),
        ],
        const SizedBox(height:22),
        Text(t('backup'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:9),
        Card(child:Column(children:[
          ListTile(leading:const Icon(Icons.copy_all_outlined,color:pine),
            title:Text(t('copy_backup')),trailing:const Icon(Icons.chevron_right),
            onTap:()async{
              await Clipboard.setData(ClipboardData(text:store.exportJson()));
              if(context.mounted)notice(context,t('backup_copied'));
            }),
          const Divider(height:1),
          ListTile(leading:const Icon(Icons.restore_outlined,color:pine),
            title:Text(t('import_backup')),trailing:const Icon(Icons.chevron_right),
            onTap:()=>restore(context)),
        ])),
        const SizedBox(height:22),
        Text(t('about'),style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900,color:navy)),
        const SizedBox(height:9),
        Card(child:ListTile(
          leading:const Icon(Icons.privacy_tip_outlined,color:pine),
          title:Text(t('privacy_title')),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
            builder:(_)=>const MedikitPrivacyScreen())),
        )),
        const SizedBox(height:9),
        Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('MEDIKIT · 7.0',style:TextStyle(color:navy,fontSize:18,fontWeight:FontWeight.w900)),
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


/// Edición explícita del texto OCR; evita guardar predicciones basadas en una lectura errónea.
class _OcrCorrectionDialog extends StatefulWidget {
  final String initialText;
  const _OcrCorrectionDialog({required this.initialText});
  @override State<_OcrCorrectionDialog> createState() => _OcrCorrectionDialogState();
}
class _OcrCorrectionDialogState extends State<_OcrCorrectionDialog> {
  late final TextEditingController controller;
  @override void initState() {
    super.initState();
    controller = TextEditingController(text: widget.initialText);
  }
  @override void dispose() { controller.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => AlertDialog(
    title: Text(t('edit_ocr')),
    content: SizedBox(
      width: double.maxFinite,
      child: TextField(
        controller: controller,
        maxLines: 14,
        minLines: 8,
        decoration: InputDecoration(hintText: t('ocr_text_hint')),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(t('cancel'))),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text),
        child: Text(t('analyze_again')),
      ),
    ],
  );
}
