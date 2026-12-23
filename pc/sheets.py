"""Decode binary workbooks without launching Office or running VBA."""
import io, json, sys, zipfile
from python_calamine import CalamineWorkbook, SheetTypeEnum, SheetVisibleEnum

src=io.BytesIO(sys.stdin.buffer.read())
if zipfile.is_zipfile(src):
    with zipfile.ZipFile(src) as z:
        if sum(f.file_size for f in z.infolist()) > 128*1024**2:
            raise ValueError("Workbook too large")
src.seek(0)
count=0
with CalamineWorkbook.from_filelike(src) as book:
    for m in book.sheets_metadata:
        if m.typ!=SheetTypeEnum.WorkSheet or m.visible!=SheetVisibleEnum.Visible:
            continue
        sheet=book.get_sheet_by_name(m.name)
        if sheet.width*sheet.height>2000000 or sheet.width>1024:
            raise ValueError("Worksheet too large")
        for i,row in enumerate(sheet.iter_rows(),1):
            count+=1
            if count>50000:
                raise ValueError("Too many rows")
            cells=[str(int(v)) if isinstance(v,float) and v.is_integer() else str(v or "") for v in row]
            sys.stdout.buffer.write(json.dumps([m.name,i,cells],ensure_ascii=False).encode()+b"\n")
