"""Generate aggregate coverage without exporting records."""
import json
import sqlite3
import sys
from pathlib import Path

def audit(path):
    con = sqlite3.connect(path.resolve().as_uri() + '?mode=ro', uri=True)
    con.text_factory = lambda raw: raw.decode('utf-8', errors='replace')
    tables = {}
    for (table,) in con.execute("SELECT name FROM sqlite_schema WHERE type='table' AND name NOT LIKE 'sqlite_%'"):
        quote = lambda s: '"' + s.replace('"', '""') + '"'
        fields = [r[1] for r in con.execute('SELECT * FROM pragma_table_info(?)', (table,))]
        expr = ','.join('COUNT(NULLIF(trim(' + quote(f) + ", char(132)||char(32)||char(9)),''))" for f in fields)
        counts = con.execute('SELECT COUNT(*),' + expr + ' FROM ' + quote(table)).fetchone()
        tables[table] = dict(records=counts[0], populated=dict(zip(fields, counts[1:])))
    con.close()
    return dict(bytes=path.stat().st_size, tables=tables)

if __name__ == '__main__':
    result = {p.name:audit(p) for p in sorted(Path(sys.argv[1]).glob('*.db'))}
    print(json.dumps(result, indent=2))
