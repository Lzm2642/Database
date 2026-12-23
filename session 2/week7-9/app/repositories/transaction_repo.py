"""All writes use the caller's cursor. No connections or commits here."""


def rows(cur, sql, params=()):
    cur.execute(sql, tuple(params))
    names = [column[0] for column in cur.description]
    return [dict(zip(names, row)) for row in cur.fetchall()]


def one(cur, sql, params=()):
    result = rows(cur, sql, params)
    return result[0] if result else None


def write(cur, sql, params=()):
    cur.execute(sql, tuple(params))
    if cur.rowcount != 1:
        from ..services.operation_error import OperationError
        raise OperationError('E4001', '记录已变化，本次操作已回滚', 409)


def lock_inventory(cur, material_id):
    return one(cur, 'SELECT * FROM dbo.inventory WITH (UPDLOCK,HOLDLOCK) WHERE material_id=?', (material_id,))


def lock_batches(cur, material_id):
    return rows(cur, '''SELECT * FROM dbo.material_batch WITH (UPDLOCK,HOLDLOCK)
                       WHERE material_id=? ORDER BY expire_time,in_time,batch_id''', (material_id,))


def change_stock(cur, material_id, delta):
    write(cur, '''UPDATE dbo.inventory SET quantity=quantity+?
                  WHERE material_id=? AND quantity+? BETWEEN 0 AND 99999999.99''', (delta, material_id, delta))


def change_batch(cur, batch, delta):
    remaining = batch['remaining_quantity'] + delta
    status = '已用完' if remaining == 0 else ('已开封' if batch['opened_time'] else '在库')
    write(cur, '''UPDATE dbo.material_batch SET remaining_quantity=remaining_quantity+?,status=?
                  WHERE batch_id=? AND remaining_quantity+? BETWEEN 0 AND in_quantity''',
          (delta, status, batch['batch_id'], delta))


def lock_batch_number(cur, batch_no):
    return one(cur,'SELECT * FROM dbo.material_batch WITH(UPDLOCK,HOLDLOCK) WHERE batch_no=?',(batch_no,))


def insert_received_batch(cur, material_id, batch_no, amount, received_at, expires_at):
    return one(cur,'''INSERT dbo.material_batch(material_id,batch_no,in_quantity,remaining_quantity,in_time,expire_time)
        OUTPUT INSERTED.batch_id VALUES(?,?,?,?,?,?)''',
        (material_id,batch_no,amount,amount,received_at,expires_at))['batch_id']


def log(cur, material_id, batch_id, kind, delta, actor, order_id=None, remark=None):
    write(cur, '''INSERT dbo.inventory_log(material_id,batch_id,change_type,quantity,employee_id,order_id,remark)
                  VALUES(?,?,?,?,?,?,?)''', (material_id, batch_id, kind, delta, actor.employee_id, order_id, remark))


def lock_order(cur, order_id):
    return one(cur, 'SELECT * FROM dbo.orders WITH (UPDLOCK,HOLDLOCK) WHERE order_id=?', (order_id,))


def start_order(cur, order_id):
    write(cur, """UPDATE dbo.orders SET status=N'制作中',make_start_time=GETDATE()
                  WHERE order_id=? AND status=N'排队中'
                    AND make_start_time IS NULL AND finish_time IS NULL""", (order_id,))


def complete_order(cur, order_id, employee_id):
    return one(cur, 'EXEC dbo.sp_complete_order @order_id=?, @operator_id=?', (order_id,employee_id))


def validate_actor(cur, actor):
    from ..services.operation_error import OperationError
    from ..services.operation_error import positive_integer
    try:
        identity=positive_integer(actor.member_id if actor.role=='customer' else actor.employee_id,'登录身份')
    except OperationError:
        raise OperationError('E2001','登录身份已失效，请重新登录',401)
    if actor.role == 'customer':
        found = one(cur, 'SELECT member_id FROM dbo.member WITH (HOLDLOCK) WHERE member_id=?', (identity,))
    else:
        role = {'clerk': '店员', 'manager': '店长', 'stockkeeper': '库管员'}.get(actor.role)
        found = one(cur, '''SELECT employee_id FROM dbo.employee WITH (HOLDLOCK)
                           WHERE employee_id=? AND role=? AND account_status=N'正常' ''', (identity, role))
    if not found:
        raise OperationError('E2001', '登录身份已失效，请重新登录', 401)
    cur.execute("""EXEC sys.sp_set_session_context @key=N'employee_id', @value=?;
                   EXEC sys.sp_set_session_context @key=N'inventory_source', @value=N'Web应用';""",
                (None if actor.role == 'customer' else actor.employee_id,))


