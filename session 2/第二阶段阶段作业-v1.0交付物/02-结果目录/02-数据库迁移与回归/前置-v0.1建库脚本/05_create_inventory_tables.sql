/* ============================================================
   第三周 · 建表脚本 05：库存与损耗
   ------------------------------------------------------------
   负责人 ：组员 C（原分工为组员 B，分工调整后由 C 接手）
   数据库 ：HeyTeaStoreDB
   本文件表：inventory、material_batch、inventory_log、
             loss_record、restock_request、restock_record
   执行顺序：01 → 02 → 03 → 04 → 【05】 → 06 → 07 → 08
   依赖    ：01_create_base_tables.sql 的 material（组员 A 负责）
             03_create_order_tables.sql 的 employee、orders（组员 C 负责）
   ------------------------------------------------------------
   【本文件的两个设计要点】
   1. inventory 的主码就是外码：一种原料只有一行库存，一对一关系，
      所以 material_id 同时是 PK 和 FK，不另设 inventory_id。
   2. 补货拆成「申请」和「入库」两张表：
      一次申请可能分批到货，合并成一张表就记不下分次入库。
   ------------------------------------------------------------
   【约束说明】除分工方案列出的域约束外，本文件按第四周「补充完整性约束」
     的要求补了几条跨字段 CHECK（标了 ★），例如：
     批次剩余量不得超过入库量、审核状态必须与审核留痕一致、
     预扣/恢复必须能追溯到订单。这些都能在第四周直接当正反例用。
   ============================================================ */

USE HeyTeaStoreDB;
GO

/* ------------------------------------------------------------
   0. 清理旧表（按外码依赖的相反顺序删，保证脚本可重复执行）
   ------------------------------------------------------------ */
IF OBJECT_ID('dbo.restock_record',  'U') IS NOT NULL DROP TABLE dbo.restock_record;
IF OBJECT_ID('dbo.restock_request', 'U') IS NOT NULL DROP TABLE dbo.restock_request;
IF OBJECT_ID('dbo.inventory_log',   'U') IS NOT NULL DROP TABLE dbo.inventory_log;
IF OBJECT_ID('dbo.loss_record',     'U') IS NOT NULL DROP TABLE dbo.loss_record;
IF OBJECT_ID('dbo.material_batch',  'U') IS NOT NULL DROP TABLE dbo.material_batch;
IF OBJECT_ID('dbo.inventory',       'U') IS NOT NULL DROP TABLE dbo.inventory;
GO

/* ------------------------------------------------------------
   1. 库存 inventory
   ------------------------------------------------------------
   一种原料一行，主码即外码（1:1）。
   ------------------------------------------------------------ */
CREATE TABLE dbo.inventory (
    material_id      INT           NOT NULL,
    quantity         DECIMAL(10,2) NOT NULL CONSTRAINT DF_inventory_quantity     DEFAULT 0,
    safety_stock     DECIMAL(10,2) NOT NULL CONSTRAINT DF_inventory_safety_stock DEFAULT 0,
    storage_location NVARCHAR(30)  NULL,

    CONSTRAINT PK_inventory           PRIMARY KEY (material_id),
    CONSTRAINT FK_inventory_material  FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),

    CONSTRAINT CK_inventory_quantity     CHECK (quantity >= 0),      -- 库存不能为负
    CONSTRAINT CK_inventory_safety_stock CHECK (safety_stock >= 0)
);
GO

/* ------------------------------------------------------------
   2. 原料批次 material_batch
   ------------------------------------------------------------
   支撑先进先出 / 先失效先出。expire_time 是「可用截止时间」：
   未开封时按 shelf_life_days 算，开封后按 opened_shelf_life_hours 收窄。
   ------------------------------------------------------------ */
