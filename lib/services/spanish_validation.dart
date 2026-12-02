/// Validación conservadora de etiquetas farmacéuticas en español.
/// Una fecha aislada NO prueba que sea la fecha de caducidad.
class SpanishExpiry {
  static final RegExp _expiryLabel = RegExp(
      r'\b(?:F(?:ECHA)?\.?\s*(?:DE\s*)?(?:VENC(?:IMIENTO)?|CAD(?:UCIDAD)?)|'
      r'EXP(?:IRACI[OÓ]N|IRY|IRES?|IRATION)?|'
      r'CAD(?:UCIDAD)?|VENC(?:IMIENTO|E)?|VTO|'
      r'CONSUMIR\s+ANTES\s+DE|BEST\s+BEFORE|USE\s+BY)\b',
      caseSensitive: false);
  static final RegExp _manufactured = RegExp(
      r'\b(?:FAB(?:RICACI[OÓ]N)?|MFG|MFD|ELAB(?:ORACI[OÓ]N)?|'
      r'PROD(?:UCCI[OÓ]N)?|MANUFACTURED)\b',caseSensitive:false);
  static final RegExp _date = RegExp(
      r'(?<!\d)(?:\d{4}[./-]\d{1,2}(?:[./-]\d{1,2})?|'
      r'\d{1,2}[./-](?:\d{4}|\d{1,2})(?:[./-]\d{2,4})?|'
      r'\d{1,2}\s+[a-zA-ZáéíóúÁÉÍÓÚñÑ]{3,12}\s+\d{2,4}|'
      r'[a-zA-ZáéíóúÁÉÍÓÚñÑ]{3,12}\s+\d{2,4})\b',
      caseSensitive: false, unicode: true);
  static const _months = <String, int>{
    'ENE':1,'ENERO':1,'JAN':1,'FEB':2,'FEBRERO':2,
    'MAR':3,'MARZO':3,'ABR':4,'ABRIL':4,'APR':4,
    'MAY':5,'MAYO':5,'JUN':6,'JUNIO':6,'JUL':7,'JULIO':7,
    'AGO':8,'AGOSTO':8,'AUG':8,'SEP':9,'SEPT':9,'SET':9,
    'SEPTIEMBRE':9,'SETIEMBRE':9,'OCT':10,'OCTUBRE':10,
    'NOV':11,'NOVIEMBRE':11,'DIC':12,'DICIEMBRE':12,'DEC':12,
  };

  static String normalizeDate(String raw) {
    final s = raw.trim().toUpperCase()
        .replaceAll('Á','A').replaceAll('É','E').replaceAll('Í','I')
        .replaceAll('Ó','O').replaceAll('Ú','U')
        .replaceAll(RegExp(r'\s+'),' ');
    if (s.isEmpty) return '';
    int? day,month,year;
    if (RegExp(r'[A-Z]').hasMatch(s)) {
      final p=s.split(' ');
      if (p.length==2) {
        month=_months[p[0]];year=int.tryParse(p[1]);
      } else if (p.length==3) {
        day=int.tryParse(p[0]);month=_months[p[1]];year=int.tryParse(p[2]);
      } else { return ''; }
    } else {
      final p=s.replaceAll(RegExp(r'[./]'), '-').split('-');
      if (p.length==2) {
        if (p[0].length==4) {
          year=int.tryParse(p[0]);month=int.tryParse(p[1]);
        } else {
          month=int.tryParse(p[0]);year=int.tryParse(p[1]);
        }
      } else if(p.length==3) {
        if (p[0].length==4) {
          year=int.tryParse(p[0]);month=int.tryParse(p[1]);day=int.tryParse(p[2]);
        } else {
          day=int.tryParse(p[0]);month=int.tryParse(p[1]);year=int.tryParse(p[2]);
        }
      } else { return ''; }
    }
    if(year==null || month==null || month<1 || month>12)return '';
    if(year<100) year+=2000;
    if(year<2000 || year>2100)return '';
    day??=DateTime(year,month+1,0).day;
    if(day<1 || day>31)return '';
    final parsed=DateTime(year,month,day);
    if(parsed.year!=year || parsed.month!=month || parsed.day!=day)return '';
    return '${year.toString().padLeft(4,'0')}-'
        '${month.toString().padLeft(2,'0')}-'
        '${day.toString().padLeft(2,'0')}';
  }

  static String fromOcr(String text) {
    final found=<String>{};
    // Cada fotografía y cada pasada OCR quedan aisladas. No se debe asociar
    // 'EXP' al lado de una foto con la fecha impresa en otra.
    final blocks=text.split(RegExp(r'\n\s*(?:-----|--- OCR ---)\s*\n'));
    for (final block in blocks) {
      final lines=block.split(RegExp(r'[\r\n]+')).where((s)=>s.trim().isNotEmpty).toList();
      for(var i=0;i<lines.length;i++) {
        final line=lines[i];
        for(final m in _expiryLabel.allMatches(line)) {
          var remaining=line.substring(m.end).replaceFirst(RegExp(r'^[\s\-:;.#]*'), '');
          // Permitir fecha en línea siguiente solo si empieza por una fecha,
          // sin ningún texto de fabricación intermedio.
          if(remaining.isEmpty && i+1<lines.length) {
            remaining=lines[i+1].trim();
          }
          if (_manufactured.hasMatch(remaining.substring(0, remaining.length>20?20:remaining.length))) continue;
          final near=remaining.length>34?remaining.substring(0,34):remaining;
          for(final date in _date.allMatches(near)) {
            final normalized=normalizeDate(date.group(0)??'');
            if(normalized.isNotEmpty)found.add(normalized);
          }
        }
      }
    }
    // Fechas contradictorias requieren revisión manual.
    return found.length==1?found.first:'';
  }

  static String evidence(String value, String ocr) {
    if(value.trim().isEmpty)return '';
    String norm(String x)=>x.toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9ÁÉÍÓÚÑ]'),'');
    return norm(ocr).contains(norm(value))?value.trim():'';
  }
}
