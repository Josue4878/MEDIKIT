"""Añade un CSV propio al catálogo existente de MEDIKIT sin perder fuentes previas.
Uso: python PREPARAR_CATALOGO.py "C:\\ruta\\catalogo.csv"
Columnas: nombre/name, marca (opcional), concentracion/strength,
forma/form, fuente/source. Por defecto es actualización acumulativa.
"""
from pathlib import Path
import csv,gzip,json,re,sys,unicodedata

def normalize(s):
    s=unicodedata.normalize('NFD',str(s or '')).lower()
    s=''.join(c for c in s if not unicodedata.combining(c))
    return re.sub(r'\s+',' ',re.sub(r'[^a-z0-9 ]',' ',s)).strip()

def get(d,*keys):
    for k in keys:
        x=d.get(k,'')
        if x is not None and str(x).strip():return str(x).strip()
    return ''

def main():
    if len(sys.argv)!=2:raise SystemExit('Uso: python PREPARAR_CATALOGO.py ruta.csv')
    source=Path(sys.argv[1]); out=Path(__file__).resolve().parent/'assets/catalog/catalog_index.json.gz'
    rows=[]
    if out.exists():
        with gzip.open(out,'rt',encoding='utf-8') as f:rows=json.load(f)
    seen={tuple(map(str,r[:5])) for r in rows}
    count=0
    with source.open(encoding='utf-8-sig',newline='') as f:
        for d in csv.DictReader(f):
            name=get(d,'name','nombre','brand_name','nombre_producto')
            brand=get(d,'marca','brand','marca_producto') or name
            strength=get(d,'strength','concentracion','concentración')
            form=get(d,'form','forma','forma_farmaceutica','presentacion','presentación')
            origin=get(d,'source','fuente') or 'CATALOGO_PERSONAL'
            if len(name)<4:continue
            for token in (normalize(name),normalize(brand)):
                if len(token)<4:continue
                r=(name[:95],strength[:120],form[:95],origin,token)
                if r not in seen:rows.append(list(r));seen.add(r);count+=1
    with gzip.open(out,'wt',encoding='utf-8',compresslevel=9) as f:
        json.dump(rows,f,ensure_ascii=False,separators=(',',':'))
    info=out.parent/'catalog_info.json'
    info.write_text(json.dumps({'records':len(rows),'last_custom_added':count,
        'warning':'Fuente de referencia; coincidencia textual no demuestra autenticidad ni vigencia.'},ensure_ascii=False,indent=2),encoding='utf-8')
    print('Nuevas entradas:',count,'total:',len(rows))
    print('Recompila la app para actualizar el catálogo local.')

if __name__=='__main__':main()