CREATE TABLE dbo.material_batch (
    batch_id           INT           IDENTITY(1,1) NOT NULL,
    material_id        INT           NOT NULL,
    batch_no           VARCHAR(30)   NOT NULL,
    in_quantity        DECIMAL(10,2) NOT NULL,
    remaining_quantity DECIMAL(10,2) NOT NULL CONSTRAINT DF_material_batch_remaining DEFAULT 0,
    in_time            DATETIME      NOT NULL CONSTRAINT DF_material_batch_in_time   DEFAULT GETDATE(),
    opened_time        DATETIME      NULL,                  -- 未开封为空
    expire_time        DATETIME      NOT NULL,
    status             NVARCHAR(10)  NOT NULL CONSTRAINT DF_material_batch_status    DEFAULT N'在库',

    CONSTRAINT PK_material_batch          PRIMARY KEY (batch_id),
    CONSTRAINT UQ_material_batch_no       UNIQUE (batch_no),     -- 批次号非空，普通 UNIQUE
    CONSTRAINT FK_material_batch_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),

    CONSTRAINT CK_material_batch_status  CHECK (status IN (N'在库', N'已开封', N'已用完', N'已报损')),
    CONSTRAINT CK_material_batch_in_qty  CHECK (in_quantity > 0),
    /* ★ 剩余量既不能为负，也不能超过当初的入库量 */
    CONSTRAINT CK_material_batch_remain  CHECK (remaining_quantity >= 0
                                            AND remaining_quantity <= in_quantity),
    /* ★ 开封与时间自洽：状态是「已开封」，就必须有开封时间 */
    CONSTRAINT CK_material_batch_opened  CHECK (status <> N'已开封' OR opened_time IS NOT NULL),
    /* ★ 可用截止时间必须晚于入库时间 */
    CONSTRAINT CK_material_batch_expire  CHECK (expire_time > in_time)
);
GO

/* ------------------------------------------------------------
   3. 补货申请 restock_request
   ------------------------------------------------------------ */
CREATE TABLE dbo.restock_request (
    request_id   INT           IDENTITY(1,1) NOT NULL,
    material_id  INT           NOT NULL,
    quantity     DECIMAL(10,2) NOT NULL,
    applicant_id INT           NOT NULL,
    reviewer_id  INT           NULL,                        -- 待审核时为空
    status       NVARCHAR(10)  NOT NULL CONSTRAINT DF_restock_request_status     DEFAULT N'待审核',
    apply_time   DATETIME      NOT NULL CONSTRAINT DF_restock_request_apply_time DEFAULT GETDATE(),
    review_time  DATETIME      NULL,

    CONSTRAINT PK_restock_request           PRIMARY KEY (request_id),
    CONSTRAINT FK_restock_request_material  FOREIGN KEY (material_id)  REFERENCES dbo.material(material_id),
    CONSTRAINT FK_restock_request_applicant FOREIGN KEY (applicant_id) REFERENCES dbo.employee(employee_id),
    CONSTRAINT FK_restock_request_reviewer  FOREIGN KEY (reviewer_id)  REFERENCES dbo.employee(employee_id),

    CONSTRAINT CK_restock_request_quantity CHECK (quantity > 0),
    CONSTRAINT CK_restock_request_status   CHECK (status IN (N'待审核', N'已通过', N'已驳回')),

    /* ★ 审核留痕：已通过／已驳回的申请必须留下审核人与审核时间
          （与 orders 的「已取消必须留取消原因和时间」同一个思路） */
    CONSTRAINT CK_restock_request_review   CHECK (
        status = N'待审核'
     OR (reviewer_id IS NOT NULL AND review_time IS NOT NULL)
    )
);
GO

/* ------------------------------------------------------------
   4. 补货入库记录 restock_record
   ------------------------------------------------------------
   只有「已通过」的申请才会产生入库记录。
   与上表拆开，才能记录一次申请分批到货。
   ------------------------------------------------------------ */
CREATE TABLE dbo.restock_record (
    record_id   INT           IDENTITY(1,1) NOT NULL,
    request_id  INT           NOT NULL,
    material_id INT           NOT NULL,
    quantity    DECIMAL(10,2) NOT NULL,
    operator_id INT           NOT NULL,
    in_time     DATETIME      NOT NULL CONSTRAINT DF_restock_record_in_time DEFAULT GETDATE(),

    CONSTRAINT PK_restock_record          PRIMARY KEY (record_id),
    CONSTRAINT FK_restock_record_request  FOREIGN KEY (request_id)  REFERENCES dbo.restock_request(request_id),
    CONSTRAINT FK_restock_record_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),
    CONSTRAINT FK_restock_record_operator FOREIGN KEY (operator_id) REFERENCES dbo.employee(employee_id),

    CONSTRAINT CK_restock_record_quantity CHECK (quantity > 0)
);
GO

/* ------------------------------------------------------------
   5. 损耗报损记录 loss_record
   ------------------------------------------------------------ */
