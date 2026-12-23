from pathlib import Path
from app import db


def test_names_change_in_place_and_can_repeat(snapshot):
    script=(Path(__file__).resolve().parents[1]/'sql/customization_names.sql').read_text(encoding='utf-8-sig')
    rows=db.query_all("""SELECT o.option_id,o.option_name,o.price_adjust FROM dbo.[option] o
        JOIN dbo.spec s ON s.spec_id=o.spec_id WHERE s.spec_name=N'加料'
        AND o.option_name IN (N'黑糖珍珠',N'芋圆') ORDER BY o.option_id""")
    assert len(rows)==2
    material=db.query_one("SELECT material_id,material_name FROM dbo.material WHERE material_code='M019'")
    before=snapshot()
    try:
        for row in rows:
            db.execute('UPDATE dbo.[option] SET option_name=? WHERE option_id=?',
                       ('黑波波' if row['option_name']=='黑糖珍珠' else '芋圆波波',row['option_id']))
        db.execute("UPDATE dbo.material SET material_name=N'芋圆波波' WHERE material_id=?",(material['material_id'],))
        for _ in range(2):
            conn=db.connect()
            try:
                conn.autocommit=True
                conn.cursor().execute(script)
            finally:conn.close()
        after=db.query_all("""SELECT o.option_id,o.option_name,o.price_adjust FROM dbo.[option] o
            JOIN dbo.spec s ON s.spec_id=o.spec_id WHERE s.spec_name=N'加料'
            AND o.option_name IN (N'黑糖珍珠',N'芋圆') ORDER BY o.option_id""")
        assert after==rows
        assert db.query_one('SELECT material_name FROM dbo.material WHERE material_id=?',(material['material_id'],))['material_name']=='芋圆'
        assert snapshot()==before
    finally:
        for row in rows:db.execute('UPDATE dbo.[option] SET option_name=? WHERE option_id=?',(row['option_name'],row['option_id']))
        db.execute('UPDATE dbo.material SET material_name=? WHERE material_id=?',(material['material_name'],material['material_id']))
