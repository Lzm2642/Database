from . import transaction_repo as tx


def edit_rights(cur):
    return tx.one(cur,"""SELECT HAS_PERMS_BY_NAME('dbo.recipe','OBJECT','INSERT') AS i,
        HAS_PERMS_BY_NAME('dbo.recipe','OBJECT','UPDATE') AS u,
        HAS_PERMS_BY_NAME('dbo.recipe','OBJECT','DELETE') AS d""")


def lock_product(cur, product_id):
    return tx.one(cur,'SELECT product_id,product_name FROM dbo.product WITH(UPDLOCK,HOLDLOCK) WHERE product_id=?',(product_id,))


def read_recipe(cur,product_id):
    return tx.rows(cur,'''SELECT r.material_id,r.quantity,m.material_code,m.material_name,m.unit
        FROM dbo.recipe r WITH(HOLDLOCK) JOIN dbo.material m ON m.material_id=r.material_id
        WHERE r.product_id=? ORDER BY r.material_id''',(product_id,))


def materials(cur):
    return tx.rows(cur,'SELECT material_id,material_code,material_name,unit FROM dbo.material WITH(HOLDLOCK) ORDER BY material_code')


def replace(cur,product_id,lines):
    old={r['material_id']:r['quantity'] for r in read_recipe(cur,product_id)}
    new=dict(lines)
    for mid in sorted(old.keys()-new.keys()):
        tx.write(cur,'DELETE FROM dbo.recipe WHERE product_id=? AND material_id=?',(product_id,mid))
    for mid,amount in lines:
        if mid not in old:
            tx.write(cur,'INSERT dbo.recipe(product_id,material_id,quantity) VALUES(?,?,?)',(product_id,mid,amount))
        elif old[mid]!=amount:
            tx.write(cur,'UPDATE dbo.recipe SET quantity=? WHERE product_id=? AND material_id=?',(amount,product_id,mid))