CREATE TABLE dbo.loss_record (
    loss_id     INT           IDENTITY(1,1) NOT NULL,
    material_id INT           NOT NULL,
    batch_id    INT           NULL,                        -- 未启用批次管理时为空
    quantity    DECIMAL(10,2) NOT NULL,
    loss_type   NVARCHAR(10)  NOT NULL,
    reason      NVARCHAR(100) NULL,
    loss_amount DECIMAL(10,2) NOT NULL CONSTRAINT DF_loss_record_amount DEFAULT 0.00,
    handler_id  INT           NOT NULL,
    approver_id INT           NULL,                        -- 待复核时为空
    loss_time   DATETIME      NOT NULL CONSTRAINT DF_loss_record_time   DEFAULT GETDATE(),

    CONSTRAINT PK_loss_record          PRIMARY KEY (loss_id),
    CONSTRAINT FK_loss_record_material FOREIGN KEY (material_id) REFERENCES dbo.material(material_id),
    CONSTRAINT FK_loss_record_batch    FOREIGN KEY (batch_id)    REFERENCES dbo.material_batch(batch_id),
    CONSTRAINT FK_loss_record_handler  FOREIGN KEY (handler_id)  REFERENCES dbo.employee(employee_id),
    CONSTRAINT FK_loss_record_approver FOREIGN KEY (approver_id) REFERENCES dbo.employee(employee_id),

    CONSTRAINT CK_loss_record_type     CHECK (loss_type IN (N'过期', N'破损', N'制作损耗', N'盘点差异', N'操作失误')),
    CONSTRAINT CK_loss_record_quantity CHECK (quantity > 0),
    CONSTRAINT CK_loss_record_amount   CHECK (loss_amount >= 0),
    /* ★ 经办人不能自己复核自己 */
    CONSTRAINT CK_loss_record_reviewer CHECK (approver_id IS NULL OR approver_id <> handler_id)
);
GO

/* ------------------------------------------------------------
   6. 库存变动记录 inventory_log
   ------------------------------------------------------------
   【数量记法】带符号，不做「方向类型」字段 —— 符号本身就是方向：
     入库 / 恢复 → 正数
     出库 / 预扣 / 报损 → 负数
     盘点调整 → 可正可负（盘盈为正、盘亏为负）
   employee_id 与 order_id 都必须可空：
     下单预扣是系统行为，没有对应操作员工。
   ------------------------------------------------------------ */
CREATE TABLE dbo.inventory_log (
    log_id      INT           IDENTITY(1,1) NOT NULL,
    material_id INT           NOT NULL,
    batch_id    INT           NULL,
    change_type NVARCHAR(10)  NOT NULL,
    quantity    DECIMAL(10,2) NOT NULL,
    change_time DATETIME      NOT NULL CONSTRAINT DF_inventory_log_time DEFAULT GETDATE(),
    employee_id INT           NULL,
    order_id    INT           NULL,
    remark      NVARCHAR(100) NULL,

    CONSTRAINT PK_inventory_log           PRIMARY KEY (log_id),
    -- 注意：这里引用的不是 material，而是它的库存行，保证「有库存记录才能有流水」
    CONSTRAINT FK_inventory_log_inventory FOREIGN KEY (material_id) REFERENCES dbo.inventory(material_id),
    CONSTRAINT FK_inventory_log_batch     FOREIGN KEY (batch_id)    REFERENCES dbo.material_batch(batch_id),
    CONSTRAINT FK_inventory_log_employee  FOREIGN KEY (employee_id) REFERENCES dbo.employee(employee_id),
    CONSTRAINT FK_inventory_log_order     FOREIGN KEY (order_id)    REFERENCES dbo.orders(order_id),

    CONSTRAINT CK_inventory_log_type     CHECK (change_type IN (N'入库', N'出库', N'预扣', N'恢复', N'盘点调整', N'报损')),
    CONSTRAINT CK_inventory_log_quantity CHECK (quantity <> 0),
    /* ★ 符号与变动类型必须对得上 */
    CONSTRAINT CK_inventory_log_sign     CHECK (
        (change_type IN (N'入库', N'恢复')          AND quantity > 0)
     OR (change_type IN (N'出库', N'预扣', N'报损')  AND quantity < 0)
     OR (change_type = N'盘点调整')
    ),
    /* ★ 预扣／恢复由订单触发，必须能追溯到具体订单 */
    CONSTRAINT CK_inventory_log_order_link CHECK (
        change_type NOT IN (N'预扣', N'恢复') OR order_id IS NOT NULL
    )
);
GO

/* ------------------------------------------------------------
   7. 自检：六张表是否都已建好
   ------------------------------------------------------------ */
SELECT name AS 表名
FROM sys.tables
WHERE name IN ('inventory','material_batch','inventory_log',
               'loss_record','restock_request','restock_record')
ORDER BY name;
-- 期望：6 行