def now(cur):
    return one(cur,'SELECT GETDATE() AS now')['now']


def member_exists(cur, member_id):
    return one(cur,'SELECT member_id FROM dbo.member WITH (HOLDLOCK) WHERE member_id=?',(member_id,)) is not None


def product(cur, product_id):
    return one(cur,'SELECT * FROM dbo.product WITH (HOLDLOCK) WHERE product_id=?',(product_id,))


def recipe(cur, product_id):
    return rows(cur,'SELECT * FROM dbo.recipe WITH (HOLDLOCK) WHERE product_id=? ORDER BY material_id',(product_id,))


def material_by_code(cur,code):
    return one(cur,'SELECT material_id,material_code,unit FROM dbo.material WITH(HOLDLOCK) WHERE material_code=?',(code,))


def option(cur, product_id, spec_name, option_id, default):
    sql='''SELECT o.option_id,o.option_name,o.price_adjust,pp.price_adjust AS override
        FROM dbo.[option] o WITH (HOLDLOCK) JOIN dbo.spec s WITH (HOLDLOCK) ON s.spec_id=o.spec_id
        LEFT JOIN dbo.product_spec_price pp WITH (HOLDLOCK) ON pp.option_id=o.option_id AND pp.product_id=?
        WHERE s.spec_name=? AND '''
    if option_id is None:
        return one(cur,sql+'o.option_name=?',(product_id,spec_name,default))
    return one(cur,sql+'o.option_id=?',(product_id,spec_name,option_id))


def insert_order(cur, values):
    return one(cur,'''INSERT dbo.orders(order_no,pickup_no,member_id,source,platform,platform_order_no,
        delivery_status,amount,payment_method,pay_time,remark,original_amount,discount_rate,discount_amount)
        OUTPUT INSERTED.order_id VALUES(?,?,?,?,?,?,?,?,?,GETDATE(),?,?,?,?)''',values)['order_id']


def discount_quote(cur, member_id, amount, category_id):
    """折扣规则只存在于数据库（week10 sp_discount_quote），页面不重复计算。

    非法输入由过程抛 51001–51004；正常返回 {'rate': ..., 'discount_amount': ...}。
    """
    return one(cur, '''DECLARE @rate DECIMAL(4,2), @discount DECIMAL(10,2);
        EXEC dbo.sp_discount_quote @member_id=?, @order_amount=?, @category_id=?,
             @rate=@rate OUTPUT, @discount_amount=@discount OUTPUT;
        SELECT @rate AS rate, @discount AS discount_amount''',
        (member_id, amount, category_id))


def insert_item(cur, order_id, product_id, count, price, snapshot):
    write(cur,'''INSERT dbo.order_item(order_id,product_id,quantity,unit_price,customization)
        VALUES(?,?,?,?,?)''',(order_id,product_id,count,price,snapshot))


def queue_cups(cur, order):
    return one(cur,'''SELECT COALESCE(SUM(CONVERT(bigint,i.quantity)),0) AS cups
        FROM dbo.orders o JOIN dbo.order_item i ON i.order_id=o.order_id
        WHERE o.status IN (N'排队中',N'制作中') AND
        (o.order_time<? OR (o.order_time=? AND o.order_id<?))''',
        (order['order_time'],order['order_time'],order['order_id']))['cups']


def lock_hold_logs(cur, order_id):
    return rows(cur,'''SELECT * FROM dbo.inventory_log WITH (UPDLOCK,HOLDLOCK)
        WHERE order_id=? AND change_type IN (N'预扣',N'恢复') ORDER BY log_id''',(order_id,))


def cancel(cur, order_id, reason):
    write(cur,'''UPDATE dbo.orders SET status=N'已取消',cancel_reason=?,cancel_time=GETDATE(),
        refund_amount=CASE WHEN pay_time IS NOT NULL THEN amount ELSE NULL END
        WHERE order_id=? AND status=N'排队中' AND make_start_time IS NULL AND finish_time IS NULL''',(reason,order_id))


def update_remark(cur, order_id, remark):
    write(cur,'UPDATE dbo.orders SET remark=? WHERE order_id=?',(remark,order_id))


def lock_item(cur, order_id, item_id):
    return one(cur,'SELECT * FROM dbo.order_item WITH (UPDLOCK) WHERE order_id=? AND order_item_id=?',(order_id,item_id))


def update_customization(cur, order_id, item_id, customization):
    write(cur,'UPDATE dbo.order_item SET customization=? WHERE order_id=? AND order_item_id=?',(customization,order_id,item_id))


def customer_order(cur, order_id, member_id):
    return one(cur,'SELECT order_id FROM dbo.orders WHERE order_id=? AND member_id=?',(order_id,member_id))
